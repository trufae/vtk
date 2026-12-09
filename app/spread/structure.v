module spread

import vtk

struct SheetShape {
	cells [][]string
	styles map[string]vtk.TableCellStyle
	formats map[string]CellFormat
	charts []SavedChart
	rules CellRules
}

struct ShapeChange {
mut:
	sheet &Sheet
	before SheetShape
	after SheetShape
	inserted_column int = -1
}

struct EditBatch {
mut:
	sheet &Sheet
	edits []Change
	shapes []ShapeChange
	charts ?ChartHistory
	rules ?RulesHistory
}

struct ChartHistory {
	before []SavedChart
	after []SavedChart
}

struct RulesHistory {
	before CellRules
	after CellRules
}

@[heap]
struct EditHistory {
mut:
	undo []EditBatch
	redo []EditBatch
}

fn (sheet &Sheet) shape() SheetShape {
	return SheetShape{
		cells: sheet.data.cells.map(it.clone())
		styles: sheet.data.styles.clone()
		formats: sheet.data.formats.clone()
		charts: sheet.data.charts.clone()
		rules: sheet.data.rules
	}
}

fn (mut batch EditBatch) apply(reverse bool) {
	for mut change in batch.shapes {
		shape := if reverse { change.before } else { change.after }
		change.sheet.data.cells = shape.cells.map(it.clone())
		change.sheet.data.styles = shape.styles.clone()
		change.sheet.data.formats = shape.formats.clone()
		change.sheet.data.charts = shape.charts.clone()
		change.sheet.data.rules = shape.rules
		if change.inserted_column >= 0 {
			change.sheet.shift_column_settings(change.inserted_column, reverse)
		}
	}
	if reverse {
		for i := batch.edits.len - 1; i >= 0; i-- { batch.sheet.apply_change(batch.edits[i], true) }
	} else {
		for edit in batch.edits { batch.sheet.apply_change(edit, false) }
	}
	if charts := batch.charts {
		batch.sheet.data.charts = if reverse { charts.before.clone() } else { charts.after.clone() }
	}
	if rules := batch.rules {
		batch.sheet.data.rules = if reverse { rules.before } else { rules.after }
	}
	if batch.edits.len > 0 || batch.shapes.len > 0 || batch.rules != none { batch.sheet.invalidate_formulas() }
}

fn (mut sheet Sheet) record_batch(batch EditBatch) {
	mut applied := batch
	applied.apply(false)
	sheet.history.undo << applied
	sheet.history.redo = []
}

fn (mut sheet Sheet) undo_edit(redo bool) bool {
	mut history := sheet.history
	if redo {
		if history.redo.len == 0 { return false }
		mut batch := history.redo.last()
		history.redo.delete_last()
		batch.apply(false)
		history.undo << batch
	} else {
		if history.undo.len == 0 { return false }
		mut batch := history.undo.last()
		history.undo.delete_last()
		batch.apply(true)
		history.redo << batch
	}
	return true
}

fn (mut sheet Sheet) grow_apply(rows int, columns int, requested []vtk.TableCellEdit) ! {
	if rows > max_rows || columns > max_columns { return error('Sheet supports up to ${max_rows} rows × ${max_columns} columns') }
	if rows == sheet.data.cells.len && columns == sheet.columns() {
		sheet.apply(requested)!
		return
	}
	sheet.validate_choices(requested)!
	before := sheet.shape()
	mut cells := [][]string{len: rows, init: []string{len: columns}}
	for row, source in sheet.data.cells { copy(mut cells[row], source) }
	for edit in requested { cells[edit.row][edit.column] = edit.value }
	sheet.record_batch(EditBatch{sheet: &sheet, shapes: [ShapeChange{
		sheet: &sheet, before: before, after: SheetShape{...before, cells: cells}
	}]})
}

fn (mut sheet Sheet) insert_at(index int, column bool) ! {
	current := if column { sheet.columns() } else { sheet.data.cells.len }
	limit := if column { max_columns } else { max_rows }
	if index < 0 || index > current || current == limit { return error('Cannot insert beyond the sheet limit') }
	peers := if directory := sheet.directory { directory.sheets } else { [&sheet] }
	mut shapes := []ShapeChange{}
	for peer in peers {
		target := peer == &sheet
		mut changed := target
		mut cells := [][]string{cap: peer.data.cells.len + 1}
		movement := ReferenceMovement{
			insert_at: index
			insert_column: column
			local: target
			sheet_name: sheet.data.name
		}
		for row, original in peer.data.cells {
			if target && !column && row == index { cells << []string{len: sheet.columns()} }
			mut values := []string{cap: original.len + 1}
			for col, raw in original {
				if target && column && col == index { values << '' }
				value := rewrite_formula(raw, movement)
				changed = changed || value != raw
				values << value
			}
			if target && column && index == original.len { values << '' }
			cells << values
		}
		if target && !column && index == peer.data.cells.len { cells << []string{len: sheet.columns()} }
		if !changed { continue }
		mut styles := map[string]vtk.TableCellStyle{}
		mut formats := map[string]CellFormat{}
		for key, style in peer.data.styles { styles[if target { inserted_address(key, index, column) } else { key }] = style }
		for key, format in peer.data.formats { formats[if target { inserted_address(key, index, column) } else { key }] = format }
		mut charts := peer.data.charts.clone()
		if target {
			for mut chart in charts {
				if column {
					chart.columns = chart.columns.map(it + int(it >= index))
				} else {
					chart.rows = chart.rows.map(it + int(it >= index))
				}
			}
		}
		rules := if target {
			CellRules{
				dropdowns: peer.data.rules.dropdowns.map(DropdownRule{...it, region: it.region.shifted(index, column)})
				conditions: peer.data.rules.conditions.map(ConditionalRule{...it, region: it.region.shifted(index, column)})
			}
		} else { peer.data.rules }
		shapes << ShapeChange{
			sheet: peer
			before: peer.shape()
			after: SheetShape{cells: cells, styles: styles, formats: formats, charts: charts, rules: rules}
			inserted_column: if target && column { index } else { -1 }
		}
	}
	sheet.record_batch(EditBatch{sheet: &sheet, shapes: shapes})
}

fn inserted_address(key string, index int, is_column bool) string {
	row, column := cell_address(key) or { return key }
	return address(row + int(!is_column && row >= index), column + int(is_column && column >= index))
}

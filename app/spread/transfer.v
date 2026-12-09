module spread

import math
import strconv
import vtk

struct CopiedCell {
	row int
	column int
	raw string
	value string
}

@[heap]
struct SheetClipboard {
	rows [][]CopiedCell
}

fn copy_sheet_range(mut c vtk.Ctl, mut app vtk.App) {
	mut current := c.context[SheetView]() or { return }
	range := c.table_selection()
	if range.x < 0 { return }
	mut rows := [][]CopiedCell{cap: range.y2 - range.y + 1}
	mut visiting := map[string]bool{}
	for y in range.y .. range.y2 + 1 {
		mut cells := []CopiedCell{cap: range.x2 - range.x + 1}
		row := c.table_row_at(y)
		for x in range.x .. range.x2 + 1 {
			column := c.table_column_at(x)
			raw := current.sheet.raw(row, column)
			mut value := raw
			if raw.starts_with('=') {
				if number := current.sheet.number(row, column, mut visiting) {
					value = if number == 0 || (math.abs(number) >= 1e-6 && math.abs(number) < 1e12) {
						strconv.f64_to_str_l(number).trim_string_right('.0')
					} else { strconv.f64_to_str(number, 17) }
				} else { value = err.msg() }
			}
			cells << CopiedCell{row: row, column: column, raw: raw, value: value}
		}
		rows << cells
	}
	app.clipboard_set_with(c.table_selection_text(), &SheetClipboard{rows: rows})
}

fn (mut current SheetView) paste_text(text string) ! {
	data := vtk.parse_table_data(text, `\t`)!
	mut rows := [][]CopiedCell{cap: data.len}
	for row in data {
		rows << row.map(CopiedCell{row: -1, column: -1, raw: it})
	}
	current.paste_rows(rows)!
}

fn (mut current SheetView) paste(values_only bool, app &vtk.App) ! {
	if copied := app.clipboard_data[SheetClipboard]() {
		if !values_only {
			current.paste_rows(copied.rows)!
		} else {
			current.paste_rows(copied.rows.map(it.map(CopiedCell{row: -1, column: -1, raw: it.value})))!
		}
		return
	}
	current.paste_text(app.clipboard_text())!
}

fn (mut current SheetView) paste_rows(rows [][]CopiedCell) ! {
	grid := current.grid
	range := grid.table_selection()
	if range.x < 0 { return error('Select a cell first') }
	mut row_count, mut columns := grid.row_count, current.sheet.columns()
	visible_rows := grid.table_view_row_count()
	mut edits := []vtk.TableCellEdit{}
	for dy, cells in rows {
		y := range.y + dy
		row := if y < visible_rows { grid.table_row_at(y) } else { grid.row_count + y - visible_rows }
		row_count = vtk.clamp(row + 1, row_count, max_rows + 1)
		for dx, cell in cells {
			x := range.x + dx
			column := if x < current.sheet.columns() { grid.table_column_at(x) } else { x }
			columns = vtk.clamp(column + 1, columns, max_columns + 1)
			value := if cell.row < 0 { cell.raw } else { translate_formula(cell.raw, row - cell.row, column - cell.column) }
			edits << vtk.TableCellEdit{row: row, column: column, value: value}
		}
	}
	if row_count == grid.row_count && columns == current.sheet.columns() {
		current.grid.table_apply(edits)!
		return
	}
	current.sheet.grow_apply(row_count, columns, edits)!
	current.view.refresh_tables()
	current.view.workbook_changed()
}

fn (mut current SheetView) fill(right bool) ! {
	grid := current.grid
	range := grid.table_selection()
	if range.x < 0 { return error('Select a range first') }
	mut edits := []vtk.TableCellEdit{}
	for y in range.y .. range.y2 + 1 {
		row := grid.table_row_at(y)
		source_row := if right { row } else { grid.table_row_at(range.y) }
		for x in range.x .. range.x2 + 1 {
			column := grid.table_column_at(x)
			source_column := if right { grid.table_column_at(range.x) } else { column }
			if source_row == row && source_column == column { continue }
			raw := current.sheet.raw(source_row, source_column)
			edits << vtk.TableCellEdit{row: row, column: column, value: translate_formula(raw, row - source_row, column - source_column)}
		}
	}
	current.grid.table_apply(edits)!
}

module spread

import vtk

struct CopiedCell {
	row int
	column int
	raw string
}

@[heap]
struct SheetClipboard {
	rows [][]CopiedCell
}

fn copy_sheet_range(mut c vtk.Ctl, mut app vtk.App) {
	current := c.context[SheetView]() or { return }
	range := c.table_selection()
	if range.x < 0 { return }
	mut rows := [][]CopiedCell{cap: range.y2 - range.y + 1}
	for y in range.y .. range.y2 + 1 {
		mut cells := []CopiedCell{cap: range.x2 - range.x + 1}
		row := c.table_row_at(y)
		for x in range.x .. range.x2 + 1 {
			column := c.table_column_at(x)
			cells << CopiedCell{row: row, column: column, raw: current.sheet.raw(row, column)}
		}
		rows << cells
	}
	app.clipboard_set_with(c.table_selection_text(), &SheetClipboard{rows: rows})
}

fn (mut current SheetView) paste_text(text string) ! {
	current.grid.table_paste(text)!
}

fn (mut current SheetView) paste(values_only bool, app &vtk.App) ! {
	if !values_only {
		if copied := app.clipboard_data[SheetClipboard]() {
			range := current.grid.table_selection()
			if range.x < 0 { return error('Select a cell first') }
			mut edits := []vtk.TableCellEdit{}
			for dy, cells in copied.rows {
				row := current.grid.table_row_at(range.y + dy)
				for dx, cell in cells {
					column := current.grid.table_column_at(range.x + dx)
					if row < 0 || column < 0 { return error('Paste extends past the sheet') }
					edits << vtk.TableCellEdit{row: row, column: column, value: translate_formula(cell.raw, row - cell.row, column - cell.column)}
				}
			}
			current.grid.table_apply(edits)!
			return
		}
	}
	current.paste_text(app.clipboard_text())!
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

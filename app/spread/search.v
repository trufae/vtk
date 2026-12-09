module spread

import vtk

@[heap]
struct CellSearch {
mut:
	current &SheetView
	query &vtk.Ctl
	replacement &vtk.Ctl
	message &vtk.Ctl
}

fn find_cell(mut c vtk.Ctl, mut _ vtk.App) {
	mut search := c.context[CellSearch]() or { return }
	query := search.query.text()
	if query == '' { search.message.set_text('Enter text to find'); return }
	mut grid := search.current.grid
	columns := search.current.sheet.columns()
	total := grid.table_view_row_count() * columns
	x := grid.table_view_column(grid.table_selected_column())
	y := grid.table_view_row(grid.get_value())
	start := y * columns + x
	for step in 1 .. total + 1 {
		index := (start + step + total) % total
		row := index / columns
		column := index % columns
		if search.current.sheet.raw(grid.table_row_at(row), grid.table_column_at(column)).contains(query) {
			grid.table_select(column, row, column, row)
			search.message.set_text('Found at ${address(grid.get_value(), grid.table_selected_column())}')
			return
		}
	}
	search.message.set_text('No matches')
}

fn replace_cells(mut c vtk.Ctl, mut _ vtk.App) {
	mut search := c.context[CellSearch]() or { return }
	query := search.query.text()
	if query == '' { search.message.set_text('Enter text to replace'); return }
	mut edits := []vtk.TableCellEdit{}
	for row, cells in search.current.sheet.data.cells {
		for column, raw in cells {
			if raw.contains(query) {
				value := raw.replace(query, search.replacement.text())
				if raw != value { edits << vtk.TableCellEdit{row: row, column: column, value: value} }
			}
		}
	}
	if edits.len == 0 { search.message.set_text('No cells changed'); return }
	search.current.grid.table_apply(edits) or { search.message.set_text(err.msg()); return }
	search.message.set_text('Updated ${edits.len} cells')
}

fn (mut current SheetView) show_search(mut app vtk.App) {
	mut body := vtk.box(true)
	mut query := vtk.entry('', 0)
	mut replacement := vtk.entry('', 0)
	mut message := vtk.label('Matches raw cell text and formulas, case-sensitive')
	mut search := &CellSearch{current: &current, query: query, replacement: replacement, message: message}
	mut next := vtk.button('Find next')
	mut replace := vtk.button('Replace all')
	query.set_context(search)
	next.set_context(search)
	replace.set_context(search)
	query.submit, next.changed, replace.changed = find_cell, find_cell, replace_cells
	mut buttons := vtk.button_bar()
	buttons.add(mut next)
	buttons.add(mut replace)
	mut find_label := vtk.label('Find')
	mut replace_label := vtk.label('Replace with')
	body.add(mut find_label)
	body.add(mut query)
	body.add(mut replace_label)
	body.add(mut replacement)
	body.add(mut message)
	body.add(mut buttons)
	mut dialog := app.dialog('Find and replace', mut body)
	app.set_focus(query)
	app.modal_for(mut dialog, current.view.window)
	app.destroy_ctl(mut dialog)
}

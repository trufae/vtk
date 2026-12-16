module spread

import io.util
import os
import vtk

fn test_cell_context_menu_keeps_ranges_and_targets_other_cells() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut view := create_view(mut app, demo_book())
	current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	grid.table_select(1, 1, 2, 2)
	app.redraw()
	range := grid.table_selection()
	cell := grid.table_cell_rect(2, 2)
	app.dispatch(vtk.Event{kind: .mouse, button: .right, pressed: true, x: cell.x, y: cell.y})
	assert grid.table_selection() == range
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert app.clipboard_text() == '4\t3.5\n12\t0.75'
	other := grid.table_cell_rect(1, 0)
	app.dispatch(vtk.Event{kind: .mouse, button: .left, ctrl: true, pressed: true, x: other.x, y: other.y})
	assert grid.table_selection() == vtk.TableRange{0, 1, 0, 1}
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert grid.table_editing()
}

fn test_spreadsheet_uses_table_api_for_ranges_paste_sort_edit_and_undo() ! {
	mut app := vtk.new_app()
	app.desktop = false
	app.ctrl_c = .copy
	mut view := create_view(mut app, demo_book())
	mut current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	app.redraw()
	assert grid.table.selection == .cells && grid.table.editable && view.tabs.reorderable
	assert grid.table_select(1, 1, 2, 2)
	app.dispatch(vtk.Event{key: `c`, ctrl: true})
	assert app.clipboard_text() == '4\t3.5\n12\t0.75'
	grid.table_select(1, 1, 1, 1)
	app.dispatch(vtk.Event{kind: .paste, text: '10\t2'})
	assert current.sheet.display(1, 3) == '20'
	view.action(.undo, mut app)
	assert current.sheet.display(1, 3) == '14'
	view.action(.redo, mut app)
	assert current.sheet.display(1, 3) == '20'
	grid.table_sort(1, .descending)
	assert grid.get_value() == 1 && grid.table_cell(grid.get_value(), 0) == 'Notebook'
	app.dispatch(vtk.Event{key: `=`})
	assert grid.table_editing() && app.window_list().len == 1
	app.dispatch(vtk.Event{kind: .paste, text: '2+3'})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert current.sheet.raw(1, 1) == '=2+3' && current.sheet.display(1, 1) == '5'
	assert !grid.table_editing()
	app.redraw()
	assert app.snapshot().contains('Notebook')
}

fn test_sheet_tabs_reorder_models_and_selection_modes_are_configurable() {
	mut app := vtk.new_app()
	app.desktop = false
	mut view := create_view(mut app, demo_book())
	app.redraw()
	tab_rect := view.tabs.rect()
	x, y := tab_rect.x + 4, tab_rect.y + tab_rect.h - 1
	target := view.tabs.rect().x + 2 + vtk.text_width('Budget') + 5 + 5
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: x, y: y})
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, motion: true, x: target, y: y})
	app.dispatch(vtk.Event{kind: .mouse, button: .left, x: target, y: y})
	assert view.book.sheets[1].data.name == 'Budget'
	assert view.tabs.get_value() == 1
	mut current := view.current() or { panic('missing sheet') }
	assert current.sheet.data.name == 'Budget'
	for i, action in [SheetAction.select_rows, .select_columns, .select_cells] {
		view.action(action, mut app)
		assert int(current.grid.table.selection) == i + 1
	}
}

fn test_blank_book_address_range_and_inline_cancel() {
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	mut view := create_view(mut app, blank_book())
	mut current := view.current() or { panic('missing sheet') }
	app.redraw()
	assert !app.snapshot().contains('Multiple') && !app.snapshot().contains('Notebook')
	view.address.set_text('B2:C3')
	select_address(mut view.address, mut app)
	assert current.grid.table_selection() == vtk.TableRange{x: 1, y: 1, x2: 2, y2: 2}
	app.dispatch(vtk.Event{key: `x`})
	app.dispatch(vtk.Event{key: int(vtk.Key.escape)})
	assert !current.grid.table_editing()
	assert current.sheet.raw(2, 2) == ''
	assert !view.book.dirty()
}

fn test_clipboard_and_fill_distinguish_formulas_from_values() {
	mut app := vtk.new_app()
	app.desktop = false
	app.ctrl_c = .copy
	defer { app.fini() }
	mut view := create_view(mut app, demo_book())
	mut current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	grid.table_select(3, 1, 3, 1)
	app.dispatch(vtk.Event{key: `c`, ctrl: true})
	assert app.clipboard_text() == '14'
	grid.table_select(3, 2, 3, 2)
	app.dispatch(vtk.Event{key: `v`, ctrl: true})
	assert current.sheet.raw(2, 3) == '=B3*C3'
	app.dispatch(vtk.Event{key: `v`, ctrl: true, shift: true})
	assert current.sheet.raw(2, 3) == '14'
	grid.table_select(3, 1, 3, 3)
	app.dispatch(vtk.Event{key: `d`, ctrl: true})
	assert current.sheet.raw(2, 3) == '=B3*C3'
	assert current.sheet.raw(3, 3) == '=B4*C4'
}

fn test_pasting_grows_both_axes_and_undo_restores_the_dimensions() {
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	mut view := create_view(mut app, blank_book())
	mut current := view.current() or { panic('missing sheet') }
	current.grid.table_select(11, 39, 11, 39)
	app.dispatch(vtk.Event{kind: .paste, text: '1\t2\n3\t4'})
	assert current.grid.row_count == 41 && current.sheet.columns() == 13
	assert current.grid.table_column_at(12) == 12
	assert current.sheet.raw(40, 12) == '4'
	view.action(.undo, mut app)
	assert current.grid.row_count == 40 && current.sheet.columns() == 12
	assert current.grid.table_column_at(12) == -1
	assert !view.book.dirty()
}

fn test_sort_filter_frozen_rows_and_width_survive_reopening() ! {
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	path := util.temp_dir(pattern: 'vtk-sheet-views-')!
	defer { os.rmdir_all(path) or {} }
	mut view := create_view(mut app, demo_book())
	mut current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	grid.table_sort(1, .ascending)
	assert grid.table_row_at(0) == 0
	assert grid.table_row_at(1) == 1
	grid.table_set_column_width(0, 27)
	current.sheet.data.layout.filter_text = 'o'
	current.sheet.data.layout.frozen = 1
	current.apply_layout()
	assert grid.table_view_row_count() == 4
	assert grid.table_row_at(0) == 0
	current.sheet.data.views << NamedSheetLayout{name: 'Filtered items', layout: current.sheet.data.layout}
	file := os.join_path(path, 'views.vtksheet')
	view.book.save(file)!
	view.replace_book(load_book(file)!, mut app)
	current = view.current() or { panic('missing sheet') }
	grid = current.grid
	assert grid.table.frozen_rows == 1
	assert grid.table_view_row_count() == 4
	assert grid.table_column_width(0) == 27
	assert current.sheet.data.views[0].name == 'Filtered items'
	assert grid.table_row_at(0) == 0
	assert !view.book.dirty()
}

fn test_formula_bar_draft_stays_with_its_cell_and_ctrl_arrow_jumps_data() {
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	mut view := create_view(mut app, demo_book())
	mut current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	grid.table_select(3, 1, 3, 1)
	app.set_focus(view.formula)
	view.formula.replace_range(0, view.formula.text().len, '=av')
	app.dispatch(vtk.Event{key: int(vtk.Key.f4)})
	assert view.formula.text() == '=AVG('
	view.formula.replace_selection('B2:B4)')
	grid.table_select(0, 1, 0, 1)
	assert current.sheet.raw(1, 3) == '=AVG(B2:B4)'
	assert current.sheet.raw(1, 0) == 'Notebook'
	app.set_focus(grid)
	app.dispatch(vtk.Event{key: int(vtk.Key.down), ctrl: true})
	assert grid.get_value() == 5
	_, direction := grid.table_sort_state()
	assert direction == .none
}

fn test_inserting_a_column_preserves_filter_sort_and_width_on_the_existing_data() {
	mut app := vtk.new_app()
	app.desktop = false
	defer { app.fini() }
	mut view := create_view(mut app, demo_book())
	mut current := view.current() or { panic('missing sheet') }
	mut grid := current.grid
	grid.table_set_column_width(1, 21)
	grid.table_sort(1, .ascending)
	current.sheet.data.layout.filter_column = 1
	current.sheet.data.layout.filter_text = '12'
	current.apply_layout()
	assert grid.table_view_row_count() == 2 && grid.table_row_at(1) == 2
	grid.table_select(0, 0, 0, 0)
	view.action(.insert_column, mut app)
	column, direction := grid.table_sort_state()
	assert column == 2 && direction == .ascending
	assert grid.table_column_width(2) == 21
	assert grid.table_view_row_count() == 2 && grid.table_row_at(1) == 2
	view.action(.undo, mut app)
	restored_column, _ := grid.table_sort_state()
	assert restored_column == 1 && grid.table_column_width(1) == 21
	assert current.sheet.data.layout.filter_column == 1
	assert grid.table_view_row_count() == 2 && grid.table_row_at(1) == 2
}

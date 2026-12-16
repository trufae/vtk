module spread

import math
import os
import strconv
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Spread'
	icon:        '+'
	description: 'Edit spreadsheets and charts'
	category:    'office'
	author:      'pancake'
}

const recent_scope = 'sheets'

enum SheetAction {
	new_book demo new_sheet open save save_as import_csv export_csv quit edit
	apply copy paste paste_values fill_down fill_right undo redo ascending descending reset color clear_color
	chart open_chart commands format select_cells select_rows select_columns help about
	find insert_row insert_column format_general format_currency format_percent format_date
	filter_rows clear_filter freeze_rows unfreeze_rows toggle_heading save_view open_view
	add_dropdown clear_dropdown choose_dropdown conditional_format clear_conditions
	recover remove_recovery
}

@[heap]
struct BookView {
mut:
	book Book
	window &vtk.Ctl
	tabs &vtk.Ctl
	formula &vtk.Ctl
	formula_target ?FormulaTarget
	address &vtk.Ctl
	status &vtk.Ctl
	format_menu &vtk.Ctl
	modified bool
	recovery_path string
	recovery_hook int
	recovery_pending bool
	recovery_failed bool
}

@[heap]
struct SheetView {
mut:
	view &BookView
	sheet &Sheet
	grid &vtk.Ctl
	chart_pane &vtk.Ctl
	chart_view ?&ChartView
}

struct FormulaTarget {
	grid &vtk.Ctl
	row int
	column int
}

fn sheet_cell(c &vtk.Ctl, row int, column int) string {
	mut context := c.context[SheetView]() or { return '' }
	return context.sheet.formatted(row, column)
}

fn sheet_raw(c &vtk.Ctl, row int, column int) string {
	context := c.context[SheetView]() or { return '' }
	return context.sheet.raw(row, column)
}

fn sheet_edit(mut c vtk.Ctl, edits []vtk.TableCellEdit) ! {
	mut context := c.context[SheetView]() or { return error('missing sheet context') }
	context.sheet.apply(edits)!
	context.view.workbook_changed()
}

fn sheet_style(c &vtk.Ctl, row int, column int) vtk.TableCellStyle {
	mut context := c.context[SheetView]() or { return vtk.TableCellStyle{} }
	mut style := context.sheet.data.styles[address(row, column)] or { vtk.TableCellStyle{} }
	if color := context.sheet.conditional_color(row, column) { style = background_style(color, style) }
	choices := context.sheet.dropdown(row, column)
	if choices.len > 0 { style = vtk.TableCellStyle{...style, marker: '▾'} }
	raw := context.sheet.raw(row, column)
	if row < context.sheet.data.layout.headers && raw != '' { style = vtk.TableCellStyle{...style, attr: style.attr | vtk.bold} }
	if raw.starts_with('=') && raw !in choices {
		if context.sheet.display(row, column).starts_with('#') { return vtk.TableCellStyle{...style, fg: vtk.red, attr: style.attr | vtk.bold} }
		return vtk.TableCellStyle{...style, align: .right}
	}
	if _ := strconv.atof64(raw.trim_space()) { return vtk.TableCellStyle{...style, align: .right} }
	return style
}

fn sheet_compare(c &vtk.Ctl, left int, right int, column int) int {
	mut context := c.context[SheetView]() or { return 0 }
	left_blank := context.sheet.raw(left, column).trim_space() == ''
	right_blank := context.sheet.raw(right, column).trim_space() == ''
	if left_blank || right_blank {
		_, direction := c.table_sort_state()
		return (int(left_blank) - int(right_blank)) * if direction == .descending { -1 } else { 1 }
	}
	mut visiting := map[string]bool{}
	a := context.sheet.number(left, column, mut visiting) or {
		context.sheet.number(right, column, mut visiting) or {
			return compare_strings(context.sheet.display(left, column).to_lower(), context.sheet.display(right, column).to_lower())
		}
		return 1
	}
	b := context.sheet.number(right, column, mut visiting) or { return -1 }
	return if a < b { -1 } else if a > b { 1 } else { 0 }
}

fn (view &BookView) current() ?&SheetView {
	pages := view.tabs.children()
	if view.tabs.get_value() < 0 || view.tabs.get_value() >= pages.len { return none }
	return pages[view.tabs.get_value()].context[SheetView]()
}

fn (mut view BookView) update() {
	mut current := view.current() or { return }
	grid := current.grid
	view.window.set_text('VTK Sheets · ${if view.book.path == '' { 'Untitled' } else { os.file_name(view.book.path) }}${if view.modified { ' *' } else { '' }}')
	range := grid.table_selection()
	if target := view.formula_target {
		view.address.set_text(address(target.row, target.column))
	} else if range.x >= 0 {
		view.address.set_text(address(grid.get_value(), grid.table_selected_column()))
		view.formula.set_text(current.sheet.raw(grid.get_value(), grid.table_selected_column()))
	} else { view.address.set_text(''); view.formula.set_text('') }
	view.status.set_text(current.selection_summary(range))
}

fn (mut view BookView) workbook_changed() {
	view.modified = view.book.dirty()
	view.recovery_pending = view.recovery_path != ''
	for page in view.tabs.children() {
		if context := page.context[SheetView]() {
			if mut chart := context.chart_view { chart.refresh() }
		}
	}
	view.update()
}

fn (mut current SheetView) selection_summary(range vtk.TableRange) string {
	shown := if current.grid.table_view_row_count() < current.grid.row_count {
		'   ${current.grid.table_view_row_count()}/${current.grid.row_count} rows'
	} else { '' }
	if range.x < 0 { return 'No selection${shown}' }
	if range.x == range.x2 && range.y == range.y2 { return 'F2 Edit   F3 Commands${shown}' }
	mut count, mut numeric := 0, 0
	mut sum := f64(0)
	mut visiting := map[string]bool{}
	for y in range.y .. range.y2 + 1 {
		row := current.grid.table_row_at(y)
		for x in range.x .. range.x2 + 1 {
			column := current.grid.table_column_at(x)
			if current.sheet.raw(row, column).trim_space() == '' { continue }
			count++
			value := current.sheet.number(row, column, mut visiting) or { continue }
			if math.is_nan(value) || math.is_inf(value, 0) { continue }
			numeric++
			sum += value
		}
	}
	size := '${range.y2 - range.y + 1} × ${range.x2 - range.x + 1}   Count ${count}'
	return (if numeric == 0 { size } else {
		'${size}   Sum ${display_number(sum)}   Average ${display_number(sum / numeric)}'
	}) + shown
}

fn sheet_selected(mut c vtk.Ctl, mut app vtk.App) {
	mut context := c.context[SheetView]() or { return }
	context.view.commit_formula() or {
		app.notify(err.msg(), 3000)
		app.set_focus(context.view.formula)
		return
	}
	context.view.update()
}

fn sheet_changed(mut c vtk.Ctl, mut app vtk.App) {
	sheet_selected(mut c, mut app)
}

fn sheet_tab_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[BookView]() or { return }
	view.commit_formula() or {
		app.notify(err.msg(), 3000)
		app.set_focus(view.formula)
		return
	}
	if mut current := view.current() { current.grid.table_data_changed() }
	view.update()
}

fn sheet_tab_moved(mut c vtk.Ctl, from int, to int, mut _ vtk.App) {
	mut view := c.context[BookView]() or { return }
	sheet := view.book.sheets[from]
	view.book.sheets.delete(from)
	view.book.sheets.insert(to, sheet)
	view.workbook_changed()
}

fn formula_key(mut c vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
	mut view := c.context[BookView]() or { return false }
	if event.key == int(vtk.Key.escape) {
		view.formula_target = none
		view.update()
		if current := view.current() { app.set_focus(current.grid) }
		return true
	}
	if event.ctrl && event.key_id() in [int(`z`), int(`y`)] { return false }
	if c == view.formula && (event.key == int(vtk.Key.f4) || (event.ctrl && event.key == int(vtk.Key.space))) {
		prefix, names := formula_suggestions(c.text())
		if names.len > 0 { c.replace_range(c.text().len - prefix.len, c.text().len, names[0] + '(') }
		return true
	}
	return view.key(event, mut app)
}

fn formula_changed(mut c vtk.Ctl, mut _ vtk.App) {
	mut view := c.context[BookView]() or { return }
	if view.formula_target == none {
		current := view.current() or { return }
		if current.grid.table_selection().x < 0 { view.update(); return }
		view.formula_target = FormulaTarget{grid: current.grid, row: current.grid.get_value(), column: current.grid.table_selected_column()}
	}
	_, names := formula_suggestions(c.text())
	if names.len > 0 {
		view.status.set_text('${names.join("  ")}   F4 completes first match')
	} else if mut current := view.current() {
		view.status.set_text(current.selection_summary(current.grid.table_selection()))
	}
}

fn (mut view BookView) commit_formula() ! {
	mut target := view.formula_target or { return }
	view.formula_target = none
	target.grid.table_apply([vtk.TableCellEdit{row: target.row, column: target.column, value: view.formula.text()}]) or {
		view.formula_target = target
		return err
	}
}

fn select_address(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[BookView]() or { return }
	mut current := view.current() or { return }
	parts := c.text().split(':')
	if parts.len < 1 || parts.len > 2 { app.notify('Enter a cell or range like A1:C5', 2500); return }
	first_row, first_column := cell_address(parts[0]) or { app.notify('Invalid cell address', 2500); return }
	last_row, last_column := cell_address(parts.last()) or { app.notify('Invalid cell address', 2500); return }
	mut grid := current.grid
	if !grid.table_select(grid.table_view_column(first_column), grid.table_view_row(first_row),
		grid.table_view_column(last_column), grid.table_view_row(last_row)) {
		app.notify('Address is outside the visible sheet', 2500)
		return
	}
	view.update()
	app.set_focus(grid)
}

fn book_action(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[BookView]() or { return }
	cmd := SheetAction.from(c.data) or { return }
	view.action(cmd, mut app)
}

fn book_key(mut c vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
	mut view := c.context[BookView]() or { return false }
	return view.key(event, mut app)
}

fn sheet_key(mut c vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
	mut context := c.context[SheetView]() or { return false }
	if !c.table_editing() {
		if event.alt && event.key == int(vtk.Key.down) && context.sheet.dropdown(c.get_value(), c.table_selected_column()).len > 0 {
			context.view.action(.choose_dropdown, mut app)
			return true
		}
		if event.kind == .paste {
			context.paste_text(event.text) or { app.notify(err.msg(), 3000) }
			return true
		}
		if event.ctrl {
			if !event.alt && context.jump_cells(event) { return true }
			action := match event.key_id() {
				`v` { if event.shift { SheetAction.paste_values } else { SheetAction.paste } }
				`d` { SheetAction.fill_down }
				`r` { SheetAction.fill_right }
				else { return context.view.key(event, mut app) }
			}
			context.view.action(action, mut app)
			return true
		}
	} else if event.ctrl && event.key_id() in [int(`z`), int(`y`)] {
		return false
	}
	return context.view.key(event, mut app)
}

fn (mut current SheetView) jump_cells(event vtk.Event) bool {
	dx, dy := match event.key {
		int(vtk.Key.left) { -1, 0 }
		int(vtk.Key.right) { 1, 0 }
		int(vtk.Key.up) { 0, -1 }
		int(vtk.Key.down) { 0, 1 }
		else { return false }
	}
	mut grid := current.grid
	x, y := grid.table_view_column(grid.table_selected_column()), grid.table_view_row(grid.get_value())
	if x < 0 || y < 0 { return true }
	mut next_x, mut next_y := x, y
	rows, columns := grid.table_view_row_count(), current.sheet.columns()
	if x + dx < 0 || x + dx >= columns || y + dy < 0 || y + dy >= rows { return true }
	in_data := current.sheet.raw(grid.table_row_at(y), grid.table_column_at(x)) != ''
		&& current.sheet.raw(grid.table_row_at(y + dy), grid.table_column_at(x + dx)) != ''
	for next_x + dx >= 0 && next_x + dx < columns && next_y + dy >= 0 && next_y + dy < rows {
		value := current.sheet.raw(grid.table_row_at(next_y + dy), grid.table_column_at(next_x + dx))
		if in_data && value == '' { break }
		next_x, next_y = next_x + dx, next_y + dy
		if !in_data && value != '' { break }
	}
	range := grid.table_selection()
	anchor_x := if event.shift { if x == range.x { range.x2 } else { range.x } } else { next_x }
	anchor_y := if event.shift { if y == range.y { range.y2 } else { range.y } } else { next_y }
	grid.table_select(anchor_x, anchor_y, next_x, next_y)
	return true
}

fn (mut view BookView) key(event vtk.Event, mut app vtk.App) bool {
	if event.key == int(vtk.Key.f3) {
		view.action(.commands, mut app)
		return true
	}
	if !event.ctrl { return false }
	action := match event.key_id() {
		`s` { if event.shift { SheetAction.save_as } else { SheetAction.save } }
		`o` { SheetAction.open }
		`n` { if event.shift { SheetAction.new_sheet } else { SheetAction.new_book } }
		`/` { SheetAction.commands }
		`f` { SheetAction.find }
		`q` { SheetAction.quit }
		`z` { if event.shift { SheetAction.redo } else { SheetAction.undo } }
		`y` { SheetAction.redo }
		else { return false }
	}
	view.action(action, mut app)
	return true
}

fn book_closing(mut c vtk.Ctl, mut app vtk.App) bool {
	mut view := c.context[BookView]() or { return true }
	return view.may_replace_workbook(mut app)
}

fn (mut view BookView) may_replace_workbook(mut app vtk.App) bool {
	if !view.finish_edits(mut app) { return false }
	if !view.book.dirty() { return true }
	return match common.ask_unsaved(mut app, view.window, 'Unsaved workbook') {
		.save { view.save(false, mut app) }
		.discard { true }
		.cancel { false }
	}
}

fn (mut view BookView) finish_edits(mut app vtk.App) bool {
	view.commit_formula() or { app.notify(err.msg(), 3000); return false }
	for page in view.tabs.children() {
		if mut context := page.context[SheetView]() {
			context.grid.table_finish_edit(true) or { app.notify(err.msg(), 3000); return false }
		}
	}
	return true
}

fn sheet_context_menu(mut grid vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	row, column := grid.table_cell_at(e.x, e.y) or { return false }
	mut context := grid.context[SheetView]() or { return false }
	context.view.commit_formula() or { app.notify(err.msg(), 3000); return false }
	grid.table_finish_edit(true) or { app.notify(err.msg(), 3000); return false }
	x, y := grid.table_view_column(column), grid.table_view_row(row)
	if x < 0 || y < 0 { return false }
	range := grid.table_selection()
	if x < range.x || x > range.x2 || y < range.y || y > range.y2 {
		grid.table_select(x, y, x, y)
	}
	app.set_focus(grid)
	return true
}

fn (mut view BookView) add_sheet(sheet &Sheet) {
	mut grid := vtk.table(sheet_cell, sheet.data.cells.len)
	for column in 0 .. sheet.columns() { add_grid_column(mut grid, column, sheet.data.widths) }
	grid.table.selection = .cells
	grid.table.multi_select = true
	grid.table.sortable = true
	grid.table.reorderable_columns = true
	grid.table.resizable_columns = true
	grid.table.reorderable_rows = true
	grid.table.row_numbers = true
	grid.table.grid_lines = true
	grid.table.accent_headers = true
	grid.table.editable = true
	grid.table.inline_edit = true
	grid.table.pasteable = true
	grid.table.tab_navigation = true
	grid.table.edit = sheet_edit
	grid.table.copy_range = copy_sheet_range
	grid.table.marker_pressed = choose_dropdown_at_cell
	grid.table.edit_value = sheet_raw
	grid.table.cell_style = sheet_style
	grid.table.compare = sheet_compare
	grid.table.edited = sheet_changed
	mut pane := vtk.box(true)
	pane.hidden = true
	mut workspace := vtk.split(false, 600)
	workspace.resizable = true
	workspace.add(mut grid)
	workspace.add(mut pane)
	mut context := &SheetView{view: &view, sheet: sheet, grid: grid, chart_pane: pane}
	grid.set_context(context)
	context.apply_layout()
	grid.table.sorted, grid.table.column_resized = sheet_sort_changed, sheet_width_changed
	grid.changed, grid.keyfn = sheet_selected, sheet_key
	grid.prepare_context_menu = sheet_context_menu
	mut menu := vtk.context_menu()
	for action in [SheetAction.edit, .copy, .paste, .paste_values] { view.add_command(mut menu, action) }
	menu.menu_separator()
	for action in [SheetAction.insert_row, .insert_column, .choose_dropdown, .chart] { view.add_command(mut menu, action) }
	grid.set_menu(mut menu)
	mut page := view.tabs.add_tab(sheet.data.name, mut workspace)
	page.set_context(context)
	grid.table_select(0, 0, 0, 0)
}

fn grid_default_width(column int) int { return if column == 0 { 22 } else { 13 } }

fn column_options(column int, widths []int) vtk.TableColumnOptions {
	width := widths[column] or { grid_default_width(column) }
	return vtk.TableColumnOptions{width: vtk.clamp(width, 4, 10000), min_width: 4, numeric: true}
}

fn add_grid_column(mut grid vtk.Ctl, column int, widths []int) {
	grid.table_column(column_name(column), column_options(column, widths))
}

fn (mut view BookView) refresh_tables() {
	for page in view.tabs.children() {
		mut current := page.context[SheetView]() or { continue }
		mut grid := current.grid
		mut headers := grid.children()
		columns := current.sheet.columns()
		rows := current.sheet.data.cells.len
		resized := headers.len != columns || grid.row_count != rows
		for column in headers.len .. columns { add_grid_column(mut grid, column, current.sheet.data.widths) }
		if columns < headers.len {
			for mut header in headers[columns..] { header.detach() }
		}
		if headers.len != columns {
			for column in 0 .. math.min(headers.len, columns) {
				options := column_options(column, current.sheet.data.widths)
				if grid.table_column_width(column) != options.width { grid.table_configure_column(column, options) }
			}
		}
		grid.row_count = rows
		if resized { current.apply_layout() } else { grid.table_data_changed() }
		if grid.table_selection().x < 0 { grid.table_select(0, 0, 0, 0) }
	}
}

fn (mut view BookView) replace_book(book Book, mut app vtk.App) {
	view.clear_checkpoint() or { app.notify(err.msg(), 3500) }
	for mut page in view.tabs.children() { app.destroy_ctl(mut page) }
	view.book = book
	view.modified = view.book.dirty()
	view.recovery_pending = view.modified && view.recovery_path != ''
	view.tabs.set_value(0, notify: false)
	for sheet in view.book.sheets { view.add_sheet(sheet) }
	view.update()
}

fn (mut view BookView) save(as_new bool, mut app vtk.App) bool {
	if !view.finish_edits(mut app) { return false }
	mut path := view.book.path
	if path == '' || as_new {
		path = app.file_save_for(view.window, 'Save workbook', if path == '' { 'workbook.vtksheet' } else { path }) or { return false }
		if os.exists(path) && os.abs_path(path) != os.abs_path(view.book.path) && !app.confirm_for(view.window, 'Replace workbook', 'Replace ${path}?') { return false }
	}
	view.book.save(path) or { app.notify(err.msg(), 4000); return false }
	view.clear_checkpoint() or { app.notify(err.msg(), 3500) }
	view.modified = false
	view.update()
	app.remember_recent_file(recent_scope, path)
	app.notify('Saved ${path}', 1500)
	return true
}

fn (mut view BookView) open(recent ?string, mut app vtk.App) {
	if !view.may_replace_workbook(mut app) { return }
	path := recent or { app.file_pick_for(view.window, os.getwd()) or { return } }
	book := load_book(path) or { app.notify(err.msg(), 4000); return }
	view.replace_book(book, mut app)
	if selected := view.current() { app.set_focus(selected.grid) }
	app.remember_recent_file(recent_scope, path)
}

fn open_recent_workbook(mut window vtk.Ctl, path string, mut app vtk.App) {
	mut view := window.context[BookView]() or { return }
	view.open(path, mut app)
}

fn (mut view BookView) action(action SheetAction, mut app vtk.App) {
	if action == .about {
		app.about_app_for(view.window, app_info)
		return
	}
	mut current := view.current() or { return }
	mut grid := current.grid
	view.commit_formula() or { app.notify(err.msg(), 3000); app.set_focus(view.formula); return }
	if action != .edit {
		grid.table_finish_edit(true) or { app.notify(err.msg(), 3000); return }
	}
	match action {
		.about { return } // The dialog opens before worksheet edits are committed.
		.new_book, .demo {
			if !view.may_replace_workbook(mut app) { return }
			view.replace_book(if action == .demo { demo_book() } else { blank_book() }, mut app)
		}
		.new_sheet {
			name := app.prompt_for(view.window, 'New sheet', 'Sheet name:', 'Sheet ${view.book.sheets.len + 1}') or { return }
			if name.trim_space() == '' { return }
			mut id := 1
			for sheet in view.book.sheets { id = math.max(id, sheet.data.id + 1) }
			sheet := new_sheet(id, name.trim_space(), 40, 12)
			view.book.sheets << sheet
			view.book.link_sheets()
			view.add_sheet(sheet)
			view.tabs.set_value(view.tabs.children().len - 1)
		}
		.open {
			view.open(none, mut app)
			return
		}
		.recover, .remove_recovery { view.recover_workbook(action == .remove_recovery, mut app) }
		.save, .save_as { view.save(action == .save_as, mut app) }
		.import_csv {
			path := app.file_pick_for(view.window, os.getwd()) or { return }
			text := os.read_file(path) or { app.notify(err.msg(), 4000); return }
			mut id := 1
			for sheet in view.book.sheets { id = math.max(id, sheet.data.id + 1) }
			sheet := import_csv(id, os.file_name(path), text) or { app.notify(err.msg(), 4000); return }
			view.book.sheets << sheet
			view.book.link_sheets()
			view.add_sheet(sheet)
			view.tabs.set_value(view.tabs.children().len - 1)
		}
		.export_csv {
			path := app.file_save_for(view.window, 'Export CSV', '${current.sheet.data.name}.csv') or { return }
			if os.exists(path) && !app.confirm_for(view.window, 'Replace CSV', 'Replace ${path}?') { return }
			text := current.sheet.csv_text() or { app.notify(err.msg(), 4000); return }
			os.write_file(path, text) or { app.notify(err.msg(), 4000); return }
			app.notify('Exported ${path}', 1500)
		}
		.quit { app.close(mut view.window); return }
		.edit { grid.table_begin_edit() }
		.commands { view.choose_command(mut app) }
		.format {
			r := view.format_menu.parent_ctl() or { return }
			app.open_menu(view.format_menu, r.rect().x, r.rect().y + 1)
			return
		}
		.select_cells, .select_rows, .select_columns {
			grid.table.selection = match action {
				.select_rows { .rows }
				.select_columns { .columns }
				else { .cells }
			}
			grid.invalidate()
		}
		.apply {}
		.copy { app.set_focus(grid); app.copy_focus() }
		.paste, .paste_values { current.paste(action == .paste_values, app) or { app.notify(err.msg(), 3000) } }
		.fill_down, .fill_right { current.fill(action == .fill_right) or { app.notify(err.msg(), 3000) } }
		.undo, .redo {
			if current.sheet.undo_edit(action == .redo) {
				view.refresh_tables()
				for page in view.tabs.children() {
					if mut sheet_view := page.context[SheetView]() {
						if chart := sheet_view.chart_view {
							if chart.index >= sheet_view.sheet.data.charts.len { sheet_view.hide_chart(mut app) }
						}
					}
				}
			}
		}
		.find { current.show_search(mut app) }
		.insert_row, .insert_column {
			column := action == .insert_column
			index := if column { grid.table_selected_column() } else { grid.get_value() }
			current.sheet.insert_at(index, column) or { app.notify(err.msg(), 3000); return }
			view.refresh_tables()
		}
		.format_general, .format_currency, .format_percent, .format_date {
			format := match action {
				.format_currency { CellFormat.currency }
				.format_percent { CellFormat.percent }
				.format_date { CellFormat.date }
				else { CellFormat.general }
			}
			current.set_number_format(format)
		}
		.add_dropdown, .clear_dropdown {
			current.edit_dropdown(action, mut app) or { app.notify(err.msg(), 3000) }
			grid.invalidate()
		}
		.choose_dropdown { current.choose_cell_value(mut app) or { app.notify(err.msg(), 3000) } }
		.conditional_format, .clear_conditions {
			current.edit_conditional(action, mut app) or { app.notify(err.msg(), 3000) }
			grid.invalidate()
		}
		.ascending, .descending {
			direction := if action == .ascending { vtk.TableSortDirection.ascending } else { .descending }
			range := grid.table_selection()
			if range.y >= 0 && range.y2 > range.y {
				grid.table_sort_range(grid.table_selected_column(), direction, range.y, range.y2)
			} else { grid.table_sort(grid.table_selected_column(), direction) }
		}
		.reset { grid.table_sort(grid.table_selected_column(), .none) }
		.filter_rows, .clear_filter, .freeze_rows, .unfreeze_rows, .toggle_heading, .save_view, .open_view {
			current.layout_action(action, mut app)
		}
		.chart { current.show_chart(mut app) }
		.open_chart { current.open_chart(mut app) }
		.color, .clear_color {
			range := grid.table_selection()
			if range.x < 0 { return }
			color := if action == .clear_color { -1 } else { 0x1000000 | (app.color_pick(view.window, 'Cell background', 0x2850c8) or { return }) }
			style := if color < 0 { vtk.TableCellStyle{} } else { background_style(color, vtk.TableCellStyle{}) }
			mut changes := []Change{}
			for y in range.y .. range.y2 + 1 {
				for x in range.x .. range.x2 + 1 {
					row, column := grid.table_row_at(y), grid.table_column_at(x)
					before := current.sheet.data.styles[address(row, column)] or { vtk.TableCellStyle{} }
					if before != style { changes << Change{row: row, column: column, style: true, before_style: before, after_style: style} }
				}
			}
			current.sheet.record(changes)
			grid.invalidate()
		}
		.help { app.msgbox_for(view.window, 'VTK Sheets', 'Type to replace a cell or press F2 to edit it. Enter or Tab commits; Escape cancels.\nDrag to select a range. Click row or column headers to select them.\nEnter A1 or A1:C5 in the address box to jump to a range.\nF3 finds commands. Ctrl-S saves. Ctrl-O opens. Ctrl-N starts a new workbook.\nCtrl-click a column header to sort. Drag a boundary to resize; double-click to fit.') }
	}
	if action in [.new_sheet, .import_csv, .undo, .redo, .color, .clear_color, .insert_row, .insert_column,
		.format_general, .format_currency, .format_percent, .format_date, .add_dropdown, .clear_dropdown,
		.conditional_format, .clear_conditions] {
		view.workbook_changed()
	} else { view.update() }
	if selected := view.current() { app.set_focus(selected.grid) }
}

fn create_view(mut app vtk.App, book Book) &BookView {
	width, height := app.size()
	mut window := app.window('VTK Sheets', width, height - 1, application_id: 'vtk.spreadsheet')
	mut body := vtk.box(true)
	mut toolbar := vtk.toolbar()
	mut tabs := vtk.tabs()
	tabs.reorderable = true
	tabs.set_tab_style(.button)
	tabs.set_tab_placement(.bottom)
	tabs.set_tab_add(book_action)
	tabs.data = i64(SheetAction.new_sheet)
	mut formula_row := vtk.box(false)
	mut address_label := vtk.entry('A1', 17)
	address_label.expand = false
	address_label.max_w = 13
	address_label.set_tooltip('Go to a cell or range')
	mut fx := vtk.label('ƒx')
	mut formula := vtk.entry('', 0)
	formula.expand = true
	mut status := vtk.statusbar('')
	mut format_menu := vtk.context_menu()
	mut view := &BookView{book: book, window: window, tabs: tabs, formula: formula, address: address_label, status: status, format_menu: format_menu, modified: book.dirty()}
	window.set_context(view)
	window.closing, window.keyfn = book_closing, book_key
	window.on_closed = clean_workbook_checkpoint
	window.destroy = destroy_workbook_window
	tabs.set_context(view)
	tabs.changed, tabs.reordered = sheet_tab_changed, sheet_tab_moved
	formula.set_context(view)
	formula.submit, formula.keyfn = book_action, formula_key
	formula.changed = formula_changed
	formula.data = i64(SheetAction.apply)
	address_label.set_context(view)
	address_label.submit, address_label.keyfn = select_address, formula_key
	for title, actions in {
		'File': [SheetAction.new_book, .new_sheet, .open, .save, .save_as, .import_csv, .export_csv,
			.recover, .remove_recovery, .quit]
		'Edit': [SheetAction.edit, .copy, .paste, .paste_values, .fill_down, .fill_right, .find, .undo, .redo]
		'Insert': [SheetAction.insert_row, .insert_column]
		'Data': [SheetAction.ascending, .descending, .reset, .filter_rows, .clear_filter, .chart, .open_chart,
			.add_dropdown, .choose_dropdown, .clear_dropdown]
		'View': [SheetAction.freeze_rows, .unfreeze_rows, .toggle_heading, .save_view, .open_view,
			.select_cells, .select_rows, .select_columns]
		'Help': [SheetAction.commands, .help, .demo, .about]
	} {
		mut menu := window.add_menu(title)
		for action in actions {
			view.add_command(mut menu, action)
			if action == .open { menu.add_recent_files(recent_scope, open_recent_workbook) }
		}
	}
	view.add_command(mut format_menu, .color)
	view.add_command(mut format_menu, .clear_color)
	format_menu.menu_separator()
	for action in [SheetAction.format_general, .format_currency, .format_percent, .format_date] {
		view.add_command(mut format_menu, action)
	}
	format_menu.menu_separator()
	view.add_command(mut format_menu, .conditional_format)
	view.add_command(mut format_menu, .clear_conditions)
	for title, action in {'Undo': SheetAction.undo, 'Redo': .redo, 'Format': .format, 'Chart': .chart, 'Commands': .commands} {
		mut button := vtk.toolbutton(title)
		if action == .format { button.set_menu(mut format_menu) }
		button.set_tooltip(action.caption())
		button.set_context(view)
		button.changed, button.data = book_action, i64(action)
		toolbar.add(mut button)
	}
	formula_row.add(mut address_label); formula_row.add(mut fx); formula_row.add(mut formula)
	body.add(mut toolbar); body.add(mut formula_row); body.add(mut tabs); body.add(mut status)
	window.add(mut body)
	for sheet in view.book.sheets { view.add_sheet(sheet) }
	view.update()
	app.maximize(mut window)
	if current := view.current() { app.set_focus(current.grid) }
	app.remember_recent_file(recent_scope, book.path)
	return view
}

pub fn launch(mut app vtk.App) {
	show_book(mut app, blank_book(), false)
}

pub fn open_file(mut app vtk.App, path string) {
	book := load_book(path) or { app.notify(err.msg(), 4000); return }
	show_book(mut app, book, false)
}

pub fn launch_request(mut app vtk.App, request common.LaunchRequest) {
	book := book_for_request(request) or { app.notify(err.msg(), 4000); return }
	show_book(mut app, book, '--chart' in request.args)
}

fn book_for_request(request common.LaunchRequest) !Book {
	path := request.first_path() or { return if '--chart' in request.args { demo_book() } else { blank_book() } }
	return load_book(path)!
}

fn show_book(mut app vtk.App, book Book, chart bool) {
	mut view := create_view(mut app, book)
	view.enable_recovery(mut app)
	if chart {
		if mut current := view.current() { current.grid.table_select(0, 0, math.min(3, current.sheet.columns() - 1), math.min(3, current.grid.row_count - 1)) }
		view.action(.chart, mut app)
	}
}

pub fn run_args(args []string) {
	if common.forward_launch('spreadsheet', args) { return }
	book := book_for_request(common.LaunchRequest{ args: args }) or { eprintln(err); return }
	mut app := vtk.new_app()
	app.theme = vtk.theme_preset(.modern)
	app.ctrl_c = .copy
	app.native_clipboard = true
	common.run(mut app, fn [book, args] (mut app vtk.App) {
		show_book(mut app, book, '--chart' in args)
	})
}

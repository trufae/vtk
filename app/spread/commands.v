module spread

import vtk

fn (action SheetAction) caption() string {
	return match action {
		.new_book { 'New workbook' }
		.demo { 'Open example workbook' }
		.commands { 'Find commands' }
		.edit { 'Edit cell' }
		.ascending { 'Sort ascending' }
		.descending { 'Sort descending' }
		.reset { 'Restore source order' }
		.color { 'Cell background' }
		.clear_color { 'Clear cell background' }
		.chart { 'Create chart' }
		.help { 'Spreadsheet shortcuts' }
		.find { 'Find and replace' }
		.insert_row { 'Insert row above' }
		.insert_column { 'Insert column left' }
		.format_general { 'General number format' }
		.format_currency { 'Currency ($)' }
		.format_percent { 'Percentage' }
		.format_date { 'Date (YYYY-MM-DD)' }
		.filter_rows { 'Filter by active column' }
		.freeze_rows { 'Freeze through active row' }
		.toggle_heading { 'Toggle first row as heading' }
		.add_dropdown { 'Add cell dropdown' }
		.clear_dropdown { 'Clear cell dropdowns' }
		.choose_dropdown { 'Choose dropdown value' }
		.clear_conditions { 'Clear conditional formatting' }
		.recover { 'Recover workbook' }
		.remove_recovery { 'Remove recovery copy' }
		.import_csv { 'Import CSV' }
		.export_csv { 'Export CSV' }
		else { action.str().replace('_', ' ').capitalize() }
	}
}

fn (view &BookView) add_command(mut menu vtk.Ctl, action SheetAction) {
	shortcut := match action {
		.new_book { 'Ctrl+N' }
		.new_sheet { 'Ctrl+Shift+N' }
		.open { 'Ctrl+O' }
		.save { 'Ctrl+S' }
		.edit { 'F2' }
		.commands { 'Ctrl+/' }
		.paste_values { 'Ctrl+Shift+V' }
		.fill_down { 'Ctrl+D' }
		.fill_right { 'Ctrl+R' }
		.find { 'Ctrl+F' }
		.choose_dropdown { 'Alt+Down' }
		else { '' }
	}
	mut item := menu.menu_item(action.caption(), book_action, shortcut: shortcut)
	item.set_context(view)
	item.data = i64(action)
}

@[heap]
struct CommandList {
mut:
	results []SheetAction
	table &vtk.Ctl
	picked ?SheetAction
}

const searchable_actions = [
	SheetAction.new_book, .new_sheet, .open, .save, .save_as, .import_csv, .export_csv,
	.edit, .copy, .paste, .paste_values, .fill_down, .fill_right, .undo, .redo, .ascending, .descending, .reset,
	.color, .clear_color, .chart, .open_chart, .select_cells, .select_rows, .select_columns, .help, .demo,
	.find, .insert_row, .insert_column, .format_general, .format_currency, .format_percent, .format_date,
	.filter_rows, .clear_filter, .freeze_rows, .unfreeze_rows, .toggle_heading, .save_view, .open_view,
	.add_dropdown, .choose_dropdown, .clear_dropdown, .conditional_format, .clear_conditions, .recover, .remove_recovery,
]

fn command_label(c &vtk.Ctl, row int, _ int) string {
	list := c.context[CommandList]() or { return '' }
	return (list.results[row] or { return '' }).caption()
}

fn command_search(mut c vtk.Ctl, mut _ vtk.App) {
	mut list := c.context[CommandList]() or { return }
	query := c.text().trim_space().to_lower()
	list.results = searchable_actions.filter(it.caption().to_lower().contains(query))
	list.table.row_count = list.results.len
	list.table.top = 0
	list.table.table_refresh()
	if list.results.len > 0 { list.table.table_select(0, 0, 0, 0) }
}

fn command_confirm(mut c vtk.Ctl, mut app vtk.App) {
	mut list := c.context[CommandList]() or { return }
	list.picked = list.results[list.table.get_value()] or { return }
	mut dialog := c.owner_window() or { return }
	app.close(mut dialog)
}

fn command_search_key(mut c vtk.Ctl, e vtk.Event, mut _ vtk.App) bool {
	if e.key !in [int(vtk.Key.up), int(vtk.Key.down)] { return false }
	mut list := c.context[CommandList]() or { return false }
	row := vtk.clamp(list.table.get_value() + if e.key == int(vtk.Key.up) { -1 } else { 1 }, 0, list.results.len - 1)
	if list.results.len > 0 { list.table.table_select(0, row, 0, row) }
	return true
}

fn (mut view BookView) choose_command(mut app vtk.App) {
	mut body := vtk.box(true)
	mut query := vtk.entry('', 0)
	mut table := vtk.table(command_label, 0)
	table.min_w = 32
	table.min_h = 8
	table.table_column('Command', width: 30)
	mut list := &CommandList{table: table}
	query.set_context(list)
	table.set_context(list)
	query.changed, query.submit, query.keyfn = command_search, command_confirm, command_search_key
	table.submit = command_confirm
	body.add(mut query)
	body.add(mut table)
	mut dialog := app.dialog('Find commands', mut body)
	command_search(mut query, mut app)
	app.set_focus(query)
	app.modal_for(mut dialog, view.window)
	app.destroy_ctl(mut dialog)
	if action := list.picked { view.action(action, mut app) }
}

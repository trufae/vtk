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

const searchable_actions = [
	SheetAction.new_book, .new_sheet, .open, .save, .save_as, .import_csv, .export_csv,
	.edit, .copy, .paste, .paste_values, .fill_down, .fill_right, .undo, .redo, .ascending, .descending, .reset,
	.color, .clear_color, .chart, .open_chart, .select_cells, .select_rows, .select_columns, .help, .demo,
	.find, .insert_row, .insert_column, .format_general, .format_currency, .format_percent, .format_date,
	.filter_rows, .clear_filter, .freeze_rows, .unfreeze_rows, .toggle_heading, .save_view, .open_view,
	.add_dropdown, .choose_dropdown, .clear_dropdown, .conditional_format, .clear_conditions, .recover, .remove_recovery,
]

fn (mut view BookView) choose_command(mut app vtk.App) {
	labels := searchable_actions.map(it.caption())
	index := app.list_choice_for(view.window, 'Find commands', labels, 0, focus_filter: true)
	if index < 0 { return }
	if action := searchable_actions[index] { view.action(action, mut app) }
}

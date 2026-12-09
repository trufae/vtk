module spread

import vtk

struct SheetLayout {
mut:
	headers int = 1
	frozen int
	filter_column int
	filter_text string
	sort_column int
	sort_direction vtk.TableSortDirection
	sort_start int
	sort_end int = -1
}

struct NamedSheetLayout {
	name string
	layout SheetLayout
}

fn (layout SheetLayout) move_column_settings(index int, reverse bool) SheetLayout {
	mut changed := layout
	if reverse {
		if layout.filter_column == index { changed.filter_text = '' }
		if layout.sort_column == index { changed.sort_direction = .none }
		if layout.filter_column > index { changed.filter_column-- }
		if layout.sort_column > index { changed.sort_column-- }
	} else {
		if layout.filter_text != '' && layout.filter_column >= index { changed.filter_column++ }
		if layout.sort_direction != .none && layout.sort_column >= index { changed.sort_column++ }
	}
	return changed
}

fn (mut sheet Sheet) shift_column_settings(index int, reverse bool) {
	sheet.data.layout = sheet.data.layout.move_column_settings(index, reverse)
	for i, saved in sheet.data.views {
		sheet.data.views[i] = NamedSheetLayout{...saved, layout: saved.layout.move_column_settings(index, reverse)}
	}
	if index >= sheet.data.widths.len { return }
	if reverse { sheet.data.widths.delete(index) } else {
		sheet.data.widths.insert(index, grid_default_width(index))
	}
}

fn show_sheet_row(c &vtk.Ctl, row int) bool {
	mut current := c.context[SheetView]() or { return true }
	layout := current.sheet.data.layout
	return row < layout.headers || layout.filter_column >= current.sheet.columns()
		|| current.sheet.display(row, layout.filter_column).to_lower().contains(layout.filter_text.to_lower())
}

fn (mut current SheetView) apply_layout() {
	mut grid := current.grid
	layout := current.sheet.data.layout
	grid.table.sort_header_rows = layout.headers
	grid.table.frozen_rows = layout.frozen
	grid.table.row_filter = none
	notify := grid.table.sorted
	grid.table.sorted = none
	grid.table_sort(0, .none)
	if layout.sort_column >= 0 && layout.sort_column < current.sheet.columns() {
		if layout.sort_end > layout.sort_start {
			grid.table_sort_range(layout.sort_column, layout.sort_direction, layout.sort_start, layout.sort_end - 1)
		} else {
			grid.table_sort(layout.sort_column, layout.sort_direction)
		}
	}
	current.update_filter()
	grid.table.sorted = notify
}

fn (mut current SheetView) update_filter() {
	mut grid := current.grid
	if current.sheet.data.layout.filter_text == '' {
		grid.table.row_filter = none
	} else {
		grid.table.row_filter = show_sheet_row
	}
	grid.table_data_changed()
}

fn sheet_sort_changed(mut c vtk.Ctl, mut _ vtk.App) {
	mut current := c.context[SheetView]() or { return }
	column, direction := c.table_sort_state()
	start, end := c.table_sort_bounds()
	current.sheet.data.layout.sort_column, current.sheet.data.layout.sort_direction = column, direction
	current.sheet.data.layout.sort_start, current.sheet.data.layout.sort_end = start, end
	current.view.workbook_changed()
}

fn sheet_width_changed(mut c vtk.Ctl, mut _ vtk.App) {
	mut current := c.context[SheetView]() or { return }
	current.sheet.data.widths = []int{len: current.sheet.columns(), init: c.table_column_width(index)}
	current.view.workbook_changed()
}

fn (mut current SheetView) layout_action(action SheetAction, mut app vtk.App) {
	mut grid := current.grid
	mut layout := current.sheet.data.layout
	match action {
		.filter_rows {
			column := grid.table_selected_column()
			if column < 0 { return }
			value := app.prompt_for(current.view.window, 'Filter column ${column_name(column)}', 'Show cells containing (blank clears)', layout.filter_text) or { return }
			layout.filter_column = column
			layout.filter_text = value
		}
		.clear_filter { layout.filter_text = '' }
		.freeze_rows {
			count := grid.table_view_row(grid.get_value()) + 1
			if count < 1 { return }
			layout.frozen = count
		}
		.unfreeze_rows { layout.frozen = 0 }
		.toggle_heading { layout.headers = 1 - layout.headers }
		.save_view {
			name := (app.prompt_for(current.view.window, 'Save sheet view', 'Name', '') or { return }).trim_space()
			if name == '' { return }
			view := NamedSheetLayout{name: name, layout: layout}
			at := current.sheet.data.views.map(it.name).index(name)
			if at >= 0 { current.sheet.data.views[at] = view } else { current.sheet.data.views << view }
		}
		.open_view {
			names := current.sheet.data.views.map(it.name)
			if names.len == 0 { app.notify('No saved views on this sheet', 2500); return }
			at := app.list_choice_for(current.view.window, 'Open sheet view', names, 0)
			if at < 0 || at >= names.len { return }
			layout = current.sheet.data.views[at].layout
		}
		else { return }
	}
	current.sheet.data.layout = layout
	if action in [.toggle_heading, .open_view] { current.apply_layout() } else {
		grid.table.frozen_rows = layout.frozen
		current.update_filter()
	}
	current.view.workbook_changed()
}

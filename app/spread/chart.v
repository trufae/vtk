module spread

import math
import strconv
import vtk

struct SavedChart {
mut:
	rows []int
	columns []int
	kind vtk.ChartKind
	title string
	x_axis vtk.ChartAxis = vtk.ChartAxis{title: 'Category'}
	y_axis vtk.ChartAxis = vtk.ChartAxis{title: 'Value'}
	colors []int
}

fn (current &SheetView) selected_chart_source() !SavedChart {
	grid := current.grid
	range := grid.table_selection()
	if range.x < 0 { return error('Select cells to chart first') }
	return SavedChart{
		title: current.sheet.data.name
		rows: []int{len: range.y2 - range.y + 1, init: grid.table_row_at(range.y + index)}
		columns: []int{len: range.x2 - range.x + 1, init: grid.table_column_at(range.x + index)}
	}
}

fn (mut current SheetView) selection_chart() !vtk.Chart {
	source := current.selected_chart_source()!
	return current.sheet.chart_options(source, true)!
}

fn (mut sheet Sheet) chart_options(source SavedChart, require_data bool) !vtk.Chart {
	if source.rows.len == 0 || source.columns.len == 0 { return error('Select cells to chart first') }
	if source.rows.any(it < 0 || it >= sheet.data.cells.len) || source.columns.any(it < 0 || it >= sheet.columns()) {
		return error('Chart range is outside the sheet')
	}
	first_value := int(source.columns.len > 1)
	first_row := source.rows[0]
	mut heading := false
	mut visiting := map[string]bool{}
	for column in source.columns[first_value..] {
		raw := sheet.raw(first_row, column).trim_space()
		if raw == '' { continue }
		value := sheet.number(first_row, column, mut visiting) or {
			if !raw.starts_with('=') { heading = true }
			continue
		}
		if !math.is_nan(value) && !math.is_inf(value, 0) {
			heading = false
			break
		}
	}
	mut result := vtk.Chart{
		title: source.title
		kind: source.kind
		x_axis: source.x_axis
		y_axis: source.y_axis
	}
	rows := source.rows[int(heading)..]
	for row in rows {
		result.labels << if first_value > 0 { sheet.formatted(row, source.columns[0]) } else { address(row, source.columns[0]) }
	}
	mut numeric := false
	for i, column in source.columns[first_value..] {
		name := if heading { sheet.display(first_row, column) } else { column_name(column) }
		mut series := vtk.ChartSeries{name: name, color: source.colors[i] or { -1 }}
		for row in rows {
			if sheet.raw(row, column).trim_space() == '' { series.values << math.nan(); continue }
			value := sheet.number(row, column, mut visiting) or { series.values << math.nan(); continue }
			series.values << value
			if !math.is_nan(value) && !math.is_inf(value, 0) { numeric = true }
		}
		result.series << series
	}
	if require_data && !numeric { return error('The selected cells contain no numeric values to chart') }
	return result
}

fn (source &SavedChart) range_label() string {
	if source.rows.len == 0 || source.columns.len == 0 { return '' }
	for i, row in source.rows { if row != source.rows[0] + i { return '' } }
	for i, column in source.columns { if column != source.columns[0] + i { return '' } }
	return '${address(source.rows[0], source.columns[0])}:${address(source.rows.last(), source.columns.last())}'
}

fn (current &SheetView) source_with_range(source SavedChart, range string) !SavedChart {
	parts := range.split(':')
	if parts.len < 1 || parts.len > 2 { return error('Enter a range like A1:D4') }
	first_row, first_column := cell_address(parts[0]) or { return error('Invalid chart range') }
	last_row, last_column := cell_address(parts.last()) or { return error('Invalid chart range') }
	if first_row > last_row || first_column > last_column || last_row >= current.sheet.data.cells.len
		|| last_column >= current.sheet.columns() { return error('Chart range is outside the sheet') }
	return SavedChart{
		...source
		rows: []int{len: last_row - first_row + 1, init: first_row + index}
		columns: []int{len: last_column - first_column + 1, init: first_column + index}
	}
}

@[heap]
struct ChartView {
mut:
	current &SheetView
	index int
	body &vtk.Ctl
	plot &vtk.Ctl
	kind &vtk.Ctl
	source &vtk.Ctl
	title &vtk.Ctl
	x_title &vtk.Ctl
	y_title &vtk.Ctl
	minimum &vtk.Ctl
	maximum &vtk.Ctl
	series &vtk.Ctl
	message &vtk.Ctl
	horizontal_values bool
	source_label string
}

fn chart_bound(text string) !f64 {
	value := strconv.atof64(text.trim_space()) or { return error('Axis bounds must be numbers, or blank for automatic') }
	if math.is_nan(value) || math.is_inf(value, 0) { return error('Axis bounds must be finite') }
	return value
}

fn (mut view ChartView) apply() ! {
	mut minimum, mut maximum := ?f64(none), ?f64(none)
	if view.minimum.text().trim_space() != '' { minimum = chart_bound(view.minimum.text())! }
	if view.maximum.text().trim_space() != '' { maximum = chart_bound(view.maximum.text())! }
	if low := minimum {
		if high := maximum { if low >= high { return error('Minimum must be less than maximum') } }
	}
	mut source := view.current.sheet.data.charts[view.index] or { return error('Chart is unavailable') }
	range := view.source.text().trim_space()
	if range != '' && range != view.source_label {
		source = view.current.source_with_range(source, range)!
	}
	kind := match view.kind.get_value() { 1 { vtk.ChartKind.bars } 2 { vtk.ChartKind.lines } else { vtk.ChartKind.columns } }
	if (source.kind == .bars) != (kind == .bars) { source.x_axis, source.y_axis = source.y_axis, source.x_axis }
	source.kind = kind
	source.title = view.title.text()
	source.x_axis.title, source.y_axis.title = view.x_title.text(), view.y_title.text()
	if kind == .bars {
		source.x_axis.minimum, source.x_axis.maximum = minimum, maximum
	} else {
		source.y_axis.minimum, source.y_axis.maximum = minimum, maximum
	}
	mut charts := view.current.sheet.data.charts.clone()
	charts[view.index] = source
	view.current.sheet.record_charts(charts)
	view.current.view.workbook_changed()
}

fn (mut view ChartView) refresh() {
	source := view.current.sheet.data.charts[view.index] or { return }
	options := view.current.sheet.chart_options(source, false) or { view.message.set_text(err.msg()); return }
	range_label := source.range_label()
	if view.source.text() == view.source_label { view.source.set_text(range_label) }
	view.source_label = range_label
	view.plot.set_chart(options)
	if view.series.children().map(it.text()) != options.series.map(it.name) {
		selected := view.series.get_value()
		view.series.clear()
		for item in options.series { view.series.add_item(item.name) }
		view.series.set_value(vtk.clamp(selected, 0, options.series.len - 1), notify: false)
	}
}

fn chart_apply(mut c vtk.Ctl, mut _ vtk.App) {
	mut view := c.context[ChartView]() or { return }
	view.apply() or { view.message.set_text(err.msg()); return }
	view.message.set_text('Blank bounds use automatic scaling')
}

fn chart_kind_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[ChartView]() or { return }
	if view.horizontal_values != (view.kind.get_value() == 1) {
		text := view.x_title.text()
		view.x_title.set_text(view.y_title.text())
		view.y_title.set_text(text)
	}
	view.horizontal_values = view.kind.get_value() == 1
	chart_apply(mut c, mut app)
}

fn chart_pick_color(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[ChartView]() or { return }
	index := view.series.get_value()
	if index < 0 || index >= view.plot.chart.series.len { return }
	color := view.plot.chart.series[index].color
	rgb := app.color_pick(c.owner_window(), 'Series color', if color >= 0 && color & 0x1000000 != 0 { color & 0xffffff } else { 0x28a0d0 }) or { return }
	mut charts := view.current.sheet.data.charts.clone()
	mut saved := charts[view.index]
	saved.colors = saved.colors.clone()
	for saved.colors.len <= index { saved.colors << -1 }
	saved.colors[index] = 0x1000000 | rgb
	charts[view.index] = saved
	view.current.sheet.record_charts(charts)
	view.current.view.workbook_changed()
}

fn chart_field(mut row vtk.Ctl, title string, text string, width int) &vtk.Ctl {
	mut caption := vtk.label(title)
	mut field := vtk.entry(text, 0)
	field.min_w = width
	row.add(mut caption)
	row.add(mut field)
	return field
}

fn (mut current SheetView) show_chart(mut app vtk.App) {
	source := current.selected_chart_source() or { app.notify(err.msg(), 3000); return }
	current.sheet.chart_options(source, true) or { app.notify(err.msg(), 3000); return }
	mut charts := current.sheet.data.charts.clone()
	charts << source
	current.sheet.record_charts(charts)
	current.view.workbook_changed()
	current.display_chart(current.sheet.data.charts.len - 1, mut app)
}

fn (mut sheet Sheet) record_charts(charts []SavedChart) {
	sheet.record_batch(EditBatch{sheet: &sheet, charts: ChartHistory{before: sheet.data.charts.clone(), after: charts}})
}

fn (mut current SheetView) open_chart(mut app vtk.App) {
	choices := current.sheet.data.charts.map(if it.title == '' { 'Untitled chart' } else { it.title })
	if choices.len == 0 { app.notify('Create a chart from a selected range first', 3000); return }
	index := if choices.len == 1 { 0 } else { app.list_choice_for(current.view.window, 'Open chart', choices, 0) }
	if index >= 0 { current.display_chart(index, mut app) }
}

fn close_chart(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[ChartView]() or { return }
	if view.current.chart_pane.hidden {
		mut dialog := c.owner_window() or { return }
		app.close(mut dialog)
		return
	}
	view.current.hide_chart(mut app)
	app.set_focus(view.current.grid)
}

fn (mut current SheetView) hide_chart(mut app vtk.App) {
	current.chart_view = none
	current.chart_pane.hidden = true
	for mut child in current.chart_pane.children() { app.destroy_ctl(mut child) }
	current.grid.invalidate()
}

fn (mut current SheetView) display_chart(index int, mut app vtk.App) {
	source := current.sheet.data.charts[index] or { return }
	options := current.sheet.chart_options(source, false) or { app.notify(err.msg(), 3000); return }
	current.hide_chart(mut app)
	mut view := current.make_chart_view(index, source, options)
	width, _ := app.size()
	current.chart_view = view
	if width >= 112 {
		current.chart_pane.hidden = false
		current.chart_pane.add(mut view.body)
		current.grid.invalidate()
		return
	}
	mut window := app.dialog('Chart', mut view.body)
	app.maximize(mut window)
	app.set_focus(view.kind)
	app.modal_for(mut window, current.view.window)
	current.chart_view = none
	app.destroy_ctl(mut window)
}

fn (mut current SheetView) make_chart_view(index int, spec SavedChart, options vtk.Chart) &ChartView {
	mut body := vtk.box(true)
	mut heading := vtk.flow()
	mut kind := vtk.combo()
	for name in ['Columns', 'Bars', 'Lines'] { kind.add_item(name) }
	kind.set_value(int(options.kind))
	heading.add(mut kind)
	title := chart_field(mut heading, 'Title:', options.title, 24)
	mut source := vtk.flow()
	mut range := chart_field(mut source, 'Range:', spec.range_label(), 14)
	range.set_tooltip('Enter a range such as A1:D4. Blank keeps the selected cells.')
	mut axes := vtk.flow()
	x_title := chart_field(mut axes, 'X axis:', options.x_axis.title, 16)
	y_title := chart_field(mut axes, 'Y axis:', options.y_axis.title, 16)
	mut scale := vtk.flow()
	axis := if options.kind == .bars { options.x_axis } else { options.y_axis }
	minimum := chart_field(mut scale, 'Value min:', if low := axis.minimum { low.str() } else { '' }, 10)
	maximum := chart_field(mut scale, 'max:', if high := axis.maximum { high.str() } else { '' }, 10)
	mut apply := vtk.button('Apply')
	scale.add(mut apply)
	mut colors := vtk.flow()
	mut series := vtk.combo()
	for item in options.series { series.add_item(item.name) }
	series.set_value(0)
	mut color := vtk.button('Series color...')
	colors.add(mut series)
	colors.add(mut color)
	mut done := vtk.toolbutton('Close chart')
	colors.add(mut done)
	mut plot := vtk.chart(options)
	mut message := vtk.label('Blank bounds use automatic scaling')
	mut view := &ChartView{current: &current, index: index, body: body, plot: plot, kind: kind,
		source: range, title: title, x_title: x_title, y_title: y_title, minimum: minimum, maximum: maximum,
		series: series, message: message, horizontal_values: options.kind == .bars, source_label: spec.range_label()}
	mut fields := [title, range, x_title, y_title, minimum, maximum]
	for mut field in fields {
		field.set_context(view)
		field.submit = chart_apply
	}
	kind.set_context(view)
	kind.changed = chart_kind_changed
	apply.set_context(view)
	apply.changed = chart_apply
	color.set_context(view)
	color.changed = chart_pick_color
	done.set_context(view)
	done.changed = close_chart
	body.add(mut heading); body.add(mut source); body.add(mut axes); body.add(mut scale); body.add(mut colors)
	body.add(mut plot); body.add(mut message)
	return view
}

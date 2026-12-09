module slides

import math
import strconv
import vtk

struct ChartBlock {
	first int
	last  int
	data  ChartData
}

fn slide_charts(body string) []ChartBlock {
	lines := body.split('\n')
	mut charts := []ChartBlock{}
	mut marker := ''
	mut first := -1
	for i, line in lines {
		trimmed := line.trim_space()
		if marker != '' {
			if trimmed.starts_with(marker) {
				if first >= 0 {
					header := lines[first].trim_space()[3..].trim_space()
					content := header[5..].trim_space() + '\n' + lines[first + 1..i].join('\n')
					charts << ChartBlock{ first: first, last: i, data: parse_chart(content) }
				}
				marker = ''
				first = -1
			}
			continue
		}
		if trimmed.starts_with('```') || trimmed.starts_with('~~~') {
			marker = trimmed[..3]
			lang := trimmed[3..].trim_space()
			if lang == 'chart' || lang.starts_with('chart ') { first = i }
		}
	}
	return charts
}

@[heap]
struct ChartEditor {
	title &vtk.Ctl
	style &vtk.Ctl
mut:
	window &vtk.Ctl @[required]
	table  &vtk.Ctl @[required]
	cells  [][]string
	result string
}

fn chart_cells(data ChartData) [][]string {
	mut width := data.labels.len
	for row in data.series { width = math.max(width, row.len) }
	width = math.max(1, width)
	mut cells := [][]string{cap: data.series.len + 1}
	mut header := []string{len: width + 1}
	header[0] = 'Category'
	for i in 0 .. width { header[i + 1] = data.labels[i] or { '${i + 1}' } }
	cells << header
	for i, series in data.series {
		mut row := []string{len: width + 1}
		row[0] = data.names[i] or { 'Series ${i + 1}' }
		for j, value in series { row[j + 1] = value.str() }
		cells << row
	}
	if cells.len == 1 { cells << []string{len: width + 1} }
	return cells
}

fn chart_cell(c &vtk.Ctl, row int, column int) string {
	editor := c.context[ChartEditor]() or { return '' }
	values := editor.cells[row] or { return '' }
	return values[column] or { '' }
}

fn chart_table_edit(mut c vtk.Ctl, edits []vtk.TableCellEdit) ! {
	mut editor := c.context[ChartEditor]() or { return error('Chart editor is closed') }
	for edit in edits {
		if edit.row < 0 || edit.row >= editor.cells.len || edit.column < 0 || edit.column >= editor.cells[edit.row].len {
			return error('The data exceeds this grid. Add categories or series first.')
		}
		if edit.row == 0 && edit.column == 0 {
			return error('Edit a category label or series cell')
		}
		value := edit.value.trim_space()
		if value.contains_any('|\n\r') {
			return error('Chart cells must fit on one line and cannot contain |')
		}
		if edit.row > 0 && edit.column > 0 && value != '' {
			number := strconv.atof64(value) or { return error('Enter a number in each value cell') }
			if math.is_nan(number) || math.is_inf(number, 0) {
				return error('Enter a finite number')
			}
		}
	}
	for edit in edits { editor.cells[edit.row][edit.column] = edit.value.trim_space() }
}

fn chart_data_text(kind string, title string, cells [][]string) !string {
	if title.contains_any('|\n\r') {
		return error('The chart title cannot contain | or a line break')
	}
	mut columns := []int{}
	mut labels := []string{}
	for col in 1 .. cells[0].len {
		if cells[0][col] == '' {
			if cells[1..].any(it[col] != '') { return error('Name each category with data') }
			continue
		}
		columns << col
		labels << cells[0][col]
	}
	if columns.len == 0 { return error('Enter at least one category') }
	mut lines := ['```chart ${kind}|${title}', '|' + labels.join('|')]
	for row in cells[1..] {
		if columns.all(row[it] == '') { continue }
		mut values := [if row[0] == '' { 'Series ${lines.len - 1}' } else { row[0] }]
		for col in columns { values << if row[col] == '' { '0' } else { row[col] } }
		lines << values.join('|')
	}
	if lines.len == 2 { return error('Enter at least one series of values') }
	lines << '```'
	return lines.join('\n')
}

fn chart_add_category(mut c vtk.Ctl, mut app vtk.App) {
	mut editor := c.context[ChartEditor]() or { return }
	width := editor.cells[0].len
	for mut row in editor.cells { row << '' }
	editor.table.table_column('${width}', width: 9)
	editor.table.table_data_changed()
	app.invalidate()
}

fn chart_add_series(mut c vtk.Ctl, mut app vtk.App) {
	mut editor := c.context[ChartEditor]() or { return }
	if editor.cells.len > chart_max_series {
		app.notify('This chart can show ${chart_max_series} series', 1800)
		return
	}
	editor.cells << []string{len: editor.cells[0].len}
	editor.table.row_count = editor.cells.len
	editor.table.table_data_changed()
	app.invalidate()
}

fn chart_accept(mut c vtk.Ctl, mut app vtk.App) {
	mut editor := c.context[ChartEditor]() or { return }
	kind := ['columns', 'bars', 'lines'][editor.style.get_value()] or { 'columns' }
	editor.result = chart_data_text(kind, editor.title.text(), editor.cells) or {
		app.notify(err.msg(), 2400)
		return
	}
	editor.window.dialog_result = 1
	app.close(mut editor.window)
}

fn chart_editor(owner &vtk.Ctl, data ChartData, mut app vtk.App) ?string {
	cells := chart_cells(data)
	mut body := vtk.box(true)
	mut header := vtk.box(false)
	mut name := vtk.label('Title')
	mut title := vtk.entry(data.title, 120)
	mut style := vtk.combo()
	for label in ['Columns', 'Bars', 'Lines'] { style.add_item(label) }
	style.set_value(['columns', 'bars', 'lines'].index(data.kind))
	header.add(mut name)
	header.add(mut title)
	header.add(mut style)
	body.add(mut header)
	mut table := vtk.table(chart_cell, cells.len)
	table.min_w = 48
	table.table.selection = .cells
	table.table.editable = true
	table.table.inline_edit = true
	table.table.pasteable = true
	table.table.tab_navigation = true
	table.table.grid_lines = true
	table.table.edit = chart_table_edit
	table.table_column('Series', width: 14)
	for i in 1 .. cells[0].len { table.table_column('${i}', width: 9) }
	body.add(mut table)
	mut buttons := vtk.button_bar()
	mut add_category := vtk.button('+ Category')
	mut add_series := vtk.button('+ Series')
	mut apply := vtk.button('Apply')
	mut cancel := vtk.button('Cancel')
	add_category.changed = chart_add_category
	add_series.changed = chart_add_series
	apply.changed = chart_accept
	cancel.changed = gallery_cancel
	buttons.add(mut add_category)
	buttons.add(mut add_series)
	buttons.add(mut apply)
	buttons.add(mut cancel)
	body.add(mut buttons)
	mut window := app.dialog('Chart data', mut body)
	editor := &ChartEditor{ window: window, table: table, title: title, style: style, cells: cells }
	table.set_context(editor)
	add_category.set_context(editor)
	add_series.set_context(editor)
	apply.set_context(editor)
	app.set_focus(table)
	table.table_select(1, 0, 1, 0)
	result := app.modal_for(mut window, owner)
	app.destroy_ctl(mut window)
	if result != 1 { return none }
	return editor.result
}

fn (mut deck Deck) insert_chart(kind string, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	data := ChartData{ kind: kind, labels: ['A', 'B', 'C'], names: ['Series 1'], series: [[
		10.0,
		20.0,
		15.0,
	]] }
	block := chart_editor(deck.window, data, mut app) or { return }
	body := slide.body.trim_right('\n')
	deck.replace_slide_body(if body == '' { block } else { body + '\n\n' + block }, mut app)
	deck.set_slide_view(none, mut app)
}

fn (mut deck Deck) edit_chart(mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	charts := slide_charts(slide.body)
	if charts.len == 0 {
		app.notify('Insert a chart on this slide first', 1700)
		return
	}
	index := if charts.len == 1 {
		0
	} else {
		app.list_choice_for(deck.window, 'Edit chart', charts.map(if it.data.title == '' {
			'Chart on line ${it.first + 1}'
		} else {
			it.data.title
		}), 0)
	}
	if index < 0 { return }
	chart := charts[index]
	block := chart_editor(deck.window, chart.data, mut app) or { return }
	lines := slide.body.split('\n')
	deck.replace_slide_body([lines[..chart.first].join('\n'), block,
		lines[chart.last + 1..].join('\n')].join('\n').trim('\n'), mut app)
	deck.set_slide_view(none, mut app)
}

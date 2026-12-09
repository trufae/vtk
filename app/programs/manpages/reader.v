module manpages

import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name: 'Manpages'
	description: 'Browse and search installed manual pages'
	category: 'utilities'
}

@[heap]
struct Reader {
	pages []Page
mut:
	window  &vtk.Ctl @[required]
	search  &vtk.Ctl @[required]
	results &vtk.Ctl @[required]
	outline &vtk.Ctl @[required]
	view    &vtk.Ctl @[required]
	status  &vtk.Ctl @[required]
	matches []int
	section string
	current int = -1
}

pub fn run_args(args []string) {
	if common.forward_launch('manpages', args) { return }
	mut app := vtk.new_app()
	defer { app.fini() }
	common.run(mut app, fn [args] (mut app vtk.App) { launch(mut app, args) })
}

pub fn launch(mut app vtk.App, args []string) {
	open_reader(mut app, read_catalog(manual_paths()), args.join(' '))
}

fn open_reader(mut app vtk.App, pages []Page, query string) &Reader {
	mut reader := &Reader{
		pages: pages
		window: app.window('Manpages', 104, 32, application_id: 'vtk.manpages')
		search: vtk.entry(query, 512)
		results: vtk.table(result_cell, 0)
		outline: vtk.tree()
		view: vtk.markdown('')
		status: vtk.statusbar('')
	}
	reader.results.set_context(reader)
	reader.results.table_column('Name', width: 17)
	reader.results.table_column('Section', width: 8)
	reader.results.table.resizable_columns = true
	reader.results.table.accent_headers = true
	reader.results.changed = fn (mut ctl vtk.Ctl, mut _ vtk.App) {
		mut reader := ctl.context[Reader]() or { return }
		reader.open_result(ctl.get_value())
	}
	reader.outline.changed = fn [mut reader] (mut ctl vtk.Ctl, mut _ vtk.App) {
		if node := ctl.tree_selection() { reader.view.scroll_to_offset(int(node.data)) }
	}
	reader.search.changed = fn [mut reader] (mut _ vtk.Ctl, mut _ vtk.App) {
		reader.filter()
	}
	reader.search.submit = fn [mut reader] (mut _ vtk.Ctl, mut app vtk.App) {
		if reader.matches.len == 0 { return }
		reader.select_first()
		app.set_focus(reader.view)
	}
	reader.search.keyfn = fn [mut reader] (mut _ vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
		if event.key != int(vtk.Key.down) || event.ctrl || event.alt || event.shift || reader.matches.len == 0 { return false }
		reader.select_first()
		app.set_focus(reader.results)
		return true
	}
	reader.results.keyfn = fn [mut reader] (mut _ vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
		if event.key != int(vtk.Key.enter) || reader.matches.len == 0 { return false }
		if reader.results.get_value() < 0 { reader.select_first() }
		app.set_focus(reader.view)
		return true
	}
	reader.window.keyfn = fn [mut reader] (mut _ vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
		if !event.ctrl || event.alt || event.shift || event.key != `f` { return false }
		app.set_focus(reader.search)
		reader.search.anchor = 0
		reader.search.cursor = reader.search.text().len
		return true
	}
	reader.view.set_markdown_mode(.read)
	reader.view.set_wrap_mode(.word)
	reader.view.set_padding(vtk.Insets{left: 1})
	reader.view.md.hide_status = true
	reader.view.md.task_interactive = false
	reader.view.md.scrollbar_gap = 1
	reader.view.scrollbar = true

	mut sidebar := vtk.box(true)
	mut search := vtk.box(false)
	search.add(mut vtk.label('Search'))
	search.add(mut reader.search)
	sidebar.add(mut search)
	mut section_filter := vtk.combo()
	section_filter.expand = true
	section_filter.add_item('All manual sections')
	mut labels := map[string]bool{}
	for page in pages { labels[page.section] = true }
	mut sections := labels.keys()
	sections.sort()
	for section in sections { section_filter.add_item('Section ${section}') }
	section_filter.set_value(0, notify: false)
	section_filter.changed = fn [mut reader, sections] (mut ctl vtk.Ctl, mut _ vtk.App) {
		index := ctl.get_value()
		reader.section = if index > 0 { sections[index - 1] } else { '' }
		reader.filter()
	}
	sidebar.add(mut section_filter)
	mut lists := vtk.split(true, 560)
	lists.add(mut reader.results)
	mut outline_pane := vtk.box(true)
	outline_pane.add(mut vtk.label('On this page'))
	outline_pane.add(mut reader.outline)
	lists.add(mut outline_pane)
	sidebar.add(mut lists)
	mut panes := vtk.split(false, 350)
	panes.add(mut sidebar)
	panes.add(mut reader.view)
	mut body := vtk.box(true)
	body.add(mut panes)
	body.add(mut reader.status)
	reader.window.add(mut body)

	reader.filter()
	if query != '' && reader.matches.len > 0 { reader.select_first() }
	app.set_focus(reader.search)
	return reader
}

fn result_cell(ctl &vtk.Ctl, row int, column int) string {
	reader := ctl.context[Reader]() or { return '' }
	index := reader.matches[row] or { return '' }
	page := reader.pages[index]
	return if column == 0 { page.name } else { page.section }
}

fn (mut reader Reader) filter() {
	reader.matches = search_pages(reader.pages, reader.search.text(), reader.section)
	reader.results.set_value(-1, notify: false)
	reader.results.row_count = reader.matches.len
	reader.results.table_refresh()
	reader.results.scroll_rows(-reader.results.top, reader.matches.len, reader.results.rect().h - 1)
	reader.update_status()
	if reader.current < 0 {
		reader.view.set_text(match true {
			reader.pages.len == 0 { '## No manual pages found\n\nCheck your MANPATH or install a set of manual pages.' }
			reader.matches.len == 0 { '## No matching manual pages' }
			else { 'Select a manual page from the results.' }
		})
	}
}

fn (mut reader Reader) update_status() {
	opened := if reader.current < 0 { '' } else { '  |  ' + reader.pages[reader.current].title() }
	reader.status.set_text('${reader.matches.len} of ${reader.pages.len} manual pages' + opened)
}

fn (mut reader Reader) select_first() {
	reader.results.set_value(0, notify: false)
	reader.open_result(0)
}

fn (mut reader Reader) open_result(row int) {
	index := reader.matches[row] or { return }
	if reader.current == index { return }
	page := reader.pages[index]
	reader.current = index
	reader.window.set_text('${page.title()} - Manpages')
	reader.outline.clear()
	markdown := if source := page.source() {
		man_to_markdown(source, page.name)
	} else {
		'Could not open this manual page.\n\n' + roff_text(err.msg(), true)
	}
	reader.view.set_text(if markdown == '' { 'This manual page has no readable text.' } else { markdown })
	reader.view.scroll_to_offset(0)
	mut section := ?&vtk.Ctl(none)
	for heading in vtk.markdown_headings(markdown) {
		parent := if heading.level == 3 { section } else { none }
		mut node := reader.outline.tree_add(parent, heading.text) or { continue }
		node.data = heading.offset
		if heading.level == 2 { section = node }
	}
	reader.outline.tree_select(none)
	reader.update_status()
}

module manpages

import os
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Manpages'
	description: 'Browse and search installed manual pages'
	category:    'utilities'
}

@[heap]
struct Reader {
mut:
	window         &vtk.Ctl @[required]
	search         &vtk.Ctl @[required]
	section_filter &vtk.Ctl @[required]
	results        &vtk.Ctl @[required]
	outline        &vtk.Ctl @[required]
	view           &vtk.Ctl @[required]
	status         &vtk.Ctl @[required]
	pages          []Page
	sections       []string
	matches        []int
	section        string
	opened         ?Page
	catalog_hook   int
}

pub fn run_args(args []string) {
	if common.forward_launch('manpages', args) { return }
	mut app := vtk.new_app()
	defer { app.fini() }
	common.run(mut app, fn [args] (mut app vtk.App) { launch(mut app, args) })
}

pub fn launch(mut app vtk.App, args []string) {
	ready := chan []Page{cap: 1}
	open_reader(mut app, ready, args.join(' '))
	spawn load_catalog(ready)
}

fn load_catalog(ready chan []Page) {
	ready <- read_catalog(manual_paths())
}

fn open_reader(mut app vtk.App, ready chan []Page, query string) &Reader {
	mut reader := &Reader{
		window:         app.window('Manpages', 104, 32, application_id: 'vtk.manpages')
		search:         vtk.entry(query, 512)
		section_filter: vtk.combo()
		results:        vtk.table(result_cell, 0)
		outline:        vtk.tree()
		view:           vtk.markdown('')
		status:         vtk.statusbar('')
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
		if !event.ctrl || event.alt || event.shift { return false }
		match event.key {
			`o` { reader.choose_file(mut app) }
			`f` { reader.focus_search(mut app) }
			else { return false }
		}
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
	reader.section_filter.add_item('All manual sections')
	reader.section_filter.set_value(0, notify: false)
	reader.section_filter.changed = fn [mut reader] (mut ctl vtk.Ctl, mut _ vtk.App) {
		reader.section = reader.sections[ctl.get_value() - 1] or { '' }
		reader.filter()
	}
	sidebar.add(mut reader.section_filter)
	mut lists := vtk.split(true, 560)
	lists.resizable = true
	reader.results.min_h = 2
	lists.add(mut reader.results)
	mut outline_pane := vtk.box(true)
	// Keep the heading label and the tree's six-row viewport visible when dragging.
	outline_pane.min_h = 7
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

	mut file := reader.window.add_menu('File')
	file.menu_item('Open...', fn [mut reader] (mut _ vtk.Ctl, mut app vtk.App) {
		reader.choose_file(mut app)
	}, shortcut: 'Ctrl-O')
	file.menu_item('Search', fn [mut reader] (mut _ vtk.Ctl, mut app vtk.App) {
		reader.focus_search(mut app)
	}, shortcut: 'Ctrl-F')
	mut help := reader.window.add_menu('Help')
	help.menu_item('About', fn [reader] (mut _ vtk.Ctl, mut app vtk.App) {
		app.about_app_for(reader.window, app_info)
	})

	reader.catalog_hook = app.every(25, fn [mut reader, ready, query] (mut app vtk.App) {
		select {
			pages := <-ready {
				app.cancel_hook(reader.catalog_hook)
				reader.catalog_hook = 0
				reader.set_catalog(pages)
				if query != '' && reader.search.text() == query && reader.opened == none {
					reader.select_first()
				}
			}
			else {}
		}
	})
	hook := reader.catalog_hook
	reader.window.on_closed = fn [hook] (mut _ vtk.Ctl, mut app vtk.App) {
		app.cancel_hook(hook)
	}
	reader.view.set_text('Indexing installed manual pages…')
	reader.update_status()
	app.set_focus(reader.search)
	return reader
}

fn (mut reader Reader) set_catalog(pages []Page) {
	reader.pages = pages
	mut sections := map[string]bool{}
	for page in pages { sections[page.section] = true }
	reader.sections = sections.keys()
	reader.sections.sort()
	for section in reader.sections { reader.section_filter.add_item('Section ${section}') }
	reader.filter()
}

fn (mut reader Reader) focus_search(mut app vtk.App) {
	app.set_focus(reader.search)
	reader.search.anchor = 0
	reader.search.cursor = reader.search.text().len
}

fn (mut reader Reader) choose_file(mut app vtk.App) {
	directory := if page := reader.opened { os.dir(page.path) } else { '.' }
	path := app.file_pick_for(reader.window, directory) or { return }
	if reader.window.is_closed() { return }
	reader.results.set_value(-1, notify: false)
	reader.open_page(page_from_path(path))
	app.set_focus(reader.view)
}

fn result_cell(ctl &vtk.Ctl, row int, column int) string {
	reader := ctl.context[Reader]() or { return '' }
	index := reader.matches[row] or { return '' }
	page := reader.pages[index]
	return if column == 0 { page.name } else { page.section }
}

fn (mut reader Reader) filter() {
	if reader.catalog_hook != 0 { return }
	reader.matches = search_pages(reader.pages, reader.search.text(), reader.section)
	reader.results.set_value(-1, notify: false)
	reader.results.row_count = reader.matches.len
	reader.results.table_refresh()
	reader.results.scroll_rows(-reader.results.top, reader.matches.len, reader.results.rect().h - 1)
	reader.update_status()
	if reader.opened == none {
		reader.view.set_text(match true {
			reader.pages.len == 0 { '## No manual pages found\n\nCheck your MANPATH or install a set of manual pages.' }
			reader.matches.len == 0 { '## No matching manual pages' }
			else { 'Select a manual page from the results.' }
		})
	}
}

fn (mut reader Reader) update_status() {
	count := if reader.catalog_hook != 0 {
		'Indexing manual pages…'
	} else {
		'${reader.matches.len} of ${reader.pages.len} manual pages'
	}
	opened := if page := reader.opened { '  |  ' + page.title() } else { '' }
	reader.status.set_text(count + opened)
}

fn (mut reader Reader) select_first() {
	if reader.matches.len == 0 { return }
	reader.results.set_value(0, notify: false)
	reader.open_result(0)
}

fn (mut reader Reader) open_result(row int) {
	index := reader.matches[row] or { return }
	page := reader.pages[index]
	if opened := reader.opened {
		if opened.path == page.path { return }
	}
	reader.open_page(page)
}

fn (mut reader Reader) open_page(page Page) {
	reader.opened = page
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

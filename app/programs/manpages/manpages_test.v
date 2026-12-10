module manpages

import compress.gzip
import io.util
import os
import time
import vtk

fn test_mdoc_to_markdown_keeps_sections_and_option_arguments() {
	source := '.Dt DEMO 1\n.Sh NAME\n.Nm demo\n.Nd show a demo\n.Sh SYNOPSIS\n.Nm\n.Op Fl o Ar file\n.Sh DESCRIPTION\n.Bl -tag\n.It Fl o Ar file\nSee\n.Xr other 3 .\n.El\n.Ss Examples\n.Bd -literal\n# example\n  demo -o file\n.Ed'
	markdown := man_to_markdown(source, '')
	assert vtk.markdown_headings(markdown).map(it.text) == ['NAME', 'SYNOPSIS', 'DESCRIPTION', 'Examples']
	assert markdown.contains('`demo` — show a demo')
	assert markdown.contains('`demo` [`-o` `file`]')
	assert markdown.contains('- `-o` `file` — See `other(3)`.')
	assert markdown.contains('    # example\n      demo -o file')
}

fn test_man_to_markdown_keeps_text_after_blank_lines_and_roff_comments() {
	source := ['.TH DEMO 1', '.SH "FIRST SECTION"', r'This is \fBbold\fP \(em and has an under_score.',
		'', r'.\" Hidden comment', '.so /not/a/standalone/alias', '.TP', '.BI "-o " file',
		'Write the file.', '.SS "Next section"', '.EX', '    echo example', '.EE'].join('\n')
	markdown := man_to_markdown(source, 'demo')
	assert vtk.markdown_headings(markdown).map(it.text) == ['FIRST SECTION', 'Next section']
	assert markdown.contains(r'This is <b>bold</b> — and has an under\_score.')
	assert !markdown.contains('Hidden comment')
	assert markdown.contains('- **-o ***file* — Write the file.')
	assert markdown.contains('        echo example')
}

fn test_catalog_reads_aliases_and_prefers_earlier_manual_paths() ! {
	root := util.temp_dir(pattern: 'vtk-manpages-')!
	defer { os.rmdir_all(root) or {} }
	first := os.join_path(root, 'first')
	second := os.join_path(root, 'second')
	os.mkdir_all(os.join_path(first, 'man1'))!
	os.mkdir_all(os.join_path(first, 'man3'))!
	os.mkdir_all(os.join_path(second, 'man3'))!
	manual := '.TH PRINTF 3\n.SH NAME\nprintf \\- format output'
	os.write_file(os.join_path(first, 'man1', 'print.1'), '.so man3/printf.3\n')!
	os.write_file(os.join_path(first, 'man1', 'loop.1'), '.so loop.1\n')!
	os.write_file(os.join_path(first, 'man1', '2to3.1'), '.SH NAME\nconvert')!
	os.write_file(os.join_path(first, 'man1', 'printf3.1'), '.SH NAME\nother')!
	os.write_file_array(os.join_path(first, 'man3', 'printf.3.gz'), gzip.compress(manual.bytes())!)!
	os.write_file(os.join_path(second, 'man3', 'printf.3'), 'Later copy')!
	pages := read_catalog([first, second])
	assert pages.map(it.title()) == ['2to3(1)', 'loop(1)', 'print(1)', 'printf(3)', 'printf3(1)']
	assert search_pages(pages, 'PRINTF', '') == [3, 4]
	assert search_pages(pages, 'printf(3)', '') == [3]
	assert search_pages(pages, '3 print', '') == [3]
	assert search_pages(pages, '2to3', '') == [0]
	assert search_pages(pages, '', '3') == [3]
	assert pages[2].source()! == manual
	assert page_from_path(pages[2].path).source()! == manual
	assert pages[3].source()! == manual
	pages[1].source() or {
		assert err.msg() == 'Circular manual page alias'
		return
	}
	assert false
}

fn test_reader_filters_opens_and_jumps_within_the_same_window() ! {
	root := util.temp_dir(pattern: 'vtk-manpages-ui-')!
	defer { os.rmdir_all(root) or {} }
	section := os.join_path(root, 'man1')
	os.mkdir(section)!
	os.write_file(os.join_path(section, 'demo.1'), '.SH NAME\ndemo\n.SH EXAMPLES\nTry it.')!
	os.write_file(os.join_path(section, 'other.1'), '.Sh NAME\nOther tool')!
	os.mkdir(os.join_path(root, 'man3'))!
	os.write_file(os.join_path(root, 'man3', 'demo.3'), '.SH NAME\nDemo library')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 104, height: 32})
	ready := chan []Page{cap: 1}
	mut reader := open_reader(mut app, ready, '')
	ready <- read_catalog([root])
	wait_for_catalog(mut app, reader)!
	app.redraw()
	assert reader.results.rect().x < reader.view.rect().x
	assert reader.results.rect().y == reader.search.rect().y + 2
	assert reader.section_filter.rect().h == 1
	assert app.snapshot().contains('Section')
	results := reader.results.rect()
	divider := results.y + results.h
	x := results.x + 2
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: x, y: divider})
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, motion: true, x: x, y: divider + 2})
	assert reader.results.rect().h == results.h + 2
	app.dispatch(vtk.Event{kind: .mouse, button: .left, x: x, y: divider - 2})
	assert reader.results.rect().h == results.h - 2
	assert reader.outline.rect().y == divider
	assert reader.section_filter.rect().h == 1
	app.dispatch(vtk.Event{key: int(vtk.Key.tab)})
	mut section_filter := app.focused_ctl() or { return error('Missing section filter') }
	assert section_filter.kind == .combo
	section_filter.set_value(1)
	assert reader.results.row_count == 2
	app.dispatch(vtk.Event{key: `f`, ctrl: true})
	app.dispatch(vtk.Event{kind: .paste, text: 'demo'})
	assert reader.results.row_count == 1
	cell := reader.results.table_cell_rect(0, 0)
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: cell.x, y: cell.y})
	assert reader.window.text() == 'demo(1) - Manpages'
	assert reader.view.is_readonly()
	assert reader.view.text().contains('Try it.')
	app.redraw()
	outline := reader.outline.rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: outline.x + 2, y: outline.y + 1})
	assert reader.view.caret_position() == reader.view.text().index('## EXAMPLES') or { -1 }
	app.dispatch(vtk.Event{key: `f`, ctrl: true})
	app.dispatch(vtk.Event{kind: .paste, text: 'other'})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert reader.window.text() == 'other(1) - Manpages'
	assert reader.view.caret_position() == 0
	assert reader.outline.tree_rows().map(it.node.text()) == ['NAME']
	assert app.window_list().len == 1
}

fn wait_for_catalog(mut app vtk.App, reader &Reader) ! {
	deadline := time.ticks() + 2000
	for reader.catalog_hook != 0 && time.ticks() < deadline {
		app.step(25)
	}
	if reader.catalog_hook != 0 { return error('Timed out waiting for the manual page catalog') }
}

fn test_reader_menus_work_while_the_catalog_is_pending() ! {
	root := util.temp_dir(pattern: 'vtk-manpages-open-')!
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'local.7.gz')
	os.write_file_array(path, gzip.compress('.SH NAME\nLocal manual'.bytes())!)!
	mut app := vtk.new_app()
	defer { app.fini() }
	ready := chan []Page{cap: 1}
	mut reader := open_reader(mut app, ready, 'original')
	app.redraw()
	assert reader.results.row_count == 0
	assert reader.view.text().contains('Indexing')
	file := reader.window.children().filter(it.text() == 'File')[0]
	help := reader.window.children().filter(it.text() == 'Help')[0]
	mut open := file.children().filter(it.text() == 'Open...')[0]
	mut search := file.children().filter(it.text() == 'Search')[0]
	mut about := help.children().filter(it.text() == 'About')[0]
	app.set_focus(reader.view)
	search.fire()
	app.dispatch(vtk.Event{kind: .paste, text: 'demo'})
	assert reader.search.text() == 'demo'
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('Missing About dialog') }
		assert dialog.text() == 'About Manpages'
		app.redraw()
		assert app.snapshot().contains(app_info.description)
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	about.fire()
	app.after(0, fn [path] (mut app vtk.App) {
		dialog := app.top_window() or { panic('Missing file picker') }
		assert dialog.text() == 'Open file'
		address := dialog.children()[0].children()[0]
		mut field := address.children().filter(it.kind == .entry)[0]
		field.set_text(path)
		app.set_focus(field)
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	open.fire()
	assert reader.window.text() == 'local(7) - Manpages'
	assert reader.view.text().contains('Local manual')
	ready <- [Page{name: 'demo', section: '1'}, Page{name: 'other', section: '1'}]
	wait_for_catalog(mut app, reader)!
	assert reader.results.row_count == 1
	assert reader.results.table_cell(0, 0) == 'demo'
	assert reader.window.text() == 'local(7) - Manpages'
	assert reader.status.text() == '1 of 2 manual pages  |  local(7)'
}

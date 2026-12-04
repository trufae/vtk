module word

import io.util
import os
import vtk

fn test_help_about_uses_the_word_app_details() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	window := app.top_window() or { panic('missing Word window') }
	help := window.children().filter(it.get_text() == 'Help')[0]
	mut about := help.children().filter(it.get_text() == 'About')[0]
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Word About dialog') }
		assert dialog.get_text() == 'About ${app_info.name}'
		app.redraw()
		text := app.snapshot()
		assert text.contains('${app_info.name} version ${app_info.version}')
		assert text.contains(app_info.description)
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	about.fire()
	assert app.top_window() == ?&vtk.Ctl(window)
}

fn test_canceling_save_as_keeps_the_edit_group_open() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut doc := &Document{
		window:  app.window('Document', 60, 20)
		view:    vtk.markdown('a')
		outline: vtk.tree()
		status:  vtk.statusbar('')
		toolbar: vtk.toolbar()
	}
	doc.view.begin_edit_group()
	assert doc.view.replace_range(1, 1, 'b')
	app.after(0, fn (mut app vtk.App) {
		mut dialog := app.top_window() or { panic('missing Save As dialog') }
		app.close(mut dialog)
	})
	assert !save(mut doc, true, mut app)
	assert doc.view.replace_range(2, 2, 'c')
	assert doc.view.undo()
	assert doc.view.get_text() == 'a'
}

fn test_text_decorations_from_toolbar_and_format_menu() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	window := app.top_window() or { panic('missing Word window') }
	mut doc := window.context[Document]() or { panic('missing Word document') }
	mut underline := doc.toolbar.children().filter(it.get_text() == 'U')[0]
	format := window.children().filter(it.get_text() == 'Format')[0]
	mut strike := format.children().filter(it.get_text() == 'Strikethrough')[0]
	doc.view.markdown_mode(.edit)
	doc.view.set_text('café\n\nfinish')
	doc.view.cursor = 'café'.len
	doc.view.anchor = 0
	underline.fire()
	assert doc.view.get_text() == '<u>café</u>\n\nfinish'
	assert doc.view.undo()
	assert doc.view.get_text() == 'café\n\nfinish'
	doc.view.cursor = doc.view.get_text().len
	strike.fire()
	assert doc.view.get_text() == '~~café~~\n\n~~finish~~'
	assert doc.view.undo()
	assert doc.view.get_text() == 'café\n\nfinish'
	doc.view.markdown_mode(.read)
	underline.fire()
	strike.fire()
	assert doc.view.get_text() == 'café\n\nfinish'
	start, end := doc.view.selection()
	assert start == 0 && end == doc.view.get_text().len
	doc.view.markdown_mode(.edit)
	doc.view.anchor = -1
	doc.view.cursor = 0
	strike.fire()
	assert doc.view.replace_selection('draft')
	assert doc.view.get_text() == '<s>draft</s>café\n\nfinish'
}

fn test_wrap_outline_toggles_heading_rows_and_remembers_the_setting() ! {
	home := util.temp_dir(pattern: 'vtk-word-outline-')!
	defer { os.rmdir_all(home) or {} }
	home_key := $if windows { 'USERPROFILE' } $else { 'HOME' }
	old_home := os.getenv_opt(home_key)
	os.setenv(home_key, home, true)
	defer {
		if value := old_home { os.setenv(home_key, value, true) } else { os.unsetenv(home_key) }
	}

	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	window := app.top_window() or { return error('missing Word window') }
	mut doc := window.context[Document]() or { return error('missing Word document') }
	view_menu := window.children().filter(it.get_text() == 'View')[0]
	mut toggle := view_menu.children().filter(it.get_text().trim_space() == 'Wrap outline')[0]
	outline := doc.outline.rect()
	// Leave just one column before the wide character at the edge.
	prefix := 'x'.repeat(outline.w - 4)
	doc.view.set_text('# First\n\n# ${prefix}界Tail\n\n# Last heading')
	update(mut doc)
	app.redraw()
	assert doc.outline.wrap_mode() == .none
	assert app.snapshot().split_into_lines()[outline.y + 2].contains('  Last heading')

	toggle.fire()
	app.redraw()
	assert doc.outline.wrap_mode() == .character && doc.view.wrap_mode() == .none
	assert toggle.get_text() == '✓ Wrap outline' && load_prefs().outline_wrap
	rows := app.snapshot().split_into_lines()
	assert rows[outline.y + 2].contains('  界Tail')
	assert rows[outline.y + 3].contains('  Last heading')

	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: outline.x + 2, y: outline.y + 2})
	assert doc.view.caret_position() == '# First\n\n'.len
	assert app.focused_ctl() == ?&vtk.Ctl(doc.view)
	app.set_focus(doc.outline)
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	assert doc.view.caret_position() == doc.view.get_text().len - '# Last heading'.len

	toggle.fire()
	app.redraw()
	assert doc.outline.wrap_mode() == .none && !load_prefs().outline_wrap
	assert app.snapshot().split_into_lines()[outline.y + 2].contains('  Last heading')
}

fn test_outline_nests_headings_and_keeps_branches_aligned_when_labels_wrap() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.theme = vtk.theme_preset(.dark)
	launch(mut app)
	window := app.top_window() or { panic('missing Word window') }
	mut doc := window.context[Document]() or { panic('missing Word document') }
	doc.outline.hidden = false
	doc.outline.set_wrap_mode(.character)
	doc.view.markdown_mode(.source)
	app.redraw()
	outline := doc.outline.rect()
	prefix := 'é'.repeat(outline.w - 7)
	doc.view.set_text('# First\n   ### Section\n#### ${prefix}Tail\n### Sibling ##\n  ~~~~ markdown\n# Hidden\n~~~\n## Still hidden\n~~~~\n    # Indented code\n#hashtag\n####### Invalid\n# Last\n## Child of last')
	update(mut doc)
	app.redraw()

	nodes := doc.outline.tree_rows()
	assert nodes.map(it.depth) == [0, 1, 2, 1, 0, 1]
	assert nodes.map(it.node.get_text()) == ['First', 'Section', prefix + 'Tail', 'Sibling', 'Last', 'Child of last']
	rows := app.snapshot().split_into_lines()
	assert rows[outline.y + 1].contains('├─▾ Section')
	assert rows[outline.y + 2].contains('│ └─  ' + prefix)
	assert rows[outline.y + 3].contains('│     Tail')
	assert rows[outline.y + 4].contains('└─  Sibling')

	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: outline.x + 6, y: outline.y + 3})
	assert doc.view.caret_position() == '# First\n   ### Section\n'.len
	app.set_focus(doc.outline)
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	assert doc.view.caret_position() == '# First\n   ### Section\n#### ${prefix}Tail\n'.len

	app.theme.ascii = true
	app.redraw()
	ascii_rows := app.snapshot().split_into_lines()
	assert ascii_rows[outline.y + 1].contains('|-v Section')
	assert ascii_rows[outline.y + 4].contains('`-  Sibling')

	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: outline.x + 2, y: outline.y + 1})
	assert doc.outline.tree_rows().len == 5
	assert doc.view.caret_position() == '# First\n'.len
	app.redraw()
	assert app.snapshot().split_into_lines()[outline.y + 1].contains('|-> Section')
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: outline.x + 2, y: outline.y + 1})
	assert doc.outline.tree_rows().len == 6
}

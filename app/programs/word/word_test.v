module word

import vtk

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
	assert doc.view.text == 'a'
}

fn test_text_decorations_from_toolbar_and_format_menu() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	window := app.top_window() or { panic('missing Word window') }
	mut doc := window.context[Document]() or { panic('missing Word document') }
	mut underline := doc.toolbar.children().filter(it.text == 'U')[0]
	format := window.children().filter(it.text == 'Format')[0]
	mut strike := format.children().filter(it.text == 'Strikethrough')[0]
	doc.view.markdown_mode(.edit)
	doc.view.set_text('café\n\nfinish')
	doc.view.cursor = 'café'.len
	doc.view.anchor = 0
	underline.fire()
	assert doc.view.text == '<u>café</u>\n\nfinish'
	assert doc.view.undo()
	assert doc.view.text == 'café\n\nfinish'
	doc.view.cursor = doc.view.text.len
	strike.fire()
	assert doc.view.text == '~~café~~\n\n~~finish~~'
	assert doc.view.undo()
	assert doc.view.text == 'café\n\nfinish'
	doc.view.markdown_mode(.read)
	underline.fire()
	strike.fire()
	assert doc.view.text == 'café\n\nfinish'
	start, end := doc.view.selection()
	assert start == 0 && end == doc.view.text.len
	doc.view.markdown_mode(.edit)
	doc.view.anchor = -1
	doc.view.cursor = 0
	strike.fire()
	assert doc.view.replace_selection('draft')
	assert doc.view.text == '<s>draft</s>café\n\nfinish'
}

module common

import vtk

fn test_unsaved_prompt_docks_the_actions_inside_the_bottom_margin() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut owner := app.window('Document', 42, 12)
	app.after(0, fn (mut app vtk.App) {
		app.redraw()
		dialog := app.top_window() or { panic('missing unsaved changes dialog') }
		assert dialog.get_text() == 'Unsaved changes'
		client := dialog.content_rect()
		body := dialog.children()[0].children()
		assert body[0].get_text() == 'Are you sure?'
		assert body[0].rect().x == client.x + 1
		assert body[0].rect().y < body[1].rect().y
		assert app.snapshot().contains('Are you sure?')
		buttons := body[1].children()
		assert buttons.map(it.get_text()) == ['Save', 'Discard', 'Cancel']
		for button in buttons {
			area := button.rect()
			assert area.y + area.h == client.y + client.h - 1
		}
		last := buttons.last().rect()
		assert last.x + last.w == client.x + client.w - 1
		discard := buttons[1].rect()
		app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: discard.x, y: discard.y})
	})
	assert ask_unsaved(mut app, owner, 'Unsaved changes') == .discard
}

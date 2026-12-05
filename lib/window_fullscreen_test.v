module vtk

fn test_fullscreen_fills_the_terminal_and_restores_window_chrome() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut window := app.window('Game window', 32, 12)
		window.add_menu('Game menu')
		mut body := canvas(1, 1, fn (mut c Ctl, mut screen Screen) {
			screen.fill(c.content_rect(), `X`, white, black)
		})
		body.focusable = true
		window.add(mut body)
		app.set_focus(body)
		app.redraw()
		original := window.rect()

		app.dispatch(Event{key: int(Key.f11)})
		app.redraw()
		assert window.is_fullscreen()
		assert body.content_rect() == Rect{0, 0, 80, 24}
		assert app.screen.cells[0].glyph == 'X' && app.screen.cells.last().glyph == 'X'
		assert app.window_at(0, app.bar_y()) == ?&Ctl(window)
		assert !window.on_frame(0, app.bar_y()) && window.menu_at(2, 1) == none
		assert body.has_focus()
		assert !app.snapshot().contains('Game window') && !app.snapshot().contains('[Start]')

		app.dispatch(Event{kind: .resize, width: 96, height: 30})
		app.redraw()
		assert body.content_rect() == Rect{0, 0, 96, 30}
		app.dispatch(Event{key: int(Key.escape), ctrl: true})
		assert app.popups.len > 0 && window.is_fullscreen()
		app.dispatch(Event{key: int(Key.escape)})
		assert app.popups.len == 0 && window.is_fullscreen()
		app.dispatch(Event{key: `0`, ctrl: true})
		app.redraw()
		assert !window.is_fullscreen() && window.rect() == original
		assert app.snapshot().contains('Game window') && app.snapshot().contains('Game menu')
		assert app.snapshot().contains('[Start]') && body.has_focus()
		app.dispatch(Event{key: int(Key.escape), ctrl: true})
		assert app.popups.len > 0 && !window.is_fullscreen()
	}
}

fn test_fullscreen_restores_maximized_geometry_and_keeps_modal_input() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Game', 32, 12)
	mut pinned := app.window('Pinned', 20, 8)
	app.always_on_top(mut pinned, true)
	original := window.rect()
	app.maximize(mut window)
	app.dispatch(Event{key: `0`, ctrl: true})
	assert pinned.is_fullscreen()
	assert app.set_fullscreen(mut window, true)
	assert !pinned.is_fullscreen() && app.top_window() == ?&Ctl(window)
	mut modal := app.window('Dialog', 24, 6)
	assert app.begin_modal(mut modal, window, .window)
	app.dispatch(Event{key: int(Key.f11)})
	assert window.is_fullscreen() && !modal.is_fullscreen() && app.input_window() == ?&Ctl(modal)
	assert app.close(mut modal)
	app.dispatch(Event{key: int(Key.f11)})
	assert !window.is_fullscreen() && window.is_maximized() && window.rect() == app.work_area()
	app.restore(mut window)
	assert window.rect() == original
}

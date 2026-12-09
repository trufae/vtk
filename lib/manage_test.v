module vtk

fn test_manage_legacy_keys_cycle_focus_and_leave_typing_to_the_widget() {
	mut app := new_app()
	mut a := app.window('A', 24, 8)
	mut field := entry('', 0)
	mut action := button('Run')
	a.add(mut action)
	a.add(mut field)
	app.window('B', 24, 8)
	mut input := Input{}
	for e in input.feed('\x07nf') { app.dispatch(e) }
	assert same_ctl(app.input_window(), a) && a.is_fullscreen()
	for e in input.feed('fvj\rhello') { app.dispatch(e) }
	assert !a.is_fullscreen() && field.has_focus()
	assert field.text() == 'hello'
}

fn test_manage_pointer_drag_reuses_window_mouse_capture_and_releases_on_blur() {
	mut app := new_app()
	mut w := app.window('Drag target', 34, 8)
	app.redraw()
	original := w.rect()
	app.move_pointer(w.x + 10, w.y)
	mut input := Input{}
	for e in input.feed('\x07c ll') { app.dispatch(e) }
	assert w.has_mouse_capture()
	assert w.rect().x == original.x + 2
	app.dispatch(Event{kind: .focus_out})
	assert !w.has_mouse_capture()
	assert app.virtual_button == .none && app.manage_mode == .off
}

fn test_manage_placement_cancel_and_window_picker_restore() {
	mut app := new_app()
	mut a := app.window('First', 36, 8)
	mut b := app.window('Second', 36, 8)
	app.minimize(mut b)
	original := a.rect()
	mut input := Input{}
	for e in input.feed('\x07mll') { app.dispatch(e) }
	assert a.rect().x == original.x + 2
	app.dispatch(Event{key: int(Key.escape)})
	assert a.rect() == original
	for e in input.feed('wj\r') { app.dispatch(e) }
	assert !b.is_minimized() && same_ctl(app.input_window(), b)
}

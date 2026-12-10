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

fn test_manage_pointer_follows_mouse_and_right_clicks_context_menus() {
	mut app := new_app()
	mut w := app.window('Pointer', 28, 8)
	mut target := button('Target')
	mut menu := context_menu()
	menu.menu_item('Context action', fn (mut _ Ctl, mut app App) { app.clipboard_set('Selected') })
	target.set_menu(mut menu)
	w.add(mut target)
	app.redraw()
	mut input := Input{}
	for e in input.feed('\x07c\x1b[<35;${target.x + 1};${target.y + 1}M') { app.dispatch(e) }
	assert app.manage_mode == .pointer
	x, y := app.mouse_position()
	assert x == target.x && y == target.y
	assert app.manage_status().contains('R right-click')
	app.dispatch(Event{key: int(`R`)})
	assert app.popups.len == 1 && same_ctl(app.popups[0].popup_owner, menu)
	p := app.popups[0]
	// Move onto the menu item with the mouse, then click with the virtual pointer.
	for e in input.feed('\x1b[<35;${p.x + 3};${p.y + 2}M\r') { app.dispatch(e) }
	assert app.clipboard_text() == 'Selected' && app.popups.len == 0
	assert app.manage_mode == .pointer && app.virtual_button == .none

	bar_x, bar_y := app.bar_buttons_rect().x + text_width('[= Pointer]'), app.bar_y()
	app.dispatch(Event{kind: .mouse, x: bar_x, y: bar_y, motion: true})
	app.redraw()
	assert app.snapshot().contains('[= Pointer]')
	app.dispatch(Event{key: int(`r`)})
	app.redraw()
	assert app.popups.len == 1 && app.snapshot().contains('Minimize')
}

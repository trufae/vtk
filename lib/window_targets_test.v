module vtk

fn test_window_actions_reject_widget_targets_before_mutation() {
	actions := [
		fn (mut app App, mut c Ctl) { app.raise(mut c) },
		fn (mut app App, mut c Ctl) { app.move(mut c, 9, 4) },
		fn (mut app App, mut c Ctl) { app.minimize(mut c) },
		fn (mut app App, mut c Ctl) { app.maximize(mut c) },
		fn (mut app App, mut c Ctl) { app.restore(mut c) },
		fn (mut app App, mut c Ctl) { app.always_on_top(mut c, true) },
		fn (mut app App, mut c Ctl) { app.tile_side(mut c, .left) },
		fn (mut app App, mut c Ctl) { app.begin_placement(mut c, false) },
		fn (mut app App, mut c Ctl) { app.window_menu(mut c, 0, 0) },
		fn (mut app App, mut c Ctl) { assert !app.close(mut c) },
		fn (mut app App, mut c Ctl) { assert !app.set_default_button(mut c, none) },
		fn (mut app App, mut c Ctl) { assert !app.set_size_limits(mut c, 20, 6, 40, 12) },
		fn (mut app App, mut c Ctl) { assert !app.move_window_to_desktop(mut c, 2) },
		fn (mut app App, mut c Ctl) { assert app.modal_for(mut c, none) == -1 },
	]
	for attached in [false, true] {
		for action in actions {
			mut app := new_app()
			defer { app.fini() }
			app.set_desktop_count(2)
			mut w := app.window('Window', 30, 8)
			mut c := button('Button')
			if attached { w.add(mut c); app.set_focus(c) }
			mut menu := context_menu()
			menu.menu_item('Keep', fn (mut _ Ctl, mut _ App) {})
			app.open_menu(menu, 0, 0)
			app.after(0, fn (mut app App) { app.quit() })
			before := c.rect()
			app.dirty = false
			action(mut app, mut c)
			assert c.rect() == before && !c.is_closed() && !c.is_minimized() && !c.is_maximized()
			assert !c.is_modal() && !c.is_always_on_top() && c.get_desktop_id() == 1
			assert app.window_list() == [w] && app.popups.len == 1 && app.placement == none
			assert !app.dirty && app.is_running()
			assert (c.parent_ctl() != none) == attached
		}
	}
}

fn test_window_size_limits_require_an_open_owned_window() {
	mut app := new_app()
	mut other := new_app()
	defer { app.fini(); other.fini() }
	mut window := app.window('Owner', 30, 8)
	before := window.rect()
	assert !other.set_size_limits(mut window, 40, 10, 0, 0)
	assert window.rect() == before && window.min_w == 16 && window.min_h == 3
	assert app.set_size_limits(mut window, 40, 10, 0, 0)
	assert window.rect().w == 40 && window.rect().h == 10
	window.detach()
	assert !app.set_size_limits(mut window, 50, 12, 0, 0)
	app.raise(mut window)
	assert app.close(mut window)
	assert !app.set_size_limits(mut window, 50, 12, 0, 0)
	assert window.rect().w == 40 && window.rect().h == 10
}

fn test_default_button_respects_visibility_and_enabled_state() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Default', 30, 8)
	mut field := entry('', 0)
	mut row := button_bar()
	mut action := button('Apply')
	action.changed = fn (mut c Ctl, mut _ App) { c.data++ }
	window.add(mut field)
	window.add(mut row)
	row.add(mut action)
	app.set_focus(field)
	assert app.set_default_button(mut window, action)
	assert !app.set_default_button(mut window, field)
	assert !app.set_default_button(mut window, window)
	assert window.get_default_button() == ?&Ctl(action)
	enter := Event{key: int(Key.enter)}
	action.disabled = true
	app.dispatch(enter)
	action.fire()
	assert action.data == 0
	action.disabled = false
	action.hidden = true
	app.dispatch(enter)
	assert action.data == 0
	action.hidden = false
	row.disabled = true
	app.dispatch(enter)
	assert action.data == 0
	row.disabled = false
	app.dispatch(enter)
	assert action.data == 1
}

fn test_default_focus_uses_an_available_child_and_clears_on_detach() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Window', 30, 8)
	mut first := entry('', 0)
	mut preferred := button('Preferred')
	window.add(mut first)
	assert !app.set_default_focus(mut window, preferred)
	window.add(mut preferred)
	assert app.set_default_focus(mut window, preferred)
	mut other := app.window('Other', 30, 8)
	app.raise(mut window)
	assert preferred.has_focus()
	app.raise(mut other)
	preferred.disabled = true
	app.raise(mut window)
	assert first.has_focus()
	preferred.detach()
	assert window.default_focus == none
}

fn test_modal_requests_reject_nonwindow_owners_and_dependency_cycles() {
	mut app := new_app()
	defer { app.fini() }
	mut owner := app.window('Owner', 30, 8)
	mut child := app.window('Child', 30, 8)
	mut field := button('Button')
	owner.add(mut field)
	app.after(0, fn (mut app App) { app.quit() })
	assert app.modal_for(mut child, field) == -1
	assert app.modal_for(mut owner, owner) == -1
	assert app.modal_for(mut child, none, scope: .window) == -1
	assert app.begin_modal(mut child, owner, .window)
	assert app.modal_for(mut owner, child) == -1
	assert app.modal_for(mut child, none) == -1
	assert !owner.is_modal() && app.is_running()
}

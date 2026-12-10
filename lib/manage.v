module vtk

enum ManageMode {
	off
	window
	widgets
	pointer
	tiles
}

fn (mut app App) set_manage_mode(mode ManageMode) {
	if mode == .off && app.placement != none { app.placement_key(Event{key: int(Key.escape)}) }
	previous := app.manage_mode
	if previous == .tiles || (mode == .off && previous != .pointer) { app.end_tile_edit(false) }
	if previous == mode { return }
	app.invalidate_pointer()
	app.manage_mode = mode
	if previous == .tiles {
		app.tile_command = .none
	}
	if previous == .pointer { app.release_virtual_pointer() }
	if mode == .pointer {
		if app.mouse_x < 0 || app.mouse_y < 0 { app.move_pointer(app.width / 2, app.height / 2) }
	}
	if previous == .pointer || mode == .pointer { app.sync_mouse_motion() }
	app.dirty = true
	if previous == .off { app.sync_keyboard_focus() }
}

fn (app &App) manage_status() string {
	if app.placement != none {
		return (if app.placement_resize { 'Resize' } else { 'Move' }) + '  h/j/k/l or arrows  Enter apply  Esc cancel'
	}
	return match app.manage_mode {
		.off { '' }
		.window { 'Manage  Enter commands  n/p windows  f fullscreen  v widgets  c pointer  t tiling' }
		.widgets { 'Widgets  j/k focus  Enter use  Esc back' }
		.pointer {
			if app.mouse_y == app.bar_y() && app.bar_height() > 0 { return '' }
			'Pointer  Arrows move  Enter click  R right-click  Space drag  ? help  Esc back'
		}
		.tiles {
			if app.tile_edit != none { return 'Resize divider  arrows or h/j/k/l  Enter apply  Esc cancel' }
			if app.tile_command != .none { return 'Tiling  choose a direction  Esc cancel' }
			if !app.tiling_enabled() { return 'Tiling  t enable  Enter commands  Esc back' }
			if app.tiles[app.active_desktop - 1].fallback { return 'Tiling  terminal too small  n/p cycle windows' }
			'Tiling  h/j/k/l focus  s split  x swap  r divider  u float  Enter commands'
		}
	}
}

fn direction_key(key int) int {
	return match key {
		`h` { int(Key.left) }
		`j` { int(Key.down) }
		`k` { int(Key.up) }
		`l` { int(Key.right) }
		else { key }
	}
}

fn direction_step(key int) (int, int) {
	match direction_key(key) {
		int(Key.left) { return -1, 0 }
		int(Key.right) { return 1, 0 }
		int(Key.up) { return 0, -1 }
		int(Key.down) { return 0, 1 }
		else { return 0, 0 }
	}
}

fn (mut app App) manage_key(e Event) bool {
	if app.manage_mode == .off { return false }
	if e.key_action == .release { return true }
	if app.popups.len > 0 && (app.manage_mode != .pointer || app.manage_popup || e.key == int(Key.escape)) {
		app.popup_key(e)
		return true
	}
	if app.placement != none {
		app.placement_key(e)
		return true
	}
	if e.ctrl || e.alt { return true }
	if app.manage_mode == .tiles && (e.key != int(Key.escape) || app.tile_edit != none || app.tile_command != .none) {
		app.tile_key(e)
		return true
	}
	if e.key == int(Key.escape) {
		app.set_manage_mode(if app.manage_mode == .window { .off } else { .window })
		return true
	}
	match app.manage_mode {
		.window {
			if e.key_action != .repeat || e.key in [int(`n`), int(`p`)] {
				app.manage_window_command(e.key)
			}
		}
		.widgets {
			key := direction_key(e.key)
			if key in [int(Key.up), int(Key.down), int(Key.tab)] {
				app.focus_next(key == int(Key.up) || (key == int(Key.tab) && e.shift))
			} else if key == int(Key.enter) && e.key_action != .repeat {
				if mut c := app.focus {
					if c.kind in [.button, .toolbutton, .checkbox, .switch, .combo]
						&& app.widget_key(mut c, e) { return true }
				}
				app.set_manage_mode(.off)
			}
		}
		.pointer {
			key := lower_key(e.key)
			dx, dy := direction_step(key)
			if dx != 0 || dy != 0 {
				app.virtual_mouse(app.virtual_button, app.virtual_button != .none, true, dx, dy)
			} else if e.key_action != .repeat {
				app.pointer_command(key)
			}
		}
		.off, .tiles {}
	}
	return true
}

fn (mut app App) manage_window_command(key int) {
	match key {
		`n`, `p` { app.cycle_window(key == `p`) }
		`f` { app.toggle_window_fullscreen() }
		`v` { app.set_manage_mode(.widgets) }
		`c` { app.set_manage_mode(.pointer) }
		`t` { app.set_manage_mode(.tiles) }
		`w` { app.manage_window_picker() }
		`m`, `r` {
			if mut w := app.input_window() { app.begin_placement(mut w, key == `r`) }
		}
		int(Key.enter), `?` { app.show_manage_menu() }
		else {}
	}
}

fn (mut app App) show_manage_menu() {
	mut menu := context_menu()
	for key, label in {int(`n`): 'Next window', int(`p`): 'Previous window', int(`f`): 'Toggle fullscreen',
		int(`w`): 'Windows', int(`v`): 'Widgets', int(`c`): 'Pointer', int(`t`): 'Tiling'} {
		shortcut := match key {
			`n` { 'n / ' + app.window_key(.next_window) }
			`p` { 'p / ' + app.window_key(.previous_window) }
			`f` { 'f / ' + app.window_key(.fullscreen) }
			else { rune(key).str() }
		}
		menu.menu_item(label, fn [key] (mut _ Ctl, mut app App) {
			app.manage_window_command(key)
		}, shortcut: shortcut)
	}
	if w := app.input_window() {
		mut actions := menu.add_menu('Window actions')
		app.add_window_actions(mut actions, w)
	}
	if app.desktop && !app.start_menu_blocked() {
		menu.menu_item('Start', fn (mut _ Ctl, mut app App) { app.app_menu(0, app.bar_y()) })
	}
	if app.desktop_count > 1 && app.blocker(none) == none {
		mut desktops := menu.add_menu('Switch desktop')
		for id in 1 .. app.desktop_count + 1 {
			mut item := desktops.menu_item('Desktop ${id}', fn [id] (mut _ Ctl, mut app App) { app.switch_desktop(id) })
			item.disabled = id == app.active_desktop
		}
	}
	menu.menu_item('Return to application', fn (mut _ Ctl, mut app App) {
		app.set_manage_mode(.off)
	}, shortcut: app.window_key(.manage))
	app.show_menu(menu, 0, app.work_area().y, none)
}

fn (mut app App) manage_window_picker() {
	mut windows := app.windows.filter(app.on_desktop(it) && !it.closed && !it.hidden && !it.disabled)
	windows.sort(a.window_order < b.window_order)
	mut menu := context_menu()
	for w in windows {
		mut item := menu.menu_item(w.caption + if w.minimized { ' (minimized)' } else { '' },
			fn (mut item Ctl, mut app App) {
				if mut window := item.link { app.activate_window(mut window) }
			})
		item.link = w
		item.disabled = app.blocker(w) != none
	}
	app.show_menu(menu, 0, app.work_area().y, none)
}

fn (mut app App) dispatch_mouse(e Event) {
	app.move_pointer(e.x, e.y)
	app.mouse(e)
	app.update_hover()
	app.sync_mouse_pointer()
}

fn (mut app App) virtual_mouse(button MouseButton, pressed bool, motion bool, dx int, dy int) {
	x := clamp(app.mouse_x + dx, 0, app.width - 1)
	y := clamp(app.mouse_y + dy, 0, app.height - 1)
	app.dispatch_mouse(Event{kind: .mouse, x: x, y: y, button: button, pressed: pressed, motion: motion})
}

fn (mut app App) release_virtual_pointer() {
	held := app.virtual_button
	if held == .none { return }
	app.virtual_button = .none
	app.virtual_mouse(held, false, false, 0, 0)
}

fn (mut app App) press_virtual_pointer(button MouseButton) {
	app.virtual_button = button
	app.virtual_mouse(button, true, false, 0, 0)
}

fn (mut app App) pointer_command(key int) {
	match key {
		int(Key.space) {
			if app.virtual_button != .none {
				app.release_virtual_pointer()
			} else {
				app.press_virtual_pointer(.left)
			}
		}
		`u`, `d`, `[`, `]` {
			wheel := match key {
				`u` { MouseButton.wheel_up }
				`d` { MouseButton.wheel_down }
				`[` { MouseButton.wheel_left }
				else { MouseButton.wheel_right }
			}
			app.virtual_mouse(wheel, true, false, 0, 0)
		}
		int(Key.enter), `r`, `b`, `x` {
			app.release_virtual_pointer()
			click := match key {
				`r` { MouseButton.right }
				`b` { MouseButton.middle }
				else { MouseButton.left }
			}
			for _ in 0 .. if key == `x` { 2 } else { 1 } {
				if app.manage_mode != .pointer { break }
				app.press_virtual_pointer(click)
				app.release_virtual_pointer()
			}
		}
		`?` {
			app.release_virtual_pointer()
			mut menu := context_menu()
			for command, label in {int(Key.enter): 'Click', int(`r`): 'Right-click', int(`b`): 'Middle-click',
				int(`x`): 'Double-click', int(`u`): 'Scroll up', int(`d`): 'Scroll down',
				int(`[`): 'Scroll left', int(`]`): 'Scroll right'} {
				menu.menu_item(label, fn [command] (mut _ Ctl, mut app App) {
					app.pointer_command(command)
				}, shortcut: if command == int(Key.enter) { 'Enter' } else { rune(command).str() })
			}
			app.show_menu(menu, app.mouse_x, app.mouse_y, none)
			app.manage_popup = app.popups.len > 0
		}
		else {}
	}
}

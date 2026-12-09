module vtk

pub enum WindowShortcut {
	next_window
	previous_window
	fullscreen
	leave_fullscreen
	manage
}

const default_window_keys = {
	WindowShortcut.next_window:     'F7, Ctrl+Tab'
	WindowShortcut.previous_window: 'F8, Ctrl+Shift+Tab'
	WindowShortcut.fullscreen:       'F11'
	WindowShortcut.leave_fullscreen: 'Ctrl+0'
	WindowShortcut.manage:           'F12, Ctrl+G'
}

struct WindowKeys {
	bindings map[WindowShortcut][]Binding
	actions  map[int]WindowShortcut
}

fn binding_index(key int, ctrl bool, alt bool, shift bool) int {
	return lower_key(key) * 8 + int(ctrl) + int(alt) * 2 + int(shift) * 4
}

fn default_window_keymap() WindowKeys {
	return WindowKeys{}.with_keys(default_window_keys) or { panic(err) }
}

fn (keys &WindowKeys) with_keys(changes map[WindowShortcut]string) !WindowKeys {
	mut bindings := keys.bindings.clone()
	for action, text in changes {
		mut list := []Binding{}
		if text.trim_space().to_lower() != 'none' {
			for part in text.split(',') {
				binding := parse_binding(part) or { return error('${action}: ${err.msg()}') }
				if binding.key == 0 { return error('${action}: None must be used alone') }
				list << binding
			}
		}
		bindings[action] = list
	}
	mut actions := map[int]WindowShortcut{}
	for action, list in bindings {
		for binding in list {
			index := binding_index(binding.key, binding.ctrl, binding.alt, binding.shift)
			if previous := actions[index] {
				return error('${binding} is assigned to both ${previous} and ${action}')
			}
			actions[index] = action
		}
	}
	return WindowKeys{bindings: bindings, actions: actions}
}

// set_window_keys replaces the bindings for each supplied action as one change.
pub fn (mut app App) set_window_keys(changes map[WindowShortcut]string) ! {
	app.window_keys = app.window_keys.with_keys(changes)!
	app.dirty = true
}

pub fn (app &App) window_key(action WindowShortcut) string {
	list := app.window_keys.bindings[action]
	return if list.len == 0 { 'None' } else { list.map(it.str()).join(', ') }
}

fn (mut app App) window_shortcut(e Event) bool {
	if e.key_action == .release { return false }
	action := app.window_keys.actions[binding_index(e.key, e.ctrl, e.alt, e.shift)] or { return false }
	if e.key_action == .repeat && action in [.fullscreen, .leave_fullscreen, .manage] { return true }
	match action {
		.next_window, .previous_window { app.cycle_window(action == .previous_window) }
		.manage {
			app.release_virtual_pointer()
			app.close_popups()
			app.set_manage_mode(if app.manage_mode == .off { .window } else { .off })
		}
		.fullscreen, .leave_fullscreen {
			if action == .leave_fullscreen && app.fullscreen_window() == none {
				if app.desktop { return false }
				if mut w := app.front_input_window() { app.set_fullscreen(mut w, true) }
				return true
			}
			app.release_virtual_pointer()
			app.toggle_window_fullscreen()
		}
	}
	return true
}

fn (mut app App) toggle_window_fullscreen() {
	if mut fullscreen := app.fullscreen_window() {
		app.set_fullscreen(mut fullscreen, false)
	} else if mut w := app.input_window() {
		app.set_fullscreen(mut w, true)
	}
}

fn (mut app App) cycle_window(back bool) {
	active := app.input_window()
	direction := if back { -1 } else { 1 }
	order := if active != none { active.window_order * direction } else { 0 }
	mut nearest, mut wrap := ?&Ctl(none), ?&Ctl(none)
	mut nearest_order, mut wrap_order := max_int, max_int
	for w in app.windows {
		if !app.accepts_window_input(w) || same_ctl(w, active) { continue }
		position := w.window_order * direction
		if position < wrap_order { wrap, wrap_order = w, position }
		if position > order && position < nearest_order {
			nearest, nearest_order = w, position
		}
	}
	mut next := nearest or { wrap or { return } }
	app.activate_window(mut next)
}

fn (mut app App) activate_window(mut next Ctl) {
	app.release_virtual_pointer()
	if !app.can_manage(&next) || !app.on_desktop(&next) || next.closed || next.hidden
		|| next.disabled || app.blocker(&next) != none { return }
	app.end_tile_edit(false)
	if app.placement != none { app.placement_key(Event{key: int(Key.escape)}) }
	if mut fullscreen := app.fullscreen_window() {
		if !same_ctl(fullscreen, &next) {
			fullscreen.leave_fullscreen()
			if fullscreen.tile_restore != none { app.reflow_tiles(fullscreen.desktop_id) }
		}
	}
	app.drag, app.scroll_drag = none, none
	app.close_popups()
	app.raise(mut next)
}

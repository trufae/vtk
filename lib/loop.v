module vtk

import math { max, min }
import os
import time

pub fn (mut app App) init() ! {
	if app.started { return }
	old_area := app.work_area()
	$if vtk_snapshot ? {
		app.rendering = RenderOptions{...app.rendering, backend: .memory}
	}
	if app.rendering == RenderOptions{} {
		app.rendering = RenderOptions{
			backend: if os.getenv('VTK_RENDERER') == 'conservative' { .conservative } else { .ansi }
			slow_terminal: os.getenv('VTK_SLOW_TERMINAL') == '1'
		}
	}
	if app.rendering.backend != .memory {
		app.driver.conservative = app.rendering.backend == .conservative
		app.driver.start()!
		app.width, app.height = app.driver.size()
	}
	app.started = true
	app.terminal_focused = true
	app.clear_mouse()
	app.touch_titles = os.getenv('TERMUX_VERSION') != ''
	if app.driver.active && app.desktop { app.settings_load() or {} }
	if old_area != app.work_area() { app.resize_windows(old_area) }
	app.sync_mouse_motion()
	app.screen.resize(app.width, app.height)
	app.dirty = true
}
pub fn (mut app App) fini() {
	if app.finishing { return }
	app.finishing = true
	defer { app.finishing = false }
	app.running = false
	app.set_manage_mode(.off)
	app.clear_mouse()
	app.tiles = [4]DesktopTiles{}
	for app.windows.len > 0 {
		mut w := app.windows.pop()
		app.dispose_ctl(mut w)
	}
	app.windows = []
	app.clear_desktop_input()
	app.active_window = none
	app.focus = none
	app.keyboard_target = none
	app.keyboard_flags = 0
	app.desktop_focus = [4]?&Ctl{}
	app.hooks = []
	app.terminals, app.spinners, app.editors = [], [], []
	app.events = []
	for mut notice in app.notices { notice.closed = true }
	app.notices = []
	app.launchers = []
	app.desktop_surface = DesktopSurface{}
	app.overlay = none
	app.bar_widgets = []
	app.bar_widget_preferences = map[string]bool{}
	app.window_layout = WindowLayout{}
	app.screen = Screen{}
	app.input = Input{}
	app.clipboard = ''
	app.clipboard_context = none
	app.run_command = none
	app.ctrl_c_handler = none
	app.driver.stop()
	app.started = false
}

pub fn (mut app App) run() ! {
	app.init()!
	defer { app.fini() }
	$if vtk_snapshot ? {
		if app.running { app.print_snapshot() }
	} $else {
		for app.running { app.advance(-1) }
	}
}

fn (mut app App) print_snapshot() {
	app.redraw()
	println(app.snapshot())
	app.running = false
}

// step releases the terminal when the loop stops. Call fini to dispose of the app.
// Headless callers can dispatch events themselves and inspect the screen.
pub fn (mut app App) step(timeout_ms int) bool {
	if app.advance(max(0, timeout_ms)) { return true }
	app.driver.stop()
	return false
}

fn (mut app App) advance(timeout_ms int) bool {
	if !app.running { return false }
	app.update_sources()
	wait := app.wait_time(timeout_ms)
	if app.driver.active {
		app.sync_mouse_motion()
		bytes := if app.driver.eof { '' } else { app.driver.read(wait, app.terminals) }
		if app.driver.eof {
			app.running = false
			return false
		}
		if app.driver.resumed {
			app.driver.resumed = false
			app.input = Input{}
			app.events.clear()
			app.event_index = 0
			app.dispatch(Event{kind: .focus_out})
			app.terminal_focused = true
			app.screen.invalidate()
			app.next_frame = 0
			app.dirty = true
			app.sync_mouse_motion()
		}
		if app.driver.resize_pending() {
			width, height := app.driver.size()
			if width != app.width || height != app.height {
				app.dispatch(Event{kind: .resize, width: width, height: height})
			}
		}
		if bytes != '' || app.input.buffer == '\x1b' {
			app.events << app.input.feed(bytes)
		}
		if app.driver.interrupted {
			// An OS interrupt is independent of a partially received escape or paste.
			app.driver.interrupted = false
			app.events << Event{key: `c`, ctrl: true}
		}
		// Process the queue by index instead of copying it on every event.
		// A callback may enter a modal loop, which can consume the remaining events.
		for app.event_index < app.events.len && app.running {
			e := app.events[app.event_index]
			app.events[app.event_index] = Event{}
			app.event_index++
			app.dispatch(e)
		}
		app.event_index = 0
		app.events.clear()
	} else if wait > 0 {
		time.sleep(wait * time.millisecond)
	}
	app.update_sources()
	app.tick()
	app.update_sources()
	app.sync_keyboard_focus()
	if !app.driver.active || app.driver.terminals_ready {
		// Retain the list if an exit callback rebuilds app.terminals in a nested step.
		terminals := app.terminals
		for i in 0 .. terminals.len {
			mut control := terminals[i]
			app.pump_terminal(mut control)
		}
	}
	if app.windows.any(it.closed) {
		for mut w in app.windows.filter(it.closed) { app.dispose_ctl(mut w) }
	}
	app.update_sources()
	for mut editor in app.editors { editor.sync_edit_view() }
	if !app.keep_running_without_windows && app.launchers.len == 0 && !app.windows.any(!it.closed) { app.running = false }
	if !app.running && app.driver.active { return false }
	if app.needs_frame() && (!app.driver.active || (!app.driver.output_busy() && time.ticks() >= app.next_frame)) {
		if app.dirty || app.damage.count > 0 { app.repaint() }
		app.cursor_dirty = false
		if app.driver.active {
			app.driver.output(app.screen.present(app.rendering), discard_on_stop: true)
			if app.rendering.slow_terminal { app.next_frame = time.ticks() + 80 }
		}
	}
	return app.running
}

pub fn (mut app App) layout() {
	area := app.work_area()
	app.clamp_bar_offset()
	app.reflow_tiles(app.active_desktop)
	for mut w in app.windows {
		if w.closed { continue }
		app.keep_window_reachable(mut w, area)
		if !app.paints_window(w) { continue }
		w.fit_settings_tabs()
		w.measure()
		w.layout(w.rect())
	}
	if app.popups.len > 0 { app.layout_popups() }
	app.dirty = true
}

// redraw synchronously recomputes geometry and the whole screen snapshot.
pub fn (mut app App) redraw() {
	app.dirty = true
	app.repaint()
}

fn (mut app App) repaint() {
	app.screen.resize(app.width, app.height)
	app.screen.ascii = app.theme.ascii || app.rendering.slow_terminal
	size := Rect{0, 0, app.width, app.height}
	damage := app.damage
	app.damage.count = 0
	if app.dirty {
		app.screen.cursor_x, app.screen.cursor_y = -1, -1
		app.layout()
		app.dirty = false
		app.layout_notices()
		app.update_hover()
		app.paint_band(size)
	} else {
		for i in 0 .. damage.count { app.paint_band(damage.bands[i]) }
	}
}

fn (mut app App) paint_band(band Rect) {
	app.screen.restore_clip(Rect{0, 0, app.width, app.height})
	app.screen.paint_y, app.screen.paint_end = band.y, band.y + band.h
	defer { app.screen.paint_y, app.screen.paint_end = 0, app.height }
	area := app.display_area()
	app.background.draw(mut app.screen, area, app.theme.desk_fg, app.theme.desk_bg, `▒`)
	workspace_clip := app.screen.set_clip(area)
	if paint := app.desktop_surface.paint {
		if desktop := app.desktop_area() { paint(mut app, mut app.screen, desktop) }
	}
	for i, mut w in app.windows {
		if !app.paints_window(w) { continue }
		if app.window_shadow {
			for y in max(band.y, max(area.y, w.y + 1)) .. min(band.y + band.h, min(area.y + area.h, w.y + w.h + 1)) {
				for x in max(area.x, w.x + 2) .. min(area.x + area.w, w.x + w.w + 2) {
					at := y * app.width + x
					app.screen.cells[at].fg = gray
					app.screen.cells[at].bg = black
				}
			}
		}
		visible := w.rect().intersection(area).intersection(band)
		if visible.h > 0 && visible.w > 0 && !app.covered_by_window(i + 1, visible) {
			app.draw_ctl(mut w)
		}
	}
	app.screen.restore_clip(workspace_clip)
	app.draw_notices()
	if band.contains(0, app.bar_y()) {
		app.draw_bar()
		status := app.manage_status()
		if status != '' {
			app.screen.fill(Rect{0, app.bar_y(), app.width, 1}, ` `, app.theme.bar_fg, app.theme.bar_bg)
			app.screen.text(0, app.bar_y(), status, app.theme.bar_fg, app.theme.bar_bg, 0)
		}
	}
	app.draw_popups()
	app.draw_tooltip()
	if paint := app.overlay { paint(mut app, mut app.screen) }
	// A cursor is valid only if its cell remains visible in the top window.
	if !area.contains(app.screen.cursor_x, app.screen.cursor_y) || app.popups.len > 0 || app.manage_mode != .off
		|| (app.focus != none && !same_ctl(app.focus.owner_window(), app.window_at(app.screen.cursor_x, app.screen.cursor_y))) {
		app.screen.cursor_x = -1
	}
	app.draw_mouse_cursor()
}

pub fn (mut app App) dispatch(e Event) {
	if e.kind == .keyboard_flags {
		app.keyboard_flags = e.key
		return
	}
	if e.kind == .pointer_shape {
		app.driver.pointer.reply(e.text, time.ticks())
		app.sync_mouse_pointer()
		return
	}
	if e.kind != .mouse {
		app.title_click = none
		app.clear_wheel()
	}
	if e.kind in [.focus_in, .focus_out] {
		app.terminal_focused = e.kind == .focus_in
		if e.kind == .focus_out {
			app.set_manage_mode(.off)
			app.clear_mouse()
			if c := app.drag {
				if app.overlay != none {
					app.invalidate_area(Rect{0, 0, app.width, app.height})
				} else if c.mouse_capture {
					c.invalidate_paint()
				}
			}
			app.drag = none
			app.scroll_drag = none
		}
		app.sync_mouse_pointer()
		app.sync_keyboard_focus()
		return
	}
	if e.kind == .resize {
		app.cancel_desktop_drag()
		app.release_virtual_pointer()
		app.end_tile_edit(false)
		if app.placement != none { app.placement_key(Event{ key: int(Key.escape) }) }
		old_area := app.work_area()
		app.width = max(1, e.width)
		app.height = max(1, e.height)
		app.drag = none
		app.scroll_drag = none
		app.resize_windows(old_area)
		app.screen.resize(app.width, app.height)
		if app.popups.len > 0 {
			app.layout()
		} else {
			app.clamp_bar_offset()
		}
		if app.manage_mode == .pointer { app.virtual_mouse(.none, false, true, 0, 0) }
		app.sync_mouse_pointer()
		app.dirty = true
		return
	}
	app.enforce_modal_input()
	if app.desktop_drag != none && e.kind == .key && e.key == int(Key.escape) && e.key_action != .release {
		app.cancel_desktop_drag()
		return
	}
	if e.kind == .mouse {
		app.release_virtual_pointer()
		if app.drag == none && e.pressed && !e.motion { app.end_tile_edit(false) }
		app.dispatch_mouse(e)
		return
	}
	if e.kind == .paste {
		if app.manage_mode != .off { return }
		if mut c := app.focus {
			if app.stop_after_keyfn(mut c, e) { return }
			if c.kind == .terminal {
				c.terminal_paste(e.text)
			} else if mut draft := c.table.draft {
				draft.replace_selection(e.text)
				c.invalidate_paint()
			} else if c.kind == .table && c.table.pasteable {
				c.table_paste(e.text) or { app.notify(err.msg(), 3000) }
			} else if c.kind in [.entry, .multiline, .markdown] {
				c.replace_selection(e.text)
			}
		}
		return
	}
	if app.window_shortcut(e) { return }
	if app.manage_key(e) { return }
	if mut c := app.sync_keyboard_focus() {
		if !same_ctl(app.keyboard_target, c) || !same_ctl(app.keyboard_recipient(), c) { return }
		if f := c.keyboardfn {
			owner, focus := c.owner_window(), app.focus
			if f(mut c, e, mut app) {
				app.dirty = true
				return
			}
			if !same_ctl(app.keyboard_recipient(), c) || !same_ctl(c.owner_window(), owner)
				|| !same_ctl(app.focus, focus) { return }
		}
		if e.key_action == .release {
			if mut term := c.term { term.key(e) }
		}
	}
	if e.key_action == .release { return }
	if app.placement != none {
		app.placement_key(e)
		return
	}
	key := lower_key(e.key)
	window := app.input_window()
	ctrl_only := e.ctrl && !e.alt && !e.shift
	ctrl_start := ctrl_only && key == `s`
	if app.desktop && ((ctrl_only && key in [int(Key.escape), int(Key.f10)])
		|| (ctrl_start && app.popups.len > 0)) {
		app.app_menu(0, app.bar_y())
		return
	}
	if (e.ctrl || e.alt) && app.popups.len == 0 {
		if mut w := window {
			if app.terminal_window_key(mut w, e) { return }
		}
	}
	// Ctrl-W belongs to a focused terminal; elsewhere it opens the window menu.
	if ctrl_only && key == `w` && !(app.focus != none && app.focus.kind == .terminal) {
		if mut w := window {
			app.window_menu(mut w, w.x + 1, w.y + 1)
			return
		}
	}
	if app.popups.len > 0 {
		app.popup_key(e)
		return
	}
	if e.ctrl && lower_key(e.key) == `c` {
		if mut c := app.focus {
			if c.kind == .terminal {
				c.terminal_key(e)
				return
			}
			if c.kind == .canvas && c.visible() {
				if app.stop_after_keyfn(mut c, e) { return }
			}
		}
		match app.ctrl_c {
			.quit { app.quit() }
			.ignore {}
			.copy { app.copy_focus() }
			.callback {
				if !app.ctrl_c_active {
					app.ctrl_c_active = true
					if f := app.ctrl_c_handler { f(mut app) }
					app.ctrl_c_active = false
				}
			}
		}
		return
	}
	if mut w := window {
		mut move, mut resize := app.move_key.matches(e), app.resize_key.matches(e)
		if !move && !resize && e.ctrl != e.alt && !e.shift
			&& key in [default_move_key.key, default_resize_key.key] {
			// Keep the old Alt defaults working, including in saved settings.
			alternate := Event{ ...e, ctrl: e.alt, alt: e.ctrl }
			move = key == default_move_key.key && app.move_key.matches(alternate)
			resize = key == default_resize_key.key && app.resize_key.matches(alternate)
		}
		if move || resize {
			app.begin_placement(mut w, !move)
			return
		}
		if ctrl_only && key >= `1` && key <= `9` && app.tab_shortcut(w, key - int(`1`)) { return }
	}
	terminal_has_focus := app.focus != none && app.focus.kind == .terminal
	if app.desktop && ((e.alt && key in [int(`a`), int(`s`), int(Key.f10)])
		|| (ctrl_only && key == `o` && terminal_has_focus)) {
		app.app_menu(0, app.bar_y())
		return
	}
	if e.key == int(Key.tab) && (!terminal_has_focus || e.shift) {
		if mut focus := app.focus {
			if app.stop_after_keyfn(mut focus, e) { return }
		}
		if app.focus != none && app.focus.kind == .table && app.focus.table_key(e, mut app) { return }
		app.focus_next(e.shift)
		return
	}
	if (e.key == int(Key.f10) || (e.alt && e.key == `m`)) && window != none {
		w := window
		for menu in w.kids {
			if !w.is_fullscreen() && menu.kind == .menu && menu.visible() {
				app.open_menu(menu, menu.x, menu.y + 1)
				return
			}
		}
	}
	if mut c := app.focus {
		if c.visible() {
			if app.stop_after_keyfn(mut c, e) { return }
			if app.widget_key(mut c, e) {
				if c.kind == .terminal { return }
				if c.kind in [.entry, .multiline, .markdown, .table] {
					c.invalidate_paint()
				} else {
					app.dirty = true
				}
				return
			}
		}
	}
	if mut w := window {
		if app.stop_after_keyfn(mut w, e) { return }
		if e.key == int(Key.escape) && w.dismissable {
			app.close(mut w)
		} else if e.key == int(Key.enter) && w.default_button != none {
			w.default_button.fire()
		}
	}
	if app.desktop && (ctrl_start || (ctrl_only && key == `o`)) {
		app.app_menu(0, app.bar_y())
	}
}

// A callback may transfer its target, change focus, or start a new input mode.
fn (mut app App) stop_after_keyfn(mut c Ctl, e Event) bool {
	callback := c.keyfn or { return false }
	c.sync_edit_view()
	window, focus := c.owner_window(), app.focus
	popup := app.popups.len
	placement := app.placement
	if callback(mut c, e, mut app) {
		if e.kind == .paste { app.dirty = true }
		return true
	}
	if !app.accepts_input_from(c, window) || !same_ctl(app.focus, focus)
		|| app.popups.len != popup || !same_ctl(app.placement, placement) { return true }
	return c.kind == .window && !same_ctl(app.input_window(), c)
}

fn (app &App) accepts_input_from(c &Ctl, window ?&Ctl) bool {
	return same_app(c.root().app, app) && same_ctl(c.owner_window(), window)
		&& c.visible() && app.blocker(window) == none
}

fn (mut app App) widget_key(mut c Ctl, event Event) bool {
	e := if (app.vim_mode || c.vim.enabled) && c.table.draft == none && !event.ctrl && !event.alt
		&& c.kind in [.radio, .tabs, .table, .tree] && event.key in [int(`j`), int(`k`)] {
		Event{ ...event, key: if event.key == `j` { int(Key.down) } else { int(Key.up) } }
	} else {
		event
	}
	match c.kind {
		.terminal {
			c.terminal_key(e)
			return true
		}
		.date_picker { return c.date_picker_key(e, mut app) }
		.entry, .multiline, .markdown { return c.editor_key(e, mut app) }
		.button, .toolbutton {
			if e.key in [int(Key.enter), int(Key.space)] {
				c.fire()
				return true
			}
		}
		.checkbox, .switch {
			if e.key in [int(Key.enter), int(Key.space)] {
				c.set_value(int(c.value == 0))
				return true
			}
		}
		.slider, .spin {
			step := if c.kind == .spin { 1 } else { max(1, (c.high - c.low) / 20) }
			if e.key in [int(Key.left), int(Key.down)] {
				c.set_value(c.value - step)
				return true
			}
			if e.key in [int(Key.right), int(Key.up)] {
				c.set_value(c.value + step)
				return true
			}
			if e.key == int(Key.home) {
				c.set_value(c.low)
				return true
			}
			if e.key == int(Key.end) {
				c.set_value(c.high)
				return true
			}
		}
		.combo {
			if e.key in [int(Key.enter), int(Key.space), int(Key.down)] {
				app.open_menu(&c, c.x, c.y + 1)
				return true
			}
		}
		.table { return c.table_key(e, mut app) }
		.radio, .tabs {
			if c.kind == .tabs && e.key == `+` && !e.ctrl && !e.alt {
				if add := c.tab_add { add(mut c, mut app); return true }
			}
			count := c.kids.len
			if count == 0 { return false }
			if c.kind == .tabs && c.tab_style == .combo
				&& e.key in [int(Key.enter), int(Key.space), int(Key.down)] {
				app.open_menu(&c, c.x, c.y + 1)
				return true
			}
			step := if e.key == int(Key.page_up) {
				-max(1, c.h - 2)
			} else if e.key == int(Key.page_down) {
				max(1, c.h - 2)
			} else if e.key in [int(Key.left), int(Key.up)] {
				-1
			} else if e.key in [int(Key.right), int(Key.down)] {
				1
			} else {
				0
			}
			if step != 0 || e.key in [int(Key.home), int(Key.end)] {
				index := clamp(if e.key == int(Key.home) {
					0
				} else if e.key == int(Key.end) {
					count - 1
				} else {
					c.value + step
				}, 0, count - 1)
				c.scroll_hold = false
				c.set_value(index)
				return true
			}
			if e.key == int(Key.enter) {
				if f := c.submit {
					f(mut c, mut app)
					return true
				}
			}
		}
		.tree {
			rows := c.tree_rows()
			if rows.len == 0 { return false }
			mut at := 0
			for i, row in rows {
				if same_ctl(c.selected_node, row.node) {
					at = i
					break
				}
			}
			if e.key in [int(Key.up), int(Key.down), int(Key.home), int(Key.end), int(Key.page_up),
				int(Key.page_down)] {
				at = clamp(match e.key {
					int(Key.home) { 0 }
					int(Key.end) { rows.len - 1 }
					int(Key.page_up) { at - max(1, c.h - 2) }
					int(Key.page_down) { at + max(1, c.h - 2) }
					int(Key.up) { at - 1 }
					else { at + 1 }
				}, 0, rows.len - 1)
				c.selected_node = rows[at].node
				c.scroll_hold = false
				c.fire()
				return true
			}
			if e.key in [int(Key.left), int(Key.right), int(Key.enter)] && c.selected_node != none {
				if e.key == int(Key.enter) {
					if f := c.submit {
						f(mut c, mut app)
						return true
					}
				}
				c.selected_node.expanded = if e.key == int(Key.enter) {
					!c.selected_node.expanded
				} else { e.key == int(Key.right) }
				c.fire()
				return true
			}
		}
		else {}
	}
	return false
}

pub fn (mut app App) scroll_ctl(mut c Ctl, rows int) bool {
	if !app.can_access(&c) { return false }
	if f := c.scrollfn {
		if f(mut c, rows, mut app) {
			app.dirty = true
			return true
		}
	}
	if c.kind !in [.canvas, .scroll, .table, .tree, .multiline, .markdown, .terminal]
		|| (c.kind == .scroll && c.kids.len == 0) {
		return false
	}
	total, viewport := c.scroll_dimensions()
	if c.kind == .terminal && total <= viewport { return false }
	if c.kind == .canvas && (viewport == 0 || total <= viewport) { return false }
	return c.scroll_rows(rows, total, viewport)
}

fn (mut app App) scrollbar_mouse(mut c Ctl, e Event) bool {
	if !c.scrollbar || e.x != c.x + c.w - 1 { return false }
	total, view := c.scroll_dimensions()
	if view <= 0 { return false }
	inset := match c.kind {
		.table { 1 + c.table_frozen_height() }
		.markdown { int(c.md.ruler_top) }
		else { 0 }
	}
	over_track := c.scrollbar_track(total, view, inset).contains(e.x, e.y)
	if !over_track { return c.kind != .canvas }
	if e.pressed && !e.motion && e.button == .left {
		app.scroll_drag = c
		app.scroll_drag_y, app.scroll_drag_last_y = e.y, e.y
		app.scroll_drag_top = c.scroll_position()
		app.scroll_total, app.scroll_view = total, view
	} else if e.button in [.wheel_up, .wheel_down] {
		app.scroll_ctl(mut c, app.wheel_delta(e))
	}
	return true
}

fn (mut app App) mouse(e Event) {
	if drag := app.desktop_drag {
		if e.button in [.left, .none] {
			if !e.pressed && !e.motion { app.desktop_drag = none }
			drag(e, mut app)
		}
		return
	}
	context_click := e.is_context_click()
	passive := e.motion && !e.pressed && e.button == .none && app.drag == none
		&& app.scroll_drag == none
	if e.button.is_wheel() {
		if !e.pressed || e.motion { return }
		// Wheel reports are not left-button drag/motion events. Retain capture
		// and selection while scrolling text; leave a dragged thumb stationary.
		if app.scroll_drag != none { return }
		if mut target := app.drag {
			if target.kind == .terminal {
				if mut term := target.term { term.mouse(e, e.x - target.x, e.y - target.y) }
				return
			}
			if target.kind in [.entry, .multiline, .markdown] && e.button in [.wheel_up, .wheel_down]
				&& !app.repeats_wheel(e, target.owner_window()) {
				app.scroll_ctl(mut target, app.wheel_delta(e))
			}
			return
		}
	} else if e.pressed && !e.motion {
		app.clear_wheel()
	}
	now := app.now()
	last_title := app.title_click
	double_title_click := e.pressed && !e.motion && e.button == .left && !context_click && last_title != none
		&& e.x == app.title_click_x && e.y == app.title_click_y && now - app.title_click_at < 400
	if (e.pressed && !e.motion) || (e.button == .left && (e.x != app.title_click_x || e.y != app.title_click_y)) {
		app.title_click = none
	}
	if double_title_click && last_title != none && same_ctl(app.placement, last_title) && !app.placement_resize
		&& last_title.controls & window_maximize != 0 {
		app.placement = none
	}
	if mut w := app.placement {
		if e.pressed && e.button == .left && !e.motion {
			if app.placement_resize {
				app.resize_window(mut w, e.x - w.x + 1, e.y - w.y + 1, false, false)
			} else {
				app.move(mut w, e.x - app.drag_x, e.y)
			}
			app.placement = none
			app.dirty = true
		}
		return
	}
	if mut c := app.scroll_drag {
		if e.button !in [.left, .none] { return }
		if !e.pressed {
			app.scroll_drag = none
			return
		}
		if !e.motion || e.button != .left { return }
		if c.kind == .popup {
			app.drag_popup_scrollbar(c, e.y)
			return
		}
		if e.y == app.scroll_drag_last_y { return }
		app.scroll_drag_last_y = e.y
		total, view := if c.kind in [.canvas, .terminal] { c.scroll_dimensions() } else { app.scroll_total, app.scroll_view }
		if total <= view { return }
		track := c.scrollbar_track(total, view, 0)
		if track.h == 0 { return }
		limit := total - view
		// Keep the anchor at the live end when terminal history grows during a drag.
		start_top := if app.scroll_drag_top == app.scroll_total - app.scroll_view {
			limit
		} else {
			clamp(app.scroll_drag_top, 0, limit)
		}
		delta := e.y - app.scroll_drag_y
		thumb, start := scrollbar_thumb(total, view, start_top, track.h)
		top := if delta == 0 {
			start_top
		} else {
			scrollbar_top(start + delta, max(1, track.h - thumb), limit)
		}
		rows := top - c.scroll_position()
		if rows != 0 { c.scroll_rows(rows, total, view) }
		return
	}
	if mut c := app.drag {
		if c.kind == .terminal {
			mut term := c.term or { return }
			if e.button != term.mouse_button && e.button != .none { return }
			event := if e.button == .none && !e.motion { Event{ ...e, button: term.mouse_button } } else { e }
			term.mouse(event, e.x - c.x, e.y - c.y)
			if !e.pressed && !e.motion { app.drag = none }
			return
		}
		if c.kind == .table {
			c.table_drag(e, mut app)
			c.invalidate_paint()
			return
		}
		if c.kind == .split {
			if e.button == .none && !e.pressed { app.drag = none; return }
			if e.button != .left { return }
			if !e.pressed { app.drag = none }
			if !c.resizable || app.popups.len > 0 || c.split_divider().w == 0 {
				app.drag = none
				return
			}
			c.resize_split(e)
			return
		}
		if c.kind == .tabpage {
			if e.button != .left && (e.button != .none || e.pressed) { return }
			if !e.pressed { app.drag = none }
			mut strip := c.parent or {
				app.drag = none
				return
			}
			headers := strip.tab_strip_rect()
			app.invalidate_area(headers)
			if e.button == .none { return }
			if !strip.reorderable || strip.kind != .tabs || headers.h == 0
				|| strip.kids.index(c) != strip.value || app.popups.len > 0 {
				app.drag = none
				return
			}
			if e.x != app.tab_drag_last_x || e.y != app.tab_drag_last_y {
				app.tab_drag_last_x, app.tab_drag_last_y = e.x, e.y
				strip.drag_tab(c, e)
			}
			return
		}
		if c.mouse_capture {
			if f := c.mousefn { f(mut c, e, mut app) }
			if !e.pressed { app.drag = none }
			c.invalidate_paint()
			return
		}
		if !e.pressed {
			if c.kind == .window && c.tile_restore != none { app.end_tile_edit(true) }
			app.drag = none
			return
		}
		if c.kind in [.entry, .multiline, .markdown] {
			c.editor_mouse(e, mut app)
			return
		}
		if c.kind == .slider {
			c.slider_mouse(e)
			return
		}
		if e.motion {
			dx, dy := e.x - app.drag_x, e.y - app.drag_y
			if c.tile_restore != none {
				app.drag_x, app.drag_y = e.x, e.y
				app.adjust_tile_divider(dx, dy)
				return
			}
			if c.maximized && dx == 0 && dy == 0 { return }
			if app.drag_mode == 0 {
				app.move(mut c, app.drag_start.x + dx, app.drag_start.y + dy)
				return
			}
			old := c.rect()
			mut width, mut height := c.w, c.h
			if app.drag_mode & 16 == 0 {
				width = app.drag_start.w + if app.drag_mode & 1 != 0 { -dx } else { dx }
			}
			if app.drag_mode & 8 == 0 {
				height = app.drag_start.h + if app.drag_mode & 2 != 0 { -dy } else { dy }
			}
			was_maximized := c.maximized
			c.maximized = false
			app.resize_window(mut c, width, height, app.drag_mode & 1 != 0, app.drag_mode & 2 != 0)
			if was_maximized && c.rect() == app.drag_start { c.maximized = true }
			app.window_geometry_changed(mut c, old)
		}
		return
	}
	if app.popups.len > 0 {
		if !context_click || app.popups.any(it.rect().contains(e.x, e.y)) {
			app.popup_mouse(e)
			return
		}
		start_open := app.app_popup != none && app.bar_start_at(e.x, e.y)
		app.close_popups()
		if start_open { return }
	}
	if app.bar_mouse(e) { return }
	for mut n in app.notices {
		if n.closed { continue }
		if n.rect.contains(e.x, e.y) {
			if e.pressed && e.button == .left && !context_click && e.x >= n.rect.x + n.rect.w - 4 && app.blocker(none) == none { n.closed = true }
			return
		}
	}
	mut w := app.window_at(e.x, e.y) or {
		if app.blocker(none) == none && app.desktop_area() != none {
			if mouse := app.desktop_surface.mouse {
				if mouse(e, mut app) {
					if e.pressed && !e.motion && e.button == .left && !context_click {
						app.desktop_drag = app.desktop_surface.drag
					}
					return
				}
			}
		}
		if context_click && app.blocker(none) == none { app.app_menu(e.x, e.y) }
		return
	}
	if mut blocked := app.blocker(w) {
		if e.pressed && !e.motion { app.raise(mut blocked) }
		return
	}
	if e.pressed && !e.motion && !same_ctl(app.input_window(), w) { app.raise(mut w) }
	if w.on_frame(e.x, e.y) {
		if context_click {
			if !app.control_context_menu(mut w, e) && w.controls & window_menu != 0 {
				app.window_menu(mut w, e.x, e.y)
			}
			return
		}
		if e.button != .left || !e.pressed || e.motion { return }
		if e.y == w.y {
			title := app.window_title_layout(w)
			if title_button_rect(title.close, w.y).contains(e.x, e.y) {
				app.close(mut w)
				return
			}
			if title_button_rect(title.maximize, w.y).contains(e.x, e.y) {
				if w.maximized { app.restore(mut w) } else { app.maximize(mut w) }
				return
			}
			if title_button_rect(title.minimize, w.y).contains(e.x, e.y) {
				app.minimize(mut w)
				return
			}
			if title_button_rect(title.menu, w.y).contains(e.x, e.y) {
				app.window_menu(mut w, title.menu - 1, w.y + 1)
				return
			}
			if w.controls & window_maximize != 0 {
				if double_title_click && same_ctl(last_title, w) {
					if w.maximized { app.restore(mut w) } else { app.maximize(mut w) }
					return
				}
				app.title_click = w
				app.title_click_at = now
				app.title_click_x = e.x
				app.title_click_y = e.y
			}
		}
		app.drag_start = w.rect()
		app.drag_x = e.x
		app.drag_y = e.y
		app.drag_mode = if e.y == w.y && e.x > w.x && e.x < w.x + w.w - 1 {
			0
		} else {
			4 | int(e.x == w.x) | (int(e.y == w.y) << 1)
		}
		if w.maximized && app.drag_mode == 0 { return }
		if w.tile_restore != none {
			if w.maximized { return }
			side := if e.x == w.x { TileSide.left } else if e.x == w.x + w.w - 1 { TileSide.right }
				else if e.y == w.y { TileSide.top } else { TileSide.bottom }
			mut divider := app.tile_divider(w, side)
			if divider == none && !w.has_window_border() && side in [.left, .right] {
				divider = app.tile_divider(w, if e.y == w.y { .top } else { .bottom })
			}
			if target := divider {
				app.begin_tile_edit(target)
				app.drag = w
			}
			return
		}
		if app.drag_mode != 0 {
			if e.x > w.x && e.x < w.x + w.w - 1 {
				app.drag_mode |= 16
			} else if e.y > w.y && e.y < w.y + w.h - 1 {
				app.drag_mode |= 8
			}
		}
		if app.touch_titles && app.drag_mode == 0 {
			app.begin_placement(mut w, false)
			app.drag_x = e.x - w.x
		} else {
			app.drag = w
		}
		return
	}
	mut c := w.menu_at(e.x, e.y) or { w.hit_inside(e.x, e.y) }
	if !c.visible() { return }
	if c.kind == .menu {
		if e.pressed && !e.motion { app.open_menu(c, c.x, c.y + 1) }
		return
	}
	if c.kind == .terminal && c.term != none && c.term.mouse_mode != 0 && c.term.view_offset == 0
		&& c.terminal_rect().contains(e.x, e.y) && !(e.shift && e.button.is_wheel() && c.term.history_size() > 0) {
		mut term := c.term or { return }
		if e.pressed && !e.motion && e.button == .left { app.set_focus(c) }
		term.mouse(e, e.x - c.x, e.y - c.y)
		if e.pressed && !e.motion && !e.button.is_wheel() && e.button != .none && term.mouse_mode != 9 {
			term.mouse_button = e.button
			app.drag = c
		}
		return
	}
	if e.button.is_wheel() && app.repeats_wheel(e, w) { return }
	if context_click && app.control_context_menu(mut c, e) { return }
	if c.kind == .canvas && app.scrollbar_mouse(mut c, e) { return }
	if f := c.mousefn {
		c.sync_edit_view()
		handled := f(mut c, e, mut app)
		eligible := app.accepts_input_from(c, w) && app.popups.len == 0 && app.placement == none
		if handled {
			// Handled callbacks can mutate public fields and other controls.
			if eligible && c.mouse_capture && e.pressed && !e.motion && e.button == .left { app.drag = c }
			app.dirty = true
		}
		if handled || !eligible { return }
	}
	if context_click {
		if c.kind in [.entry, .multiline, .markdown] && app.editor_context_menu(mut c, e) { return }
		if c.kind == .terminal && app.terminal_context_menu(mut c, e) { return }
	}
	if passive { return }
	if !e.button.is_wheel() && !c.content_rect().contains(e.x, e.y)
		&& c.kind !in [.button, .toolbutton, .checkbox, .switch] {
		if e.button == .left && e.pressed && !e.motion { app.set_focus(c) }
		return
	}
	if c.kind == .table && c.table_mouse(e, mut app) { return }
	if e.button.is_wheel() {
		// Horizontal trackpad noise must never reverse a vertical scroll.
		if e.button in [.wheel_left, .wheel_right] { return }
		rows := app.wheel_delta(e)
		mut p := c
		for {
			if app.scroll_ctl(mut p, rows) { return }
			p = p.parent or { break }
		}
		return
	}
	if e.button != .left || !e.pressed || e.motion { return }
	if c.kind == .tabs && c.click_tab_scroll_arrow(e.x, e.y) { return }
	app.set_focus(c)
	if c.kind != .canvas && app.scrollbar_mouse(mut c, e) { return }
	match c.kind {
		.split {
			if c.resizable && c.split_divider().contains(e.x, e.y) { app.drag = c }
		}
		.date_picker { c.date_picker_mouse(e) }
		.button, .toolbutton { c.fire() }
		.checkbox, .switch {
			c.set_value(int(c.value == 0))
		}
		.entry, .multiline, .markdown {
			c.editor_mouse(e, mut app)
			app.drag = c
		}
		.slider {
			c.slider_mouse(e)
			app.drag = c
		}
		.spin { c.set_value(c.value + if e.x < c.x + c.w / 2 { -1 } else { 1 }) }
		.combo { app.open_menu(c, c.x, c.y + 1) }
		.radio { c.set_value(clamp(e.y - c.y, 0, c.kids.len - 1)) }
		.tabs {
			if add := c.tab_add {
				if c.tab_add_rect().contains(e.x, e.y) { add(mut c, mut app); return }
			}
			headers := c.tab_viewport()
			if !headers.contains(e.x, e.y) { return }
			if c.tab_style == .combo {
				app.open_menu(c, headers.x, headers.y + 1)
				return
			}
			for i, page in c.kids {
				if c.tab_header_visible(page, headers) && e.x >= page.tab_x && e.x < page.tab_x + page.tab_w {
					c.select_tab(i)
					if c.reorderable {
						app.drag = page
						app.drag_start = Rect{page.tab_x, headers.y, page.tab_w, headers.h}
						app.drag_x = e.x
						app.drag_y = e.y
						app.tab_drag_last_x, app.tab_drag_last_y = e.x, e.y
					}
					c.fire()
					break
				}
			}
		}
		.tree {
			if line := c.tree_line_at(e.y) {
				mut node := line.row.node
				c.selected_node = node
				node.expanded = !node.expanded
				c.scroll_hold = line.continued
				c.fire()
			}
		}
		else {}
	}
}

fn (mut app App) placement_key(e Event) {
	mut w := app.placement or { return }
	if e.key == int(Key.escape) {
		w.x = app.placement_start.x
		w.y = app.placement_start.y
		w.w = app.placement_start.w
		w.h = app.placement_start.h
		app.placement = none
		app.keep_window_reachable(mut w, app.work_area())
	} else if e.key == int(Key.enter) {
		app.placement = none
	} else {
		step := if e.shift { 5 } else { 1 }
		dx, dy := direction_step(e.key)
		if app.placement_resize {
			app.resize_window(mut w, w.w + dx * step, w.h + dy * step, false, false)
		} else {
			app.move(mut w, w.x + dx * step, w.y + dy * step)
		}
	}
	app.dirty = true
}

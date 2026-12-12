module vtk

import math { abs, max }
import time

// MouseCursor is a software pointer, independent of the editor's caret.
// glyph must occupy one terminal cell. ASCII themes use the usual fallback.
pub struct MouseCursor {
pub mut:
	enabled      bool
	hide_pointer bool = true
	glyph        rune = `█`
	fg           int  = bright_white
	bg           int  = black
	attr         int
	transparent  bool // Highlight the cell while keeping its glyph.
}

// set_mouse_cursor rejects zero-width, wide and control glyphs.
pub fn (mut app App) set_mouse_cursor(cursor MouseCursor) bool {
	if rune_width(cursor.glyph) != 1 { return false }
	app.mouse_cursor = cursor
	app.sync_mouse_motion()
	app.dirty = true
	return true
}

// set_mouse_motion enables movement reports without a button held. A visible
// software cursor also requests these reports, even when mouse_motion is false.
pub fn (mut app App) set_mouse_motion(enabled bool) {
	app.mouse_motion = enabled
	app.sync_mouse_motion()
}

// mouse_position returns zero-based cells, or (-1, -1) before the first report
// and after terminal focus is lost. Terminals do not report pointer exit.
pub fn (app &App) mouse_position() (int, int) { return app.mouse_x, app.mouse_y }

// hovered_ctl is the deepest eligible control under the pointer; events do not
// bubble to its parents. Keyboard focus and mouse capture are independent.
pub fn (app &App) hovered_ctl() ?&Ctl { return app.hover }

// mouse_capture_ctl returns the control that owns the current mouse drag.
pub fn (app &App) mouse_capture_ctl() ?&Ctl { return app.drag }

// has_mouse_capture reports whether the control owns the current mouse drag.
pub fn (c &Ctl) has_mouse_capture() bool {
	app := c.root().app or { return false }
	return same_ctl(app.drag, c)
}

fn (mut app App) sync_mouse_motion() {
	terminal_motion := app.terminals.any(it.term != none && !it.term.exited && it.term.mouse_mode == 1003 && it.is_drawable())
	app.driver.set_mouse_motion(app.manage_mode == .pointer || app.mouse_cursor.enabled || terminal_motion
		|| (app.mouse_motion && !app.rendering.slow_terminal))
	app.sync_mouse_pointer()
}

fn (mut d Driver) set_mouse_motion(enabled bool) {
	if !d.active || d.mouse_motion == enabled { return }
	d.mouse_motion = enabled
	d.output(if enabled { tty_mouse_drag_off + tty_mouse_all } else {
		tty_mouse_all_off + tty_mouse_drag
	}, discard_on_stop: true)
}

// hover_background shades a surface toward its foreground for hover feedback.
pub fn hover_background(bg int, fg int, hovered bool) int {
	if !hovered { return bg }
	return color_blend(color_as_rgb(bg), color_as_rgb(fg), 1, 6)
}

fn (app &App) pointer_in(rect Rect) bool { return rect.contains(app.mouse_x, app.mouse_y) }

fn (app &App) hovers(c &Ctl, rect Rect) bool {
	return c.hovered && app.pointer_in(rect) && app.pointer_in(app.screen.clip)
}

fn (app &App) hover_target() ?&Ctl {
	x, y := app.mouse_x, app.mouse_y
	if !Rect{0, 0, app.width, app.height}.contains(x, y) { return none }
	if app.popups.len > 0 {
		p := app.popups.last()
		if !p.rect().contains(x, y) { return none }
		owner := p.popup_owner or { return p }
		if owner.kind == .tabs { return p }
		_, item := p.popup_row_at(x, y) or { return p }
		return if owner.menu_choice(item) { item } else { none }
	}
	for n in app.notices {
		if !n.closed && n.rect.contains(x, y) { return none }
	}
	if y == app.bar_y() && (app.bar_height() > 0 || app.placement != none) {
		return none
	}
	w := app.window_at(x, y) or { return none }
	if !w.visible() || app.blocker(w) != none { return none }
	// The frame and menubar cover any children extending beyond the body.
	if w.on_frame(x, y) { return w }
	c := w.menu_at(x, y) or { w.hit_inside(x, y) }
	return if c.visible() { c } else { none }
}

fn (mut app App) move_pointer(x int, y int) {
	moved := x != app.mouse_x || y != app.mouse_y
	if moved { app.invalidate_pointer() }
	app.mouse_x, app.mouse_y = x, y
	app.update_hover()
	if moved { app.invalidate_pointer() }
}

// Repaint subregions that track position even within the same hovered control.
fn (mut app App) invalidate_pointer() {
	x, y := app.mouse_x, app.mouse_y
	cell := Rect{x, y, 1, 1}
	if app.mouse_cursor.enabled || app.manage_mode == .pointer || (y == app.bar_y() && app.bar_height() > 0) {
		app.invalidate_area(cell)
	}
	if c := app.hover {
		if c.tooltip != '' { app.invalidate_area(app.tooltip_row()) }
		match c.kind {
			.radio, .tree, .table, .date_picker { app.invalidate_area(cell) }
			.window { if y == c.y { app.invalidate_area(cell) } }
			.tabs {
				headers := c.tab_strip_rect()
				if headers.contains(x, y) { app.invalidate_area(headers) }
			}
			.entry { if app.pointer_in(c.content_rect()) { c.invalidate_paint() } }
			.split {
				divider := c.split_divider()
				if c.resizable && app.pointer_in(divider) { app.invalidate_area(divider) }
			}
			else {}
		}
	}
}

fn (mut app App) invalidate_hover(c &Ctl) {
	if c.tooltip != '' { app.invalidate_area(app.tooltip_row()) }
	match c.kind {
		.menu { if c.owner_window() != none { app.invalidate_area(c.rect()) } }
		.button, .toolbutton, .checkbox, .switch, .combo, .slider, .spin, .canvas {
			c.invalidate_paint()
		}
		else {}
	}
}

fn (mut app App) clear_hover() {
	mut old := app.hover or { return }
	app.hover = none
	old.hovered = false
	app.invalidate_hover(old)
	if f := old.mouse_leave {
		f(mut old, mut app)
		app.dirty = true
	}
}

fn (mut app App) clear_hover_within(c &Ctl) {
	if c.contains_ctl(app.hover) { app.clear_hover() }
}

const default_wheel_lines = 1
const wheel_burst = u64(10 * time.millisecond)

// wheel_delta returns the signed scroll distance for a mouse callback.
// Up and left are negative, down and right are positive.
pub fn (app &App) wheel_delta(e Event) int {
	if e.kind != .mouse || !e.pressed || e.motion { return 0 }
	lines := max(1, app.wheel_lines)
	return match e.button {
		.wheel_up, .wheel_left { -lines }
		.wheel_down, .wheel_right { lines }
		else { 0 }
	}
}

// Group matching host reports from the start of each short burst so a steady
// stream still scrolls. Keep the window stable as content moves under the
// pointer. A synthesized event represents its own wheel step.
fn (mut app App) repeats_wheel(e Event, window ?&Ctl) bool {
	if e.wheel_at == 0 { return false }
	last := app.last_wheel
	if last.wheel_at > 0 && e.wheel_at >= last.wheel_at && e.wheel_at - last.wheel_at < wheel_burst
		&& e.button == last.button && e.x == last.x && e.y == last.y
		&& e.shift == last.shift && e.alt == last.alt && e.ctrl == last.ctrl
		&& same_ctl(app.wheel_window, window) {
		return true
	}
	app.last_wheel, app.wheel_window = e, window
	return false
}

fn (mut app App) clear_wheel() {
	app.last_wheel = Event{}
	app.wheel_window = none
}

fn (mut app App) release_ctl(c &Ctl) {
	app.clear_hover_within(c)
	if same_ctl(app.active_window, c) { app.active_window = none }
	for i, saved in app.desktop_focus {
		if previous := saved {
			if c.contains_ctl(previous) { app.desktop_focus[i] = none }
		}
	}
	if c.contains_ctl(app.focus) { app.focus = none }
	if c.contains_ctl(app.drag) {
		app.drag = none
		app.virtual_button = .none
	}
	if c.contains_ctl(app.scroll_drag) {
		app.scroll_drag = none
		app.virtual_button = .none
	}
	if same_ctl(app.wheel_window, c) { app.clear_wheel() }
	if c.contains_ctl(app.placement) { app.placement = none }
	if c.contains_ctl(app.title_click) { app.title_click = none }
	if app.popups.any(c.contains_ctl(it.popup_owner) || c.contains_ctl(it.popup_context)) { app.close_popups() }
	if mut previous := app.keyboard_target {
		if c.contains_ctl(previous) {
			app.keyboard_target = none
			app.report_keyboard_focus(mut previous, false)
		}
	}
}

fn (mut app App) update_hover() {
	if app.updating_hover { return }
	app.updating_hover = true
	defer { app.updating_hover = false }
	if same_ctl(app.hover_target(), app.hover) { return }
	app.clear_hover()
	// A leave callback may close, hide, reparent or replace the next target.
	mut target := app.hover_target() or { return }
	app.hover = target
	target.hovered = true
	app.invalidate_hover(target)
	if f := target.mouse_enter {
		f(mut target, mut app)
		// Reconcile callback changes even if it performed a nested redraw.
		app.dirty = true
	}
}

fn (mut app App) clear_mouse() {
	app.cancel_desktop_drag()
	app.invalidate_pointer()
	app.mouse_x = -1
	app.mouse_y = -1
	app.clear_wheel()
	app.clear_hover()
}

fn (mut app App) draw_mouse_cursor() {
	c := app.mouse_cursor
	if !c.enabled && app.manage_mode != .pointer { return }
	x, y := app.mouse_x, app.mouse_y
	mut s := &app.screen
	if !c.transparent {
		glyph := if rune_width(c.glyph) == 1 { c.glyph } else { `█` }
		s.put(x, y, glyph, c.fg, c.bg, c.attr)
		return
	}
	if y < s.paint_y || y >= s.paint_end || x < 0 || x >= s.width { return }
	row := y * s.width
	// Terminals style wide glyphs as a unit, including their continuation cell.
	first := if s.cells[row + x].continuation { x - 1 } else { x }
	end := first + 1 + int(first + 1 < s.width && s.cells[row + first + 1].continuation)
	cell := s.cells[row + first]
	background := if cell.attr & reverse != 0 { cell.fg } else { cell.bg }
	brightness := color_brightness(background)
	mut fg, mut bg := c.bg, c.fg
	if abs(brightness - color_brightness(bg)) < abs(brightness - color_brightness(fg)) {
		fg, bg = bg, fg
	}
	for i in row + first .. row + end {
		s.cells[i].fg = fg
		s.cells[i].bg = bg
		s.cells[i].attr = cell.attr & ~reverse
	}
	s.mark(first, end, y)
}

fn color_brightness(color int) int {
	rgb := color_as_rgb(color)
	return 299 * (rgb >> 16) + 587 * ((rgb >> 8) & 255) + 114 * (rgb & 255)
}

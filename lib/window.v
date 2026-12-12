module vtk

import math { max, min }

const minimum_window_width = 16
const minimum_window_height = 3
const visible_window_title_columns = 5

pub enum TileSide {
	left
	right
	top
	bottom
}

pub enum WindowBorderStyle {
	double
	single
	none
	braille
	sides
}

@[params]
pub struct WindowOptions {
pub:
	// Windows with the same ID in this App form one application.
	application_id string
	floating       bool
}

// vml: {"tag":"Window","add":"add","defaults":{"title":"'VML'","width":"40","height":"12"}}
pub fn (mut app App) window(title string, width int, height int, options WindowOptions) &Ctl {
	offset := (app.windows.count(it.desktop_id == app.active_desktop && !it.closed) * 2) % 10
	app.next_window_order++
	mut w := &Ctl{ kind: .window, app: app, application_id: options.application_id, desktop_id: app.active_desktop, caption: title, x: 2 + offset, y: 1 + offset / 2, w: max(minimum_window_width, width), h: max(minimum_window_height, height), min_w: minimum_window_width, min_h: minimum_window_height, window_order: app.next_window_order }
	w.fit_window(app.work_area())
	previous := if !options.floating && app.tiling_enabled() { app.input_window() } else { none }
	app.windows << w
	if !options.floating { app.auto_tile(mut w, previous) }
	if mut modal := app.blocker(w) {
		if app.on_desktop(modal) { app.raise(mut modal) }
	} else {
		app.raise(mut w)
	}
	app.sources_dirty = true
	app.dirty = true
	return w
}

pub fn (app &App) top_window() ?&Ctl {
	for i := app.windows.len - 1; i >= 0; i-- {
		w := app.windows[i]
		if app.paints_window(w) { return w }
	}
	return none
}

// window_at returns the frontmost painted window at a cell in the workspace.
pub fn (app &App) window_at(x int, y int) ?&Ctl {
	if !app.display_area().contains(x, y) { return none }
	for i := app.windows.len - 1; i >= 0; i-- {
		w := app.windows[i]
		if app.paints_window(w) && w.rect().contains(x, y) { return w }
	}
	return none
}

fn (w &Ctl) has_window_border() bool {
	if app := w.app { return app.window_border != .none }
	return true
}

fn (w &Ctl) has_bottom_border() bool {
	if w.hide_bottom_border { return false }
	if app := w.app { return app.window_border !in [.none, .sides] }
	return true
}

fn (w &Ctl) on_frame(x int, y int) bool {
	if w.is_fullscreen() { return false }
	if y == w.y { return true }
	side := x == w.x || x == w.x + w.w - 1
	bottom := y == w.y + w.h - 1
	// With no border, only the corners take input away from the client area.
	return if w.has_window_border() { side || (bottom && w.has_bottom_border()) } else { side && bottom }
}

fn (app &App) input_window() ?&Ctl {
	if w := app.active_window {
		if app.paints_window(w) && app.accepts_window_input(w) { return w }
	}
	return app.front_input_window()
}

fn (app &App) front_input_window() ?&Ctl {
	for i := app.windows.len - 1; i >= 0; i-- {
		w := app.windows[i]
		if app.paints_window(w) && app.accepts_window_input(w) { return w }
	}
	return none
}

fn (app &App) accepts_window_input(w &Ctl) bool {
	return w.visible() && app.blocker(w) == none
}

fn (app &App) can_manage(w &Ctl) bool {
	return w.kind == .window && !w.destroyed && app.can_access(w)
}

pub fn (mut app App) raise(mut w Ctl) {
	if !app.can_manage(&w) { return }
	if w.app == none { w.app = app; w.desktop_id = app.active_desktop }
	if mut dialog := app.blocker(&w) {
		app.raise(mut dialog)
		return
	}
	if !app.on_desktop(&w) {
		if !app.switch_desktop(w.desktop_id) || !same_app(w.app, &app) || w.closed { return }
	}
	if w.window_order == 0 {
		app.next_window_order++
		w.window_order = app.next_window_order
	}
	previous := app.windows.index(&w)
	if previous >= 0 { app.windows.delete(previous) }
	was_minimized := w.minimized
	w.minimized = false
	mut at := app.windows.len
	if !w.always_on_top && !w.is_fullscreen() {
		for i := app.windows.len - 1; i >= 0; i-- {
			window := app.windows[i]
			// A modal must stay above the windows it blocks, even when they are pinned.
			if w.desktop_id == window.desktop_id && w.blocks(window) { break }
			if window.always_on_top { at = i }
		}
	}
	app.windows.insert(at, &w)
	app.active_window = &w
	if w.tile_restore != none {
		app.tiles[w.desktop_id - 1].front = &w
		if was_minimized || app.tiles[w.desktop_id - 1].fallback { app.reflow_tiles(w.desktop_id) }
	}
	if previous < 0 { app.sources_dirty = true }
	app.keep_window_reachable(mut w, app.work_area())
	focus_window := if focus := app.focus { focus.owner_window() } else { ?&Ctl(none) }
	focused_here := app.focus != none && app.focus.visible() && same_ctl(focus_window, &w)
	if !focused_here {
		app.clear_focus()
		app.focus_first(&w)
	}
	app.dirty = true
}

pub fn (mut app App) close(mut w Ctl) bool {
	if w.kind != .window || !same_app(w.app, &app) { return false }
	return app.close_windows([&w], false)
}

// Collect approvals before cleanup so a veto leaves every window open.
// Keep guards active across callbacks, which may open and close nested dialogs.
fn (mut app App) close_windows(windows []&Ctl, all_windows bool) bool {
	mut pending := windows.clone()
	mut approved := []&Ctl{}
	defer { for mut w in approved { w.closing_now = false } }
	for i := 0; i < pending.len; i++ {
		mut w := pending[i]
		if !same_app(w.app, &app) { return false }
		if w.closed { continue }
		if w.closing_now { return false }
		w.closing_now = true
		approved << w
		if f := w.closing {
			if !f(mut w, mut app) { return false }
		}
		for dialog in app.windows {
			if (all_windows || same_ctl(dialog.modal_owner, w) || same_ctl(dialog.modal_parent, w))
				&& pending.index(dialog) < 0 { pending << dialog }
		}
	}
	if approved.any(!same_app(it.app, &app)) { return false }
	for mut w in approved {
		w.leave_fullscreen()
		w.closed = true
	}
	for mut w in approved {
		if !same_app(w.app, &app) { continue }
		app.remove_tile(mut w, false)
		app.release_ctl(w)
		if same_app(w.app, &app) { app.close_terminals(mut w) }
	}
	if approved.len > 0 {
		app.close_popups()
		if app.focus == none { app.focus_first(app.input_window()) }
		app.dirty = true
	}
	for mut w in approved {
		if !w.destroyed && same_app(w.app, &app) {
			if callback := w.on_closed { callback(mut w, mut app) }
		}
	}
	return true
}

pub fn (mut app App) destroy_ctl(mut c Ctl) {
	if c.destroyed || !app.can_access(&c) { return }
	if c.kind == .window && c.app != none && !app.close(mut c) { return }
	app.dispose_ctl(mut c)
}

// Final disposal is unconditional and runs once, including during fini.
fn (mut app App) dispose_ctl(mut c Ctl) {
	if c.destroyed || !app.can_access(&c) { return }
	c.destroyed = true
	c.closed = true
	c.leave_fullscreen()
	if c.kind == .window { app.remove_tile(mut c, false) }
	app.release_ctl(&c)
	for mut child in c.kids.clone() {
		if same_ctl(child.parent, &c) { app.dispose_ctl(mut child) }
	}
	if mut menu := c.menu {
		app.dispose_ctl(mut menu)
	}
	if c.term != none { c.term.close() }
	if f := c.destroy { f(mut c, mut app) }
	c.detach()
	c.kids = []
	c.link = none
	c.callback_context = none
	c.terminal_workspace = none
	c.prepare_submenu = none
	c.prepare_context_menu = none
	c.selected_node, c.default_button = none, none
	c.default_focus = none
	c.popup_owner, c.popup_context = none, none
	c.popup_anchor_rect = none
	c.changed, c.submit, c.destroy = none, none, none
	c.keyfn, c.keyboardfn, c.mousefn = none, none, none
	c.mouse_enter, c.mouse_leave = none, none
	c.scrollfn = none
	c.closing = none
	c.on_closed = none
	c.cellfn = none
	c.table = Table{}
	c.table_header = none
	c.chart = Chart{}
	c.editor_cache = none
	if edit := c.edit {
		c.caption = edit.text
		c.edit = none
	}
	c.reordered = none
	c.tab_add = none
	c.paint = none
	c.canvas_rows = none
	c.md.linkfn = none
	c.md.context_menu_items = none
	app.dirty = true
}

pub fn (mut app App) set_default_button(mut w Ctl, button ?&Ctl) bool {
	if w.kind != .window || w.closed || !same_app(w.app, &app) { return false }
	if target := button {
		if target.kind !in [.button, .toolbutton] || !w.contains_ctl(target) { return false }
	}
	w.default_button = button
	app.dirty = true
	return true
}

// set_default_focus chooses the control to focus when the window needs a new focus target.
pub fn (mut app App) set_default_focus(mut w Ctl, control ?&Ctl) bool {
	if w.kind != .window || w.closed || !same_app(w.app, &app) { return false }
	if target := control {
		if !target.focusable || !same_ctl(target.owner_window(), &w) || same_ctl(target, &w) { return false }
	}
	w.default_focus = control
	return true
}

pub fn (mut app App) move(mut w Ctl, x int, y int) {
	if !app.can_manage(&w) || w.is_fullscreen() { return }
	app.remove_tile(mut w, true)
	old := w.rect()
	w.x, w.y = x, y
	app.keep_window_reachable(mut w, app.work_area())
	app.window_geometry_changed(mut w, old)
}

pub fn (mut app App) quit() {
	if !app.running || app.quitting || app.finishing { return }
	app.quitting = true
	defer { app.quitting = false }
	if app.close_windows(app.windows, true) { app.running = false }
}

pub fn (mut app App) minimize(mut w Ctl) {
	if !app.can_manage(&w) || w.is_modal() || app.blocker(&w) != none { return }
	w.leave_fullscreen()
	w.minimized = true
	if w.tile_restore != none { app.reflow_tiles(w.desktop_id) }
	app.clear_hover_within(&w)
	if app.focus != none && same_ctl(app.focus.owner_window(), &w) { app.focus = none }
	if app.focus == none { app.focus_first(app.input_window()) }
	app.dirty = true
}

pub fn (mut app App) maximize(mut w Ctl) {
	if !app.can_manage(&w) { return }
	w.leave_fullscreen()
	if !w.maximized { w.saved = w.rect() }
	w.maximized = true
	w.minimized = false
	w.fit_window(app.work_area())
	app.raise(mut w)
}

pub fn (mut app App) restore(mut w Ctl) {
	if !app.can_manage(&w) { return }
	if w.is_fullscreen() {
		app.set_fullscreen(mut w, false)
		return
	}
	if w.maximized {
		w.x = w.saved.x
		w.y = w.saved.y
		w.w = w.saved.w
		w.h = w.saved.h
	}
	w.maximized = false
	w.minimized = false
	app.keep_window_reachable(mut w, app.work_area())
	app.raise(mut w)
	if w.tile_restore != none { app.reflow_tiles(w.desktop_id) }
}

fn (app &App) fullscreen_window() ?&Ctl {
	for w in app.windows {
		if w.is_fullscreen() && app.paints_window(w) { return w }
	}
	return none
}

fn (mut w Ctl) leave_fullscreen() {
	area := w.fullscreen_saved or { return }
	w.fullscreen_saved = none
	w.layout_bounds(area)
}

// set_fullscreen fills the terminal with the client area of a visible window.
// Leaving fullscreen restores the window's previous size and maximized state.
pub fn (mut app App) set_fullscreen(mut w Ctl, enabled bool) bool {
	if w.kind != .window || !same_app(w.app, &app) || !w.visible() || w.is_modal()
		|| app.blocker(&w) != none { return false }
	if w.is_fullscreen() == enabled { return true }
	if app.placement != none { app.placement_key(Event{ key: int(Key.escape) }) }
	app.end_tile_edit(false)
	app.close_popups()
	app.drag, app.scroll_drag, app.title_click = none, none, none
	app.clear_wheel()
	if enabled {
		for mut window in app.windows { window.leave_fullscreen() }
		w.fullscreen_saved = w.rect()
	} else {
		w.leave_fullscreen()
	}
	app.raise(mut w)
	if w.tile_restore != none { app.reflow_tiles(w.desktop_id) }
	w.measure()
	w.layout(w.rect())
	return true
}

pub fn (mut app App) always_on_top(mut w Ctl, enabled bool) {
	if !app.can_manage(&w) { return }
	if enabled { app.remove_tile(mut w, true) }
	w.always_on_top = enabled
	app.raise(mut w)
}

pub fn (mut app App) set_size_limits(mut w Ctl, min_w int, min_h int, max_w int, max_h int) bool {
	if w.kind != .window || w.closed || !same_app(w.app, &app) { return false }
	w.min_w = max(minimum_window_width, min_w)
	w.min_h = max(minimum_window_height, min_h)
	w.max_w = if max_w > 0 { max(w.min_w, max_w) } else { 0 }
	w.max_h = if max_h > 0 { max(w.min_h, max_h) } else { 0 }
	if !w.is_fullscreen() { w.bound_size() }
	if w.tile_restore != none { app.reflow_tiles(w.desktop_id) }
	app.invalidate()
	return true
}

fn (mut c Ctl) bound_size() {
	c.w = max(max(minimum_window_width, c.min_w), c.w)
	c.h = max(max(minimum_window_height, c.min_h), c.h)
	if c.max_w > 0 { c.w = min(c.w, c.max_w) }
	if c.max_h > 0 { c.h = min(c.h, c.max_h) }
}

fn (mut w Ctl) fit_window(area Rect) {
	if w.maximized {
		w.x = area.x
		w.y = area.y
		w.w = area.w
		w.h = area.h
		return
	}
	w.w = min(w.w, area.w)
	w.h = min(w.h, area.h)
	w.bound_size()
	w.x = clamp(w.x, area.x, area.x + area.w - w.w)
	w.y = clamp(w.y, area.y, area.y + area.h - w.h)
}

fn (app &App) keep_window_reachable(mut w Ctl, area Rect) {
	if w.is_fullscreen() {
		w.layout_bounds(Rect{0, 0, app.width, app.height})
		return
	}
	if w.maximized {
		w.fit_window(area)
		return
	}
	if w.tile_restore != none { return }
	w.bound_size()
	// Bound the requested position before computing absolute title coordinates.
	w.x = clamp(w.x, area.x + 1 - w.w, area.x + area.w - 1)
	left := max(area.x, w.x)
	title := app.window_title_layout(w)
	visible := min(min(w.w - 1, area.w), title.start - left + visible_window_title_columns)
	w.x = clamp(w.x, area.x + visible + 1 - w.w, area.x + area.w - visible)
	w.y = clamp(w.y, area.y, area.y + area.h - 1)
}

fn window_resize_limit(start int, size int, origin int, span int, from_start bool) int {
	end, area_end := start + size, origin + span
	limit := max(size, span)
	if from_start { return min(limit, end - min(start, origin)) }
	return if end <= area_end { min(limit, area_end - start) } else { limit }
}

// Keep the opposite edges fixed and let already clipped windows resize in place.
fn (app &App) resize_window(mut w Ctl, width int, height int, from_left bool, from_top bool) {
	area := app.work_area()
	right, bottom := w.x + w.w, w.y + w.h
	w.w = min(width, window_resize_limit(w.x, w.w, area.x, area.w, from_left))
	w.h = min(height, window_resize_limit(w.y, w.h, area.y, area.h, from_top))
	w.bound_size()
	if from_left { w.x = right - w.w }
	if from_top { w.y = bottom - w.h }
	app.keep_window_reachable(mut w, area)
}

pub fn (mut app App) tile_side(mut w Ctl, side TileSide) {
	if !app.can_manage(&w) { return }
	app.remove_tile(mut w, true)
	w.leave_fullscreen()
	w.maximized = false
	area := app.work_area()
	h := area.h
	match side {
		.left {
			w.x = 0
			w.y = area.y
			w.w = app.width / 2
			w.h = h
		}
		.right {
			w.x = app.width / 2
			w.y = area.y
			w.w = app.width - w.x
			w.h = h
		}
		.top {
			w.x = 0
			w.y = area.y
			w.w = app.width
			w.h = h / 2
		}
		.bottom {
			w.x = 0
			w.y = area.y + h / 2
			w.w = app.width
			w.h = h - h / 2
		}
	}
	w.fit_window(area)
	app.raise(mut w)
}

pub fn (mut app App) tile() {
	app.set_tiling(false)
	mut windows := app.windows.filter(it.desktop_id == app.active_desktop && !it.closed && !it.minimized)
	if windows.len == 0 { return }
	mut cols := 1
	for cols * cols < windows.len { cols++ }
	rows := (windows.len + cols - 1) / cols
	for mut w in windows { w.leave_fullscreen() }
	area := app.work_area()
	for i, mut w in windows {
		w.maximized = false
		w.x = (i % cols) * app.width / cols
		w.y = area.y + (i / cols) * area.h / rows
		w.w = ((i % cols) + 1) * app.width / cols - w.x
		w.h = area.y + ((i / cols) + 1) * area.h / rows - w.y
		w.fit_window(area)
	}
	app.dirty = true
}

pub fn (mut app App) cascade() {
	app.set_tiling(false)
	mut windows := app.windows.filter(it.desktop_id == app.active_desktop && !it.closed && !it.minimized)
	for mut w in windows { w.leave_fullscreen() }
	area := app.work_area()
	for i, mut w in windows {
		w.maximized = false
		w.x = (i * 3) % max(1, app.width / 3)
		w.y = area.y + i % max(1, area.h / 3)
		w.w = app.width * 2 / 3
		w.h = area.h * 2 / 3
		w.fit_window(area)
	}
	app.dirty = true
}

struct WindowTitleLayout {
mut:
	menu     int = -1
	close    int = -1
	minimize int = -1
	maximize int = -1
	start    int
	end      int
}

fn title_button_rect(x int, y int) Rect { return Rect{x, y, if x >= 0 { 3 } else { 0 }, 1} }

fn (app &App) window_title_layout(w &Ctl) WindowTitleLayout {
	left := max(0, w.x)
	right := w.x + w.w - 1
	mut title := WindowTitleLayout{ start: left + 6, end: right }
	if !app.macos_buttons && w.controls & window_menu != 0 {
		title.menu = left + 1
	}
	mut x := if app.macos_buttons { left + 1 } else { right - 3 }
	buttons := if app.macos_buttons {
		[window_close, window_menu, window_minimize]
	} else {
		[window_close, window_maximize, window_minimize]
	}
	clipped := w.x < 0 || right >= app.width
	for control in buttons {
		if w.controls & control == 0 { continue }
		// The menu can reach actions whose buttons would crowd the title.
		if !app.macos_buttons && (clipped || title.menu >= 0)
			&& x < title.start + visible_window_title_columns { break }
		match control {
			window_close { title.close = x }
			window_menu { title.menu = x }
			window_minimize { title.minimize = x }
			window_maximize { title.maximize = x }
			else {}
		}
		if !app.macos_buttons { title.end = x }
		x += if app.macos_buttons { 3 } else { -3 }
	}
	if app.macos_buttons {
		padding := clamp(left + min(w.w - 1, app.width) - x - visible_window_title_columns, 0, 2)
		title.start = max(title.start, x + padding)
	}
	return title
}

fn (mut app App) draw_window_border(w &Ctl, fg int) {
	if app.window_border == .none || w.w < 2 || w.h < 2 { return }
	style := if app.window_border == .braille && app.screen.ascii { .single } else { app.window_border }
	bg := app.theme.bg
	bottom := w.has_bottom_border()
	if style != .braille && bottom {
		app.screen.frame(w.rect(), style == .double, fg, bg)
		return
	}
	left, right := match style {
		.braille { `⡇`, `⢸` }
		.double { `║`, `║` }
		else { `│`, `│` }
	}
	last_x, last_y := w.x + w.w - 1, w.y + w.h - 1
	side_height := w.h - 1 - int(bottom)
	app.screen.fill(Rect{w.x, w.y + 1, 1, side_height}, left, fg, bg)
	app.screen.fill(Rect{last_x, w.y + 1, 1, side_height}, right, fg, bg)
	if bottom {
		app.screen.fill(Rect{w.x + 1, last_y, w.w - 2, 1}, `⣀`, fg, bg)
		app.screen.put(w.x, last_y, `⣇`, fg, bg, 0)
		app.screen.put(last_x, last_y, `⣸`, fg, bg, 0)
	}
}

fn (mut app App) draw_window_frame(w &Ctl) {
	t := app.theme
	active := same_ctl(app.input_window(), w)
	frame := if active || !app.dim_inactive { t.frame } else { t.dim }
	title_fg := if active || !app.dim_inactive { t.title } else { t.inactive_title }
	title_bg := if active || !app.dim_inactive { t.title_bg } else { t.inactive_title_bg }
	app.draw_window_border(w, frame)
	app.screen.fill(Rect{w.x, w.y, w.w, 1}, ` `, title_fg, title_bg)
	title := app.window_title_layout(w)
	mut hovered := Rect{}
	labels := ['[=]', '[■]', if w.maximized { '[▣]' } else { '[□]' }, '[_]']!
	for i, x in [title.menu, title.close, title.maximize, title.minimize] {
		if x < 0 { continue }
		rect := title_button_rect(x, w.y)
		if app.hovers(w, rect) { hovered = rect }
		app.screen.text(x, w.y, labels[i], title_fg, title_bg, 0)
	}
	app.screen.aligned_text(title.start, w.y, max(0, title.end - title.start), w.caption, .left, title_fg, title_bg, bold)
	if (app.title_gradient || hovered.w > 0) && app.screen.paints(Rect{w.x, w.y, w.w, 1}) {
		rgb := color_as_rgb(title_bg)
		end := color_as_rgb(if active || !app.dim_inactive { t.title_bg_end } else { t.inactive_title_bg_end })
		for column in max(0, w.x) .. min(app.screen.width, w.x + w.w) {
			if !app.screen.clip.contains(column, w.y) { continue }
			bg := if app.title_gradient { color_blend(rgb, end, column - w.x, max(1, w.w - 1)) } else { title_bg }
			app.screen.cells[w.y * app.screen.width + column].bg = hover_background(bg, title_fg, hovered.contains(column, w.y))
		}
	}
}

fn (mut app App) draw_window(mut w Ctl) {
	t := app.theme
	app.screen.fill(w.rect(), ` `, t.fg, t.bg)
	fullscreen := w.is_fullscreen()
	if !fullscreen { app.draw_window_frame(w) }
	interior := w.window_interior()
	inside := app.screen.set_clip(interior)
	if !fullscreen {
		for menu in w.kids {
			if menu.kind == .menu && !menu.hidden {
				app.screen.fill(Rect{interior.x, menu.y, interior.w, 1}, ` `, t.menu_fg, t.menu_bg)
				break
			}
		}
	}
	for mut child in w.kids {
		if child.kind == .menu {
			if fullscreen || child.hidden { continue }
			open := app.popups.len > 0 && same_ctl(app.popups[0].popup_owner, child)
			fg := if open { t.sel_fg } else if child.disabled { t.dim } else { t.menu_fg }
			bg := if open { t.sel_bg } else { hover_background(t.menu_bg, fg, child.hovered) }
			app.screen.fill(child.rect(), ` `, fg, bg)
			app.screen.text(child.x + 1, child.y, child.caption, fg, bg, 0)
		} else {
			clip := app.screen.set_clip(w.content_rect())
			app.draw_ctl(mut child)
			app.screen.restore_clip(clip)
		}
	}
	app.screen.restore_clip(inside)
}

pub fn (mut app App) set_focus(c &Ctl) {
	if isnil(c) || !same_app(c.root().app, &app) || !c.focusable || !c.visible() || app.blocker(c.owner_window()) != none { return }
	if same_ctl(app.focus, c) { return }
	old := app.focus
	app.focus = c
	if mut term := c.term {
		if w := term.standalone_window {
			if mut workspace := w.terminal_workspace {
				workspace.focus_order++
				term.focus_order = workspace.focus_order
			}
		}
	}
	app.screen.cursor_x = -1
	app.cursor_dirty = true
	if previous := old { previous.invalidate_paint() }
	c.invalidate_paint()
}

fn (mut app App) clear_focus() {
	previous := app.focus or { return }
	app.focus = none
	app.screen.cursor_x = -1
	app.cursor_dirty = true
	previous.invalidate_paint()
}

fn focusable(c &Ctl, mut found []&Ctl) {
	if !c.visible() { return }
	if c.focusable { found << c }
	for child in c.kids { if child.kind != .menu { focusable(child, mut found) } }
}

fn (mut app App) focus_first(window ?&Ctl) {
	w := window or { return }
	if !app.can_access(w) || !w.visible() || app.blocker(w) != none { return }
	if target := w.default_focus {
		if target.focusable && target.visible() {
			app.set_focus(target)
			return
		}
	}
	if workspace := w.terminal_workspace {
		strip := workspace.strip
		if strip.value >= 0 && strip.value < strip.kids.len {
			if pane := strip.kids[strip.value].preferred_terminal() {
				app.set_focus(pane)
				return
			}
		}
	}
	mut found := []&Ctl{}
	focusable(w, mut found)
	if found.len > 0 { app.focus = found[0] }
}

fn (mut app App) enforce_modal_input() {
	if app.popups.any(!app.can_access_popup(it)) { app.close_popups() }
	if app.desktop_drag != none && (app.blocker(none) != none || app.desktop_area() == none
		|| app.popups.len > 0 || app.placement != none) {
		app.cancel_desktop_drag()
	}
	if app.drag != none && (!app.can_access(app.drag) || !app.drag.visible() || app.blocker(app.drag.owner_window()) != none) {
		app.end_tile_edit(false)
		app.drag = none
	}
	if app.scroll_drag != none && (!app.can_access(app.scroll_drag) || !app.scroll_drag.visible() || app.blocker(app.scroll_drag.owner_window()) != none) {
		app.scroll_drag = none
	}
	if placing := app.placement {
		if !app.can_access(placing) {
			app.placement = none
		} else if app.blocker(placing) != none {
			app.placement_key(Event{ key: int(Key.escape) })
		}
	}
	if app.focus != none && (!app.can_access(app.focus) || !app.focus.visible()
		|| app.blocker(app.focus.owner_window()) != none) {
		app.clear_focus()
	}
	if app.focus == none { app.focus_first(app.input_window()) }
}

fn (mut app App) focus_next(back bool) {
	mut found := []&Ctl{}
	target := if app.focus != none { app.focus.owner_window() } else { app.input_window() }
	w := target or { return }
	focusable(w, mut found)
	if found.len == 0 { return }
	mut at := if back { 0 } else { -1 }
	for i, c in found {
		if same_ctl(app.focus, c) {
			at = i
			break
		}
	}
	next := found[(at + (if back { found.len - 1 } else { 1 })) % found.len]
	app.set_focus(next)
	mut ancestor := next.parent
	for {
		mut parent := ancestor or { break }
		ancestor = parent.parent
		if parent.kind != .scroll || parent.h <= 0 { continue }
		bounds := next.rect()
		start := bounds.y - parent.y
		end := start + min(bounds.h, parent.h) - parent.h
		delta := if start < 0 { start } else { max(0, end) }
		if delta == 0 { continue }
		previous_top := parent.top
		total, viewport := parent.scroll_dimensions()
		parent.scroll_rows(delta, total, viewport)
		if parent.top != previous_top { parent.layout(parent.rect()) }
	}
}

pub fn (mut app App) begin_placement(mut w Ctl, resize bool) {
	if !app.can_manage(&w) || !app.on_desktop(&w) || w.maximized || w.is_fullscreen() || w.minimized
		|| app.blocker(&w) != none { return }
	if w.tile_restore != none {
		app.raise(mut w)
		app.set_manage_mode(.tiles)
		app.tile_command = if resize { .divider } else { .swap }
		return
	}
	app.keep_window_reachable(mut w, app.work_area())
	app.placement = &w
	app.placement_resize = resize
	app.placement_start = w.rect()
	app.drag_x = 0
	app.dirty = true
}

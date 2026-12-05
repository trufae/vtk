module vtk

import math { max, min }

pub enum TabStyle {
	classic
	button
	combo
}

// set_tab_style changes the header appearance and schedules layout and redraw.
pub fn (mut c Ctl) set_tab_style(style TabStyle) {
	if c.kind != .tabs || c.destroyed || c.tab_style == style { return }
	c.tab_style = style
	if mut app := c.root().app {
		if drag := app.drag {
			if drag.kind == .tabpage && same_ctl(drag.parent, &c) { app.drag = none }
		}
		if app.popups.any(same_ctl(it.popup_owner, &c)) { app.close_popups() }
	}
	c.invalidate()
}

fn (c &Ctl) tab_header_rows() int {
	if c.tab_headers_only && c.kids.len < 2 { return 0 }
	return if c.tab_style == .classic { 2 } else { 1 }
}

fn (c &Ctl) tab_strip_rect() Rect {
	margin := int(c.tab_style != .combo)
	return Rect{c.x + margin, c.y, max(0, c.w - 2 * margin), min(c.h, c.tab_header_rows())}
}

fn (c &Ctl) tab_page_insets() Insets {
	border := int(!c.tab_headers_only && c.tab_style == .classic)
	return Insets{left: border, right: border, top: c.tab_header_rows(), bottom: border}
}

fn (c &Ctl) first_tab_strip() ?&Ctl {
	if c.hidden || c.closed || c.minimized || c.disabled || c.kind == .menu { return none }
	if c.kind == .tabs && c.kids.len > 0 { return c }
	for child in c.kids {
		if strip := child.first_tab_strip() { return strip }
	}
	return none
}

fn (mut app App) tab_shortcut(window &Ctl, index int) bool {
	if !window.visible() || app.blocker(window) != none { return false }
	mut candidate := if window.contains_ctl(app.focus) { app.focus } else { none }
	for {
		control := candidate or { break }
		if control.kind == .tabs && control.kids.len > 0 { break }
		candidate = control.parent
	}
	mut target := candidate or { window.first_tab_strip() or { return false } }
	if index < target.kids.len { target.set_value(index) }
	return true
}

// Update visibility and focus before a caller notifies selection listeners.
fn (mut strip Ctl) select_tab(index int) bool {
	if strip.destroyed { return false }
	selected := if strip.kids.len > 0 { clamp(index, 0, strip.kids.len - 1) } else { index }
	changed := strip.value != selected
	strip.value = selected
	strip.scroll_hold = false
	if strip.kids.len == 0 { return changed }
	strip.layout(strip.rect())
	if mut app := strip.root().app {
		if focus := app.focus {
			if strip.contains_ctl(focus) && !focus.visible() {
				app.set_focus(&strip)
				app.enforce_modal_input()
			}
		}
	}
	return changed
}

fn (mut app App) draw_tabs(mut c Ctl, fg int, bg int) {
	padding_clip := app.screen.set_clip(c.content_rect())
	defer { app.screen.restore_clip(padding_clip) }
	strip := c.tab_strip_rect()
	if strip.h > 0 {
		if c.tab_style == .combo {
			app.draw_combo_field(c, strip, strip, app.hovers(c, strip))
		} else {
			app.draw_tab_strip(c, strip, fg, bg)
		}
	}
	for mut page in c.kids {
		if !page.hidden { app.draw_ctl(mut page) }
	}
}

fn (mut app App) draw_tab_strip(c &Ctl, strip Rect, fg int, bg int) {
	app.screen.fill(Rect{c.x, c.y, c.w, 1}, ` `, fg, bg)
	if c.tab_style == .classic {
		if c.tab_headers_only {
			app.screen.fill(Rect{c.x, c.y + 1, c.w, 1}, `─`, app.theme.dim, bg)
		} else {
			app.screen.frame(Rect{c.x, c.y + 1, c.w, c.h - 1}, false, app.theme.dim, bg)
		}
	}
	clip := app.screen.set_clip(strip)
	dragging := c.reorderable && app.drag != none && app.drag.kind == .tabpage
		&& same_ctl(app.drag.parent, c) && c.kids.index(app.drag) == c.value
	for i, page in c.kids {
		if dragging && same_ctl(app.drag, page) { continue }
		app.draw_tab_header(c, page, page.tab_x, i == c.value, fg, bg)
	}
	// Paint the grabbed header last, following the pointer at its grab offset.
	// Its logical slot stays in the layout so neighbouring tabs can reflow live.
	if dragging {
		if page := app.drag {
			x := clamp(app.drag_start.x + app.mouse_x - app.drag_x, strip.x, strip.x + strip.w - page.tab_w)
			app.draw_tab_header(c, page, x, true, fg, bg)
		}
	}
	app.screen.restore_clip(clip)
}

fn (mut app App) draw_tab_header(c &Ctl, page &Ctl, x int, selected bool, fg int, bg int) {
	if page.tab_w < 4 { return }
	t := app.theme
	is_button := c.tab_style == .button
	mut tab_fg := if selected && !c.disabled { t.accent } else { t.dim }
	mut tab_bg := bg
	if is_button && !c.disabled {
		tab_fg = if selected { t.focus_fg } else { t.btn_fg }
		tab_bg = if selected { t.focus_bg } else { t.btn_bg }
	}
	tab_bg = hover_background(tab_bg, tab_fg, app.hovers(c, Rect{x, c.y, page.tab_w, c.tab_header_rows()}))
	attr := if selected { bold } else { 0 }
	app.screen.fill(Rect{x, c.y, page.tab_w, 1}, ` `, tab_fg, tab_bg)
	app.screen.put(x, c.y, if is_button { `[` } else { `╭` }, tab_fg, tab_bg, attr)
	app.screen.aligned_text(x + 2, c.y, page.tab_w - 4, page.text(), .left, tab_fg, tab_bg, attr)
	app.screen.put(x + page.tab_w - 1, c.y, if is_button { `]` } else { `╮` }, tab_fg, tab_bg, attr)
	if is_button { return }
	if selected {
		// The open bottom joins the selected tab to its page.
		app.screen.fill(Rect{x + 1, c.y + 1, page.tab_w - 2, 1}, ` `, fg, bg)
		app.screen.put(x, c.y + 1, `╯`, t.dim, bg, 0)
		app.screen.put(x + page.tab_w - 1, c.y + 1, `╰`, t.dim, bg, 0)
	} else {
		app.screen.put(x, c.y + 1, `┴`, t.dim, bg, 0)
		app.screen.put(x + page.tab_w - 1, c.y + 1, `┴`, t.dim, bg, 0)
	}
}

fn (mut c Ctl) drag_tab(page &Ctl, e Event) {
	strip := c.tab_strip_rect()
	if !strip.contains(e.x, e.y) { return }
	from := c.kids.index(page)
	if from < 0 || from != c.value { return }
	mut to := from
	// At a clipped strip edge, advance into the neighbouring offscreen slot.
	if e.x == strip.x && from > 0
		&& c.kids[from - 1].tab_x + c.kids[from - 1].tab_w / 2 <= e.x {
		to--
	} else if e.x == strip.x + strip.w - 1 && from < c.kids.len - 1
		&& c.kids[from + 1].tab_x + c.kids[from + 1].tab_w / 2 >= e.x {
		to++
	} else {
		for i, target in c.kids {
			if e.x < target.tab_x || e.x >= target.tab_x + target.tab_w { continue }
			// Cross the midpoint before moving, so unequal widths do not make
			// tabs swap back and forth under a stationary pointer.
			if (i > from && e.x >= target.tab_x + target.tab_w / 2)
				|| (i < from && e.x < target.tab_x + target.tab_w / 2) { to = i }
			break
		}
	}
	if to == from { return }
	c.kids.delete(from)
	c.kids.insert(to, page)
	c.value = to
	c.layout(c.rect())
	c.invalidate()
	if mut app := c.root().app {
		if f := c.reordered { f(mut c, from, to, mut app) }
	}
}

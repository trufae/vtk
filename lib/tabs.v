module vtk

import math { max, min }

pub enum TabStyle {
	classic
	button
	combo
}

pub enum TabPlacement {
	top
	bottom
}

pub fn (mut c Ctl) set_tab_placement(placement TabPlacement) {
	if c.kind != .tabs || c.destroyed || c.tab_placement == placement { return }
	c.tab_placement = placement
	c.tab_geometry_changed()
}

// set_tab_add supplies the action for the strip's [+] button.
pub fn (mut c Ctl) set_tab_add(callback ?Callback) {
	if c.kind != .tabs || c.destroyed { return }
	c.tab_add = callback
	c.tab_geometry_changed()
}

// set_tab_style changes the header appearance and schedules layout and redraw.
pub fn (mut c Ctl) set_tab_style(style TabStyle) {
	if c.kind != .tabs || c.destroyed || c.tab_style == style { return }
	c.tab_style = style
	c.tab_geometry_changed()
}

fn (mut c Ctl) tab_geometry_changed() {
	if mut app := c.root().app {
		if drag := app.drag {
			if drag.kind == .tabpage && same_ctl(drag.parent, &c) { app.drag = none }
		}
		if app.popups.any(same_ctl(it.popup_owner, &c)) { app.close_popups() }
	}
	c.invalidate()
}

fn (c &Ctl) tab_header_rows() int {
	if c.tab_headers_only && c.kids.len < 2 && c.tab_add == none { return 0 }
	return if c.tab_style == .classic { 2 } else { 1 }
}

fn (c &Ctl) tab_add_width() int { return if c.tab_add == none { 0 } else { 4 } }

fn (c &Ctl) tab_strip_rect() Rect {
	margin := int(c.tab_style != .combo)
	height := min(c.h, c.tab_header_rows())
	y := if c.tab_placement == .bottom { c.y + c.h - height } else { c.y }
	return Rect{c.x + margin, y, max(0, c.w - 2 * margin - c.tab_add_width()), height}
}

fn (c &Ctl) tab_label_y() int {
	strip := c.tab_strip_rect()
	return if c.tab_placement == .bottom && c.tab_style == .classic { strip.y + max(0, strip.h - 1) } else { strip.y }
}

fn (c &Ctl) tab_add_rect() Rect {
	strip := c.tab_strip_rect()
	x := strip.x + strip.w
	return Rect{x, c.tab_label_y(), min(max(0, c.tab_add_width() - 1), max(0, c.x + c.w - x)), min(1, strip.h)}
}

fn (c &Ctl) tab_viewport() Rect {
	strip := c.tab_strip_rect()
	return if c.tab_scroll_limit > 0 { tab_scrolling_viewport(strip) } else { strip }
}

fn tab_scrolling_viewport(strip Rect) Rect {
	// Keep a gap beside each arrow when there is room for it.
	margin := if strip.w >= 9 { 2 } else { 1 }
	return strip.inset(Insets{left: margin, right: margin})
}

fn (c &Ctl) tab_scroll_arrow(direction int) Rect {
	if c.tab_scroll_limit == 0 { return Rect{} }
	strip := c.tab_strip_rect()
	x := if direction < 0 { strip.x } else { strip.x + strip.w - 1 }
	return Rect{x, c.tab_label_y(), 1, 1}
}

fn (c &Ctl) tab_page_insets() Insets {
	border := int(!c.tab_headers_only && c.tab_style == .classic)
	if c.tab_placement == .bottom {
		return Insets{left: border, right: border, top: border, bottom: c.tab_header_rows()}
	}
	return Insets{left: border, right: border, top: c.tab_header_rows(), bottom: border}
}

fn (mut c Ctl) layout_tabs() {
	if c.kids.len > 0 { c.value = clamp(c.value, 0, c.kids.len - 1) }
	strip := c.tab_strip_rect()
	c.tab_scroll_limit = 0
	if c.kids.len > 0 && strip.h > 0 && c.tab_style != .combo {
		c.layout_tab_headers(strip)
	} else {
		c.tab_scroll = 0
		c.scroll_hold = false
	}
	for i, mut page in c.kids {
		page.hidden = i != c.value
		if !page.hidden { page.layout(c.content_rect().inset(c.tab_page_insets())) }
	}
}

fn (mut c Ctl) layout_tab_headers(strip Rect) {
	mut width := 0
	for mut page in c.kids {
		page.tab_w = min(text_width(page.text()) + 4, max(0, strip.w - 1))
		width += page.tab_w + 1
	}
	// Reserve the arrows only if a header and its leading space still fit.
	scrollable := width > strip.w && strip.w >= 7
	view := if scrollable { tab_scrolling_viewport(strip) } else { strip }
	mut x := view.x + 1
	for mut page in c.kids {
		page.tab_x = x
		page.tab_w = min(page.tab_w, max(0, view.w - 1))
		x += page.tab_w + 1
	}
	if scrollable { c.tab_scroll_limit = x - 1 - (view.x + view.w) }
	if c.tab_scroll_limit == 0 { c.scroll_hold = false }
	selected := c.kids[c.value]
	c.tab_scroll = if c.scroll_hold {
		clamp(c.tab_scroll, 0, c.tab_scroll_limit)
	} else {
		max(0, selected.tab_x + selected.tab_w - (view.x + view.w))
	}
	c.shift_tab_headers(-c.tab_scroll)
}

fn (mut c Ctl) shift_tab_headers(delta int) {
	for mut page in c.kids { page.tab_x += delta }
}

fn (c &Ctl) tab_header_visible(page &Ctl, view Rect) bool {
	return page.tab_w >= 4 && (c.tab_scroll_limit == 0
		|| (page.tab_x >= view.x && page.tab_x + page.tab_w <= view.x + view.w))
}

fn (mut c Ctl) click_tab_scroll_arrow(x int, y int) bool {
	if c.tab_scroll_limit == 0 { return false }
	if c.tab_scroll_arrow(-1).contains(x, y) {
		c.scroll_tab_headers(-1)
	} else if c.tab_scroll_arrow(1).contains(x, y) {
		c.scroll_tab_headers(1)
	} else {
		return false
	}
	return true
}

fn (mut c Ctl) scroll_tab_headers(direction int) {
	view := c.tab_viewport()
	mut next := if direction < 0 { 0 } else { c.tab_scroll_limit }
	if direction < 0 {
		for page in c.kids {
			if page.tab_x >= view.x { break }
			next = c.tab_scroll + page.tab_x - view.x
		}
	} else {
		right := view.x + view.w
		for page in c.kids {
			if page.tab_x + page.tab_w <= right { continue }
			next = c.tab_scroll + page.tab_x + page.tab_w - right
			break
		}
	}
	next = clamp(next, 0, c.tab_scroll_limit)
	if next == c.tab_scroll { return }
	c.shift_tab_headers(c.tab_scroll - next)
	c.tab_scroll = next
	c.scroll_hold = true
	c.invalidate_paint()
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
	previous_scroll := strip.tab_scroll
	strip.value = selected
	strip.scroll_hold = false
	if strip.kids.len == 0 { return changed }
	strip.layout(strip.rect())
	if !changed && strip.tab_scroll != previous_scroll { strip.invalidate_paint() }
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
			app.draw_tab_strip(c, c.tab_viewport(), fg, bg)
			if c.tab_scroll_limit > 0 {
				app.draw_tab_scroll_arrow(c, -1, bg)
				app.draw_tab_scroll_arrow(c, 1, bg)
			}
		}
		if c.tab_add != none {
			area := c.tab_add_rect()
			t := app.theme
			button_bg := hover_background(t.tool_bg, t.tool_fg, app.hovers(c, area))
			app.screen.fill(area, ` `, t.tool_fg, button_bg)
			app.screen.aligned_text(area.x, area.y, area.w, '[+]', .center, t.tool_fg, button_bg, bold)
		}
	}
	for mut page in c.kids {
		if !page.hidden { app.draw_ctl(mut page) }
	}
}

fn (mut app App) draw_tab_scroll_arrow(c &Ctl, direction int, bg int) {
	area := c.tab_scroll_arrow(direction)
	t := app.theme
	available := if direction < 0 { c.tab_scroll > 0 } else { c.tab_scroll < c.tab_scroll_limit }
	active := available && !c.disabled
	fg := if active { t.accent } else { t.dim }
	glyph := if direction < 0 { `‹` } else { `›` }
	app.screen.put(area.x, area.y, glyph, fg, hover_background(bg, fg, active && app.hovers(c, area)), 0)
}

fn (mut app App) draw_tab_strip(c &Ctl, strip Rect, fg int, bg int) {
	label_y := c.tab_label_y()
	app.screen.fill(Rect{c.x, label_y, c.w, 1}, ` `, fg, bg)
	if c.tab_style == .classic {
		bottom := c.tab_placement == .bottom
		if c.tab_headers_only {
			app.screen.fill(Rect{c.x, if bottom { label_y - 1 } else { label_y + 1 }, c.w, 1}, `─`, app.theme.dim, bg)
		} else {
			app.screen.frame(Rect{c.x, c.y + int(!bottom), c.w, c.h - 1}, false, app.theme.dim, bg)
		}
	}
	clip := app.screen.set_clip(strip)
	dragging := c.reorderable && app.drag != none && app.drag.kind == .tabpage
		&& same_ctl(app.drag.parent, c) && c.kids.index(app.drag) == c.value
	for i, page in c.kids {
		if !c.tab_header_visible(page, strip) || (dragging && same_ctl(app.drag, page)) { continue }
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
	bottom := c.tab_placement == .bottom
	label_y := c.tab_label_y()
	mut tab_fg := if selected && !c.disabled { t.accent } else { t.dim }
	mut tab_bg := bg
	if is_button && !c.disabled {
		tab_fg = if selected { t.focus_fg } else { t.btn_fg }
		tab_bg = if selected { t.focus_bg } else { t.btn_bg }
	}
	tab_bg = hover_background(tab_bg, tab_fg, app.hovers(c, Rect{x, c.tab_strip_rect().y, page.tab_w, c.tab_header_rows()}))
	attr := if selected { bold } else { 0 }
	app.screen.fill(Rect{x, label_y, page.tab_w, 1}, ` `, tab_fg, tab_bg)
	app.screen.put(x, label_y, if is_button { `[` } else if bottom { `╰` } else { `╭` }, tab_fg, tab_bg, attr)
	app.screen.aligned_text(x + 2, label_y, page.tab_w - 4, page.text(), .left, tab_fg, tab_bg, attr)
	app.screen.put(x + page.tab_w - 1, label_y, if is_button { `]` } else if bottom { `╯` } else { `╮` }, tab_fg, tab_bg, attr)
	if is_button { return }
	join_y := if bottom { label_y - 1 } else { label_y + 1 }
	if selected {
		app.screen.fill(Rect{x + 1, join_y, page.tab_w - 2, 1}, ` `, fg, bg)
		app.screen.put(x, join_y, if bottom { `╮` } else { `╯` }, t.dim, bg, 0)
		app.screen.put(x + page.tab_w - 1, join_y, if bottom { `╭` } else { `╰` }, t.dim, bg, 0)
	} else {
		joint := if bottom { `┬` } else { `┴` }
		app.screen.put(x, join_y, joint, t.dim, bg, 0)
		app.screen.put(x + page.tab_w - 1, join_y, joint, t.dim, bg, 0)
	}
}

fn (mut c Ctl) drag_tab(page &Ctl, e Event) {
	strip := c.tab_viewport()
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

module vtk

import math { clip, max, min }

pub fn context_menu() &Ctl { return new_ctl(.menu) }

// set_menu attaches a context menu so its items inherit the control's app.
pub fn (mut c Ctl) set_menu(mut menu Ctl) {
	if menu.kind != .menu || same_ctl(c.menu, &menu) || !c.can_adopt(&menu) { return }
	if mut old := c.menu { old.detach() }
	menu.detach()
	if !c.can_adopt(&menu) { return }
	// A context menu inherits ownership without becoming a choice or tab.
	menu.parent = &c
	c.menu = &menu
	c.invalidate()
}

pub fn (mut c Ctl) add_menu(title string) &Ctl {
	mut menu := &Ctl{ kind: .menu, caption: title }
	c.add(mut menu)
	return menu
}

@[params]
pub struct MenuItemOptions {
pub:
	shortcut string
	description string
}

// menu_item adds a command with an optional shortcut and hover description.
pub fn (mut c Ctl) menu_item(title string, action ?Callback, options MenuItemOptions) &Ctl {
	mut item := &Ctl{
		kind: .menuitem
		caption: title
		changed: action
		menu_shortcut: options.shortcut
		tooltip: options.description
	}
	c.add(mut item)
	return item
}

pub fn (mut c Ctl) menu_separator() {
	mut sep := separator()
	c.add(mut sep)
}

pub type MenuAnchor = fn (&App) ?Rect

@[params]
pub struct OpenMenuOptions {
pub:
	// Resolve the trigger's current bounds during layout. Return none if it is gone.
	anchor ?MenuAnchor
}

pub fn (mut app App) open_menu(owner &Ctl, x int, y int, options OpenMenuOptions) {
	window := owner.owner_window()
	if !owner.visible() || app.blocker(window) != none { return }
	if w := window { if !same_app(w.app, &app) { return } }
	mut source := if owner.kind == .combo { ?&Ctl(owner) } else { none }
	if parent := owner.parent {
		if same_ctl(parent.menu, owner) {
			source = parent
		} else if owner.kind == .menu && parent.kind == .window {
			source = owner
		}
	}
	if options.anchor == none && source == none && owner.kind == .menu && y == app.bar_y() {
		if slot := app.bar_widget_at(x, y) {
			app.open_bar_menu(owner, x, y, slot)
			return
		}
	}
	app.show_menu(owner, x, y, source, options)
}

fn (mut app App) control_context_menu(mut control Ctl, e Event) bool {
	window := control.owner_window()
	mut target := &control
	for {
		mut ready := true
		if prepare := target.prepare_context_menu {
			ready = prepare(mut target, e, mut app)
			if !app.accepts_input_from(control, window) || !target.contains_ctl(control)
				|| app.popups.len > 0 || app.placement != none { return true }
		}
		if ready {
			if menu := target.menu {
				if menu.visible() && menu.kids.len > 0 {
					app.open_menu(menu, e.x, e.y)
					return true
				}
			}
		}
		target = target.parent or { break }
	}
	return false
}

fn (mut app App) show_menu(owner &Ctl, x int, y int, source ?&Ctl, options OpenMenuOptions) {
	base := if anchor := options.anchor {
		anchor(app) or { return }
	} else if control := source {
		control.rect()
	} else {
		Rect{}
	}
	// Keep the opening cell separately from the popup's clamped position.
	app.close_popups()
	app.push_menu(owner, x - base.x, y - base.y, source, options)
}

fn (mut app App) push_menu(owner &Ctl, x int, y int, source ?&Ctl, options OpenMenuOptions) {
	if owner.kids.len == 0 { return }
	mut root := owner.root()
	if root.kind == .window && !same_app(root.app, &app) { return }
	if mut previous := root.app {
		if previous != &app { previous.clear_hover_within(root) }
	}
	root.app = app
	mut p := &Ctl{
		kind:  .popup
		app:   app
		popup_owner: owner
		popup_context: source
		popup_anchor_x: x
		popup_anchor_y: y
		popup_anchor_rect: options.anchor
		value: if owner.kind in [.combo, .tabs] {
			max(0, owner.value)
		} else {
			0
		}
	}
	for p.value < owner.kids.len - 1 && !owner.menu_choice(owner.kids[p.value]) { p.value++ }
	app.popups << p
	app.layout_popups()
	app.dirty = true
}

// A press outside every popup usually dismisses them, but the menu bar and the
// app bar open the menu under the pointer instead of leaving none.
fn (mut app App) popup_outside_press(e Event) {
	if e.button != .left {
		app.close_popups()
		return
	}
	if menu := app.menu_title_at(e.x, e.y) {
		if app.popups.len > 0 && same_ctl(app.popups[0].popup_owner, menu) {
			app.close_popups()
		} else {
			app.open_menu(menu, menu.x, menu.y + 1)
		}
		return
	}
	if app.bar_height() > 0 && e.y == app.bar_y() {
		previous := if app.popups.len > 0 { app.popups[0].popup_owner } else { ?&Ctl(none) }
		app.bar_mouse(e)
		// Bar actions that opened a menu keep it; the rest dismiss the old one.
		if app.popups.len > 0 && previous != none && same_ctl(app.popups[0].popup_owner, previous) {
			app.close_popups()
		}
		return
	}
	app.close_popups()
}

fn (app &App) menu_title_at(x int, y int) ?&Ctl {
	w := app.window_at(x, y) or { return none }
	if w.on_frame(x, y) || app.blocker(w) != none { return none }
	menu := w.menu_at(x, y) or { return none }
	return if menu.visible() { menu } else { none }
}

fn (w &Ctl) menu_at(x int, y int) ?&Ctl {
	if w.is_fullscreen() { return none }
	for menu in w.kids {
		if menu.kind == .menu && !menu.hidden && menu.rect().contains(x, y) { return menu }
	}
	return none
}

fn (owner &Ctl) menu_choice(item &Ctl) bool {
	if owner.kind == .tabs {
		// Inactive tab pages are hidden from the layout but remain choices.
		return item.kind == .tabpage && !item.disabled && !item.closed
	}
	return item.kind != .separator && item.visible()
}

fn (p &Ctl) popup_body() Rect {
	return Rect{p.x + 1, p.y + 1, p.w - 2, p.h - 2}
}

fn (p &Ctl) popup_row_at(x int, y int) ?(int, &Ctl) {
	if !p.popup_body().contains(x, y) { return none }
	owner := p.popup_owner or { return none }
	row := p.top + y - p.y - 1
	if row >= owner.kids.len { return none }
	return row, owner.kids[row]
}

fn (mut app App) popup_mouse(e Event) {
	// Releases belong to the press that opened or selected an item.
	if !e.pressed && !e.motion { return }
	if e.is_context_click() { return }
	press := e.pressed && !e.motion
	wheel := e.button.is_wheel()
	for at := app.popups.len - 1; at >= 0; at-- {
		mut p := app.popups[at]
		if !p.rect().contains(e.x, e.y) { continue }
		if wheel {
			owner := p.popup_owner or { return }
			if p.scrollbar && e.button in [.wheel_up, .wheel_down]
				&& !app.repeats_wheel(e, owner.owner_window()) {
				app.scroll_popup(at, app.wheel_delta(e))
			}
			return
		}
		if press && e.button == .left && p.scrollbar && e.x == p.x + p.w - 1 {
			app.popup_scrollbar_press(at, e.y)
			return
		}
		// Moving across a parent leaves its submenu open.
		if !press && at < app.popups.len - 1 { return }
		row, item := p.popup_row_at(e.x, e.y) or { return }
		owner := p.popup_owner or { return }
		if !owner.menu_choice(item) { return }
		app.close_submenus(at)
		if p.value != row {
			p.value = row
			app.invalidate_area(p.rect())
		}
		if press && e.button == .left { app.choose_popup() }
		return
	}
	if press && !wheel { app.popup_outside_press(e) }
}

fn (mut app App) close_submenus(at int) {
	for i := at + 1; i < app.popups.len; i++ { app.invalidate_area(app.popups[i].rect()) }
	if at + 1 < app.popups.len { app.popups = app.popups[..at + 1] }
}

fn (mut app App) scroll_popup(at int, rows int) {
	mut p := app.popups[at]
	owner := p.popup_owner or { return }
	view := p.popup_body().h
	top := int(clip(i64(p.top) + i64(rows), 0, i64(max(0, owner.kids.len - view))))
	if top == p.top { return }
	p.top = top
	if p.value < top || p.value >= top + view { p.value = -1 }
	app.close_submenus(at)
	app.invalidate_area(p.rect())
}

fn (mut app App) popup_scrollbar_press(at int, y int) {
	p := app.popups[at]
	if y == p.y || y == p.y + p.h - 1 {
		app.scroll_popup(at, if y == p.y { -1 } else { 1 })
		return
	}
	owner := p.popup_owner or { return }
	body := p.popup_body()
	thumb, start := scrollbar_thumb(owner.kids.len, body.h, p.top, body.h)
	row := y - body.y
	if row < start || row >= start + thumb {
		app.scroll_popup(at, if row < start { -body.h } else { body.h })
	} else if thumb < body.h {
		app.scroll_drag = p
		app.popup_thumb_offset = row - start
	}
}

fn (mut app App) drag_popup_scrollbar(p &Ctl, y int) {
	at := app.popups.index(p)
	if at < 0 || !p.scrollbar {
		app.scroll_drag = none
		return
	}
	owner := p.popup_owner or { return }
	body := p.popup_body()
	thumb, start := scrollbar_thumb(owner.kids.len, body.h, p.top, body.h)
	travel := body.h - thumb
	row := y - body.y - app.popup_thumb_offset
	if travel <= 0 || row == start { return }
	limit := owner.kids.len - body.h
	app.scroll_popup(at, scrollbar_top(row, travel, limit) - p.top)
}

pub fn (mut app App) close_popups() {
	if app.scroll_drag != none && app.scroll_drag.kind == .popup { app.scroll_drag = none }
	app.popups = []
	app.app_popup = none
	app.popup_at_bar = false
	app.manage_popup = false
	app.dirty = true
}

fn (app &App) can_access_popup(popup &Ctl) bool {
	if source := popup.popup_context {
		if !app.accepts_input_from(source, source.owner_window()) { return false }
	}
	owner := popup.popup_owner or { return false }
	if !owner.visible() || !app.can_access(owner) { return false }
	if owner.kind == .tabs {
		if owner.tab_style != .combo || owner.kids.len == 0 { return false }
		header := owner.tab_strip_rect()
		if header.w == 0 || header.h == 0 { return false }
	}
	if w := owner.owner_window() { return app.blocker(w) == none }
	return true
}

fn (mut app App) layout_popups() {
	if app.popups.any(!app.can_access_popup(it)) {
		app.close_popups()
		return
	}
	anchored := app.popup_at_bar
	if anchored && ((app.app_popup != none && !app.desktop) || app.bar_height() == 0 || app.height < 4 || app.width < 7) {
		app.close_popups()
		return
	}
	area := app.work_area()
	if area.h < 3 {
		app.close_popups()
		return
	}
	height := area.h
	for i, mut p in app.popups {
		owner := p.popup_owner or { continue }
		mut width := 8
		for item in owner.kids {
			mut row_width := app.screen.line_width(item.text())
			if item.menu_shortcut != '' && owner.kind != .combo {
				row_width += 2 + app.screen.line_width(item.menu_shortcut)
			}
			width = max(width, row_width + 4)
		}
		p.w = min(app.width, width)
		p.h = min(height, owner.kids.len + 2)
		if i == 0 && anchored {
			p.x = p.popup_anchor_x
			if p.popup_bar_widget != '' {
				widget := app.bar_widget_rect(p.popup_bar_widget) or {
					app.close_popups()
					return
				}
				p.x = widget.x + min(p.popup_anchor_x, widget.w - 1)
			}
			p.y = if app.bar_top { area.y } else { area.y + height - p.h }
		} else if i > 0 {
			parent := app.popups[i - 1]
			p.x = if parent.x + parent.w - 1 + p.w <= app.width {
				parent.x + parent.w - 1
			} else {
				parent.x - p.w + 1
			}
			p.y = parent.y + parent.value - parent.top
		} else {
			if anchor := p.popup_anchor_rect {
				base := anchor(app) or {
					app.close_popups()
					return
				}
				p.x = base.x + clamp(p.popup_anchor_x, 0, max(0, base.w - 1))
				p.y = base.y + clamp(p.popup_anchor_y, 0, max(0, base.h - 1))
			} else if owner.kind == .tabs {
				header := owner.tab_viewport()
				p.x, p.y = header.x, header.y + 1
			} else {
				base := if control := p.popup_context { control.rect() } else { Rect{} }
				p.x, p.y = base.x + p.popup_anchor_x, base.y + p.popup_anchor_y
			}
			// If a dropdown fits above its control, keep the trigger row visible.
			if p.popup_anchor_rect == none && (owner.kind == .tabs || same_ctl(p.popup_context, owner))
				&& p.y + p.h > area.y + height && p.y - p.h > area.y {
				p.y -= p.h + 1
			}
		}
		p.x = clamp(p.x, 0, app.width - p.w)
		p.y = clamp(p.y, area.y, area.y + height - p.h)
		view := p.popup_body().h
		p.scrollbar = owner.kids.len > view
		p.value = clamp(p.value, -1, owner.kids.len - 1)
		p.top = clamp(p.top, 0, owner.kids.len - view)
		if p.value >= 0 { p.scroll_into_view(p.value, view) }
	}
}

fn (mut app App) choose_popup() {
	if app.popups.len == 0 { return }
	p := app.popups.last()
	if app.popups.any(!app.can_access_popup(it)) {
		app.close_popups()
		return
	}
	mut owner := p.popup_owner or { return }
	if p.value < 0 || p.value >= owner.kids.len { return }
	mut item := owner.kids[p.value]
	if !owner.menu_choice(item) { return }
	if item.kind == .menu {
		if prepare := item.prepare_submenu {
			prepare(mut item, mut app)
			if app.popups.len == 0 || !same_ctl(app.popups.last(), p) || !same_ctl(item.parent, owner)
				|| !app.can_access(item) || !item.visible() { return }
		}
		app.push_menu(item, 0, 0, none)
		return
	}
	app.close_popups()
	match owner.kind {
		.combo {
			owner.value = p.value
			owner.fire()
		}
		.tabs {
			owner.select_tab(p.value)
			owner.fire()
		}
		else { item.fire() }
	}
}

fn (mut app App) popup_key(e Event) {
	mut p := app.popups.last()
	owner := p.popup_owner or { return }
	if app.scroll_drag != none && app.scroll_drag.kind == .popup { app.scroll_drag = none }
	if e.key in [int(Key.escape), int(Key.left), int(`h`)] && app.popups.len > 1 {
		app.popups.delete_last()
		app.dirty = true
		return
	}
	if e.key in [int(Key.up), int(`k`), int(Key.down), int(`j`)] {
		step := if e.key in [int(Key.up), int(`k`)] { -1 } else { 1 }
		view := p.popup_body().h
		mut at := if p.value >= 0 {
			p.value + step
		} else if step > 0 {
			p.top
		} else {
			min(owner.kids.len, p.top + view) - 1
		}
		for at >= 0 && at < owner.kids.len {
			if owner.menu_choice(owner.kids[at]) {
				p.value = at
				break
			}
			at += step
		}
		if p.value >= 0 { p.scroll_into_view(p.value, view) }
	} else if e.key in [int(Key.enter), int(Key.space)] {
		app.choose_popup()
	} else if e.key in [int(Key.right), int(`l`)] && p.value >= 0 && p.value < owner.kids.len && owner.kids[p.value].kind == .menu {
		app.choose_popup()
	} else if e.key in [int(Key.left), int(Key.right), int(`h`), int(`l`)]
		&& owner.parent != none && owner.parent.kind == .window {
		menus := owner.parent.kids.filter(it.kind == .menu && it.visible())
		at := menus.index(owner)
		if at < 0 { return }
		step := if e.key in [int(Key.left), int(`h`)] { menus.len - 1 } else { 1 }
		next := menus[(at + step) % menus.len]
		app.open_menu(next, next.x, next.y + 1)
	} else if e.key == int(Key.escape) {
		app.close_popups()
	}
	app.dirty = true
}

fn (mut app App) draw_popups() {
	t := app.theme
	for p in app.popups {
		if !app.screen.paints(p.rect()) { continue }
		owner := p.popup_owner or { continue }
		app.screen.fill(p.rect(), ` `, t.fg, t.bg)
		app.screen.frame(p.rect(), false, t.frame, t.bg)
		body := p.popup_body()
		old := app.screen.set_clip(body)
		label_x := p.x + 2
		content_width := p.w - 4
		for i := p.top; i < owner.kids.len && i < p.top + body.h; i++ {
			item := owner.kids[i]
			if item.closed || (item.hidden && owner.kind != .tabs) { continue }
			y := p.y + 1 + i - p.top
			selected := i == p.value && owner.menu_choice(item)
			fg := if selected { t.sel_fg } else if item.disabled { t.dim } else { t.fg }
			bg := if selected { t.sel_bg } else { t.bg }
			app.screen.fill(Rect{p.x + 1, y, p.w - 2, 1}, if item.kind == .separator {
				`─`
			} else {
				` `
			}, fg, bg)
			if item.kind == .separator { continue }
			if owner.kind in [.combo, .tabs] {
				app.screen.aligned_text(label_x, y, content_width, item.text(), owner.text_align, fg, bg, 0)
				continue
			}
			shortcut_width := app.screen.line_width(item.menu_shortcut)
			mut label_width := content_width
			if shortcut_width > 0 && shortcut_width + 2 <= content_width {
				label_width -= shortcut_width + 1
				app.screen.text(label_x + label_width + 1, y, item.menu_shortcut, fg, bg, 0)
			}
			app.screen.aligned_text(label_x, y, label_width, item.text(), .left, fg, bg, 0)
			if item.kind == .menu { app.screen.text(p.x + p.w - 2, y, '▸', fg, bg, 0) }
		}
		app.screen.restore_clip(old)
		if p.scrollbar {
			// Use the right frame column so labels, shortcuts and submenu arrows keep their space.
			app.draw_scrollbar(p, owner.kids.len, body.h, 1)
			x := p.x + p.w - 1
			app.screen.put(x, p.y, `▲`, t.frame, t.bg, 0)
			app.screen.put(x, p.y + p.h - 1, `▼`, t.frame, t.bg, 0)
		}
	}
}

fn target_menu_item(mut menu Ctl, control &Ctl, title string, action Callback, options MenuItemOptions) &Ctl {
	mut item := menu.menu_item(title, fn [action] (mut item Ctl, mut app App) {
		mut target := item.link or { return }
		action(mut target, mut app)
	}, options)
	item.link = control
	return item
}

pub fn (mut app App) window_menu(mut w Ctl, x int, y int) {
	if !app.can_manage(&w) || !app.on_desktop(&w) || w.hidden || w.closed || w.disabled || app.blocker(&w) != none { return }
	mut menu := context_menu()
	app.add_window_actions(mut menu, &w)
	if y == app.bar_y() && app.bar_height() > 0 {
		app.open_bar_menu(menu, x, y, app.bar_widget_at(x, y))
	} else {
		app.show_menu(menu, x, y, if w.visible() { ?&Ctl(w) } else { none })
	}
}

fn (mut app App) open_bar_menu(menu &Ctl, x int, y int, widget ?BarWidgetSlot) {
	app.show_menu(menu, x, y, none)
	if app.popups.len == 0 { return }
	if slot := widget {
		mut popup := app.popups[0]
		popup.popup_bar_widget = app.bar_widgets[slot.index].id
		popup.popup_anchor_x -= slot.rect.x
	}
	app.popup_at_bar = true
	app.layout_popups()
}

fn (app &App) add_window_actions(mut menu Ctl, w &Ctl) {
	mut minimize := target_menu_item(mut menu, w, if w.minimized { 'Restore window' } else { 'Minimize' },
		fn (mut target Ctl, mut app App) {
			if target.minimized { app.raise(mut target) } else { app.minimize(mut target) }
		})
	minimize.disabled = w.is_modal()
	target_menu_item(mut menu, w, if w.maximized { 'Restore' } else { 'Maximize' }, fn (mut target Ctl, mut app App) {
		if target.maximized { app.restore(mut target) } else { app.maximize(mut target) }
	})
	mut fullscreen := target_menu_item(mut menu, w, if w.is_fullscreen() { 'Exit fullscreen' } else { 'Fullscreen' },
		fn (mut target Ctl, mut app App) { app.set_fullscreen(mut target, !target.is_fullscreen()) },
		shortcut: app.window_key(.fullscreen))
	fullscreen.disabled = w.is_modal()
	check := if w.always_on_top { '[x]' } else { '[ ]' }
	target_menu_item(mut menu, w, '${check} Always on top', fn (mut target Ctl, mut app App) {
		app.always_on_top(mut target, !target.always_on_top)
	})
	menu.menu_separator()
	target_menu_item(mut menu, w, if w.tile_restore != none { 'Swap tile' } else { 'Move' }, fn (mut target Ctl, mut app App) {
		app.begin_placement(mut target, false)
	})
	target_menu_item(mut menu, w, if w.tile_restore != none { 'Resize divider' } else { 'Resize' }, fn (mut target Ctl, mut app App) {
		app.begin_placement(mut target, true)
	})
	mut tile := menu.add_menu('Tile')
	for side in [TileSide.left, .right, .top, .bottom] {
		target_menu_item(mut tile, w, side.str().capitalize(), fn [side] (mut target Ctl, mut app App) {
			app.tile_side(mut target, side)
		})
	}
	if app.desktop_count > 1 {
		mut desktops := menu.add_menu('Move to desktop')
		desktops.disabled = w.is_modal()
		for desktop_id in 1 .. app.desktop_count + 1 {
			mut item := target_menu_item(mut desktops, w, 'Desktop ${desktop_id}', fn [desktop_id] (mut target Ctl, mut app App) {
				app.move_window_to_desktop(mut target, desktop_id)
			})
			item.disabled = desktop_id == w.desktop_id
		}
	}
	menu.menu_separator()
	target_menu_item(mut menu, w, 'Close', fn (mut target Ctl, mut app App) {
		app.close(mut target)
	})
}

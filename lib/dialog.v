module vtk

import math

pub enum ModalScope {
	window
	application
	desktop
	screen
}

@[params]
pub struct ModalOptions {
pub:
	// Defaults to window scope with an owner, or screen scope without one.
	scope ?ModalScope
}

fn (app &App) can_own_dialog(owner ?&Ctl) bool {
	if w := owner { return w.kind == .window && same_app(w.app, app) && !w.closed }
	return true
}

fn dialog_accept(mut c Ctl, mut app App) {
	mut w := c.owner_window() or { return }
	w.dialog_result = int(c.data)
	app.close(mut w)
}

fn dialog_button(text string, accepted bool) &Ctl {
	mut c := button(text)
	c.changed = dialog_accept
	c.data = i64(accepted)
	return c
}

pub fn (mut app App) dialog(title string, mut body Ctl, options WindowOptions) &Ctl {
	body.measure()
	area := app.work_area()
	mut w := app.window(title, math.min(app.width, math.max(24, body.pw + 4)), math.min(area.h, math.max(6, body.ph + 4)),
		WindowOptions{...options, floating: true})
	w.x = math.max(0, (app.width - w.w) / 2)
	w.y = area.y + math.max(0, (area.h - w.h) / 2)
	w.dismissable = true
	w.controls = window_close
	w.dialog_result = -1
	w.add(mut body)
	return w
}

fn (mut app App) begin_modal(mut dialog Ctl, owner ?&Ctl, scope ModalScope) bool {
	if !app.can_own_dialog(&dialog) || dialog.is_modal() || !app.can_own_dialog(owner)
		|| dialog.hidden || dialog.disabled || (scope == .window && owner == none) { return false }
	mut parent := app.blocker(owner)
	if owner == none && scope == .application { parent = app.blocker(&dialog) }
	if parent != none && parent.has_modal_ancestor(&dialog) { return false }
	if owner != none && owner.has_modal_ancestor(&dialog) { return false }
	app.remove_tile(mut dialog, true)
	if window_owner := owner {
		dialog.desktop_id = window_owner.desktop_id
	}
	if scope in [.desktop, .screen] || app.blocker(none) != none { dialog.desktop_id = app.active_desktop }
	app.set_manage_mode(.off)
	app.close_popups()
	app.drag = none
	app.scroll_drag = none
	app.title_click = none
	app.clear_wheel()
	app.next_modal_order++
	dialog.modal_order = app.next_modal_order
	dialog.modal_parent = parent
	dialog.modal_owner = owner
	dialog.modal_scope = scope
	dialog.dismissable = true
	dialog.minimized = false
	app.raise(mut dialog)
	app.enforce_modal_input()
	return true
}

// modal_for runs a dialog until it closes and returns its dialog_result.
pub fn (mut app App) modal_for(mut dialog Ctl, owner ?&Ctl, options ModalOptions) int {
	scope := options.scope or { if owner == none { ModalScope.screen } else { ModalScope.window } }
	old_focus := app.focus
	if !app.begin_modal(mut dialog, owner, scope) { return -1 }
	order := dialog.modal_order
	if order == 0 { return -1 }
	$if vtk_snapshot ? {
		if app.running && !dialog.closed { app.print_snapshot() }
	} $else {
		for app.running && !dialog.closed && dialog.modal_order == order {
			app.advance(if app.driver.active { -1 } else { 20 })
		}
	}
	cancelled := !dialog.closed && dialog.modal_order != order
	if dialog.modal_order == order && same_app(dialog.app, &app) { dialog.clear_modality() }
	if old := old_focus {
		if same_ctl(old.owner_window(), app.input_window()) { app.set_focus(old) }
	}
	app.dirty = true
	return if cancelled { -1 } else { dialog.dialog_result }
}

fn (mut w Ctl) clear_modality() {
	w.modal_scope = none
	w.modal_order = 0
	w.modal_owner, w.modal_parent = none, none
}

fn (mut app App) clear_modal_dependents(w &Ctl) {
	for mut dialog in app.windows {
		if same_ctl(dialog.modal_owner, w) || same_ctl(dialog.modal_parent, w) {
			dialog.clear_modality()
			app.clear_modal_dependents(dialog)
		}
	}
}

fn (app &App) blocker(w ?&Ctl) ?&Ctl {
	mut result := ?&Ctl(none)
	mut order := u64(0)
	for d in app.windows {
		if d.modal_order <= order || !d.blocks(w) { continue }
		result, order = d, d.modal_order
	}
	return result
}

fn (w &Ctl) active_modal_scope() ?ModalScope {
	if w.closed || w.minimized { return none }
	return w.modal_scope
}

fn (app &App) start_menu_blocked() bool {
	for w in app.windows {
		scope := w.active_modal_scope() or { continue }
		if scope == .screen { return true }
	}
	return false
}

fn (d &Ctl) blocks(w ?&Ctl) bool {
	scope := d.active_modal_scope() or { return false }
	// Only a newer modal can block an active modal, even when scopes overlap.
	if w != none && w.modal_order >= d.modal_order { return false }
	return match scope {
		.window { w != none && same_ctl(d.modal_owner, w) }
		.application { w != none && d.modal_application() == w.modal_application() }
		.desktop, .screen { true }
	}
}

fn (w &Ctl) modal_application() string {
	if owner := w.modal_owner { return owner.modal_application() }
	return w.application_id
}

fn (w &Ctl) has_modal_ancestor(ancestor &Ctl) bool {
	if w == ancestor { return true }
	if owner := w.modal_owner {
		if owner.has_modal_ancestor(ancestor) { return true }
	}
	if parent := w.modal_parent {
		if !same_ctl(w.modal_owner, parent) { return parent.has_modal_ancestor(ancestor) }
	}
	return false
}

fn dialog_body(body string) &Ctl {
	mut b := box(true)
	mut text := label(body)
	b.add(mut text)
	return b
}

pub fn (mut app App) msgbox_for(owner ?&Ctl, title string, text string) {
	app.message_dialog(owner, title, text, false)
}

pub fn (mut app App) confirm_for(owner ?&Ctl, title string, text string) bool {
	return app.message_dialog(owner, title, text, true)
}

fn (mut app App) message_dialog(owner ?&Ctl, title string, text string, confirm bool) bool {
	if !app.can_own_dialog(owner) { return false }
	mut body := dialog_body(text)
	mut row := button_bar()
	mut accept := dialog_button(if confirm { ' Yes ' } else { '  OK  ' }, true)
	row.add(mut accept)
	mut focus := accept
	if confirm {
		mut decline := dialog_button(' No ', false)
		row.add(mut decline)
		focus = decline
	}
	body.add(mut row)
	mut w := app.dialog(title, mut body)
	app.set_default_button(mut w, accept)
	app.set_focus(focus)
	result := app.modal_for(mut w, owner) == 1
	app.destroy_ctl(mut w)
	return result
}

// about_app_for shows the details declared by the application.
pub fn (mut app App) about_app_for(owner ?&Ctl, info AppInfo) {
	mut lines := ['${info.name} version ${info.version}']
	if info.description != '' { lines << info.description }
	lines << 'VTK version ${version}'
	if info.author != '' { lines << 'Author: ${info.author}' }
	if info.copyright != '' { lines << 'Copyright: ${info.copyright}' }
	if info.licenses != '' { lines << 'Licenses: ${info.licenses}' }
	owner_id := if w := owner { w.application_id.trim_string_left('vtk.') } else { '' }
	id := if owner_id != '' { owner_id } else { info.name.to_lower().trim_string_left('vtk ').replace(' ', '-') }
	wide := app.large_icons() && app.work_area().h >= lines.len + icon_height + 4
	icon := app.app_icon(id, info.name, info.icon, info.icon_art, wide)
	if icon.wide() {
		lines.insert(0, icon.text() + '\n')
	} else {
		lines[0] = '${icon.text()}  ${lines[0]}'
	}
	app.msgbox_for(owner, 'About ${info.name}', lines.join('\n'))
}

pub fn (mut app App) confirm_quit() {
	if app.confirm_for(none, 'Quit', 'Close all windows?') { app.quit() }
}

pub fn (mut app App) prompt_for(owner ?&Ctl, title string, text string, initial string) ?string {
	if !app.can_own_dialog(owner) { return none }
	mut body := dialog_body(text)
	mut field := entry(initial, 0)
	field.min_w = 30
	field.expand = false
	mut row := button_bar()
	mut ok := dialog_button('  OK  ', true)
	mut cancel := dialog_button('Cancel', false)
	body.add(mut field)
	row.add(mut ok)
	row.add(mut cancel)
	body.add(mut row)
	mut w := app.dialog(title, mut body)
	app.set_default_button(mut w, ok)
	app.set_focus(field)
	accepted := app.modal_for(mut w, owner) == 1
	result := field.text()
	app.destroy_ctl(mut w)
	if !accepted { return none }
	return result
}

@[params]
pub struct ChoiceOptions {
pub:
	prompt string
}

// choice_for returns the chosen index, or -1 on dismissal.
// With a prompt, the choices are placed below it at the bottom of the dialog.
pub fn (mut app App) choice_for(owner ?&Ctl, title string, items []string, columns int, options ChoiceOptions) int {
	if !app.can_own_dialog(owner) { return -1 }
	cols := clamp(columns, 1, 64)
	mut choices := if options.prompt != '' && items.len <= cols { button_bar() } else { grid() }
	for i, text in items {
		if i / cols >= 64 { break }
		mut b := toolbutton(text)
		b.col = i % cols
		b.row = i / cols
		b.data = i
		b.changed = dialog_accept
		choices.add(mut b)
	}
	mut body := choices
	if options.prompt != '' {
		body = dialog_body(options.prompt)
		body.padding = Insets{left: 1, right: 1, top: 1, bottom: 1}
		choices.bottom = true
		body.add(mut choices)
	}
	mut w := app.dialog(title, mut body)
	result := app.modal_for(mut w, owner)
	app.destroy_ctl(mut w)
	return result
}

fn list_accept(mut c Ctl, mut app App) {
	mut list := if c.kind == .tree { &c } else { c.link or { return } }
	if list.selected_node == none { return }
	mut w := c.owner_window() or { return }
	w.dialog_result = int(list.selected_node.data)
	app.close(mut w)
}

fn list_filter(mut c Ctl, mut _ App) {
	mut list := c.link or { return }
	words := c.text().to_lower().fields()
	mut selection := ?&Ctl(none)
	for mut node in list.kids {
		text := node.caption.to_lower()
		node.hidden = words.any(!text.contains(it))
		if !node.hidden && (selection == none || same_ctl(list.selected_node, node)) {
			selection = node
		}
	}
	list.selected_node = selection
	list.scroll_hold = false
	list.invalidate_paint()
}

@[params]
pub struct ListChoiceOptions {
pub:
	focus_filter bool
}

pub fn (mut app App) list_choice_for(owner ?&Ctl, title string, items []string, selected int, options ListChoiceOptions) int {
	if !app.can_own_dialog(owner) { return -1 }
	mut body := box(true)
	mut list := tree()
	list.min_w = 54
	list.min_h = 12
	list.submit = list_accept
	for i, text in items {
		mut node := list.tree_add(none, text) or { continue }
		node.data = i
		if i == selected { list.selected_node = node }
	}
	mut search := box(false)
	mut caption := label('Filter (/)')
	mut field := entry('', 0)
	field.expand = true
	field.link = list
	field.changed = list_filter
	field.submit = list_accept
	field.keyfn = fn (mut c Ctl, e Event, mut app App) bool {
		if e.ctrl || e.alt || e.key !in [int(Key.up), int(Key.down), int(Key.page_up), int(Key.page_down)] {
			return false
		}
		mut list := c.link or { return false }
		return app.widget_key(mut list, e)
	}
	search.add(mut caption)
	search.add(mut field)
	mut apply := toolbutton('Apply')
	apply.link = list
	apply.changed = list_accept
	body.add(mut search)
	body.add(mut list)
	body.add(mut apply)
	mut w := app.dialog(title, mut body)
	w.keyfn = fn [field] (mut _ Ctl, e Event, mut app App) bool {
		if e.key != `/` || e.ctrl || e.alt { return false }
		app.set_focus(field)
		return true
	}
	app.set_focus(if options.focus_filter { field } else { list })
	result := app.modal_for(mut w, owner)
	app.destroy_ctl(mut w)
	return result
}

pub fn (mut app App) emoji_pick(owner ?&Ctl) ?string {
	items := ['😀', '😃', '😄', '😁', '😆', '😅', '😂', '🙂', '🙃', '😉', '😊',
		'😍', '🤔', '😎', '😭', '😴', '👍', '👎', '👏', '🙌', '🙏', '💪',
		'👋', '🤝', '🔥', '✨', '💡', '🎉', '🎯', '🚀', '✅', '❌', '🐱', '🐶',
		'🐧', '🐝', '🌱', '🌳', '🌻', '🍀', '🍎', '🍕', '☕', '🌍', '🏠',
		'📁', '📝', '🔗']
	at := app.choice_for(owner, 'Emoji', items, 8)
	if at < 0 { return none }
	return items[at]
}

pub fn (mut app App) history_for(owner ?&Ctl, mut editor Ctl) {
	if !app.can_own_dialog(owner) || !app.can_access(&editor) { return }
	editor.end_edit_group()
	edit := editor.edit or {
		app.notify('No edit history', 1500)
		return
	}
	mut labels := []string{}
	mut steps := []int{}
	for i := edit.undo.len - 1; i >= 0 && labels.len < 128; i-- {
		change := edit.undo[i]
		steps << -(edit.undo.len - i)
		labels << 'Undo ${-steps.last()}: ' + history_label(change)
	}
	for i := edit.redo.len - 1; i >= 0 && labels.len < 256; i-- {
		change := edit.redo[i]
		steps << edit.redo.len - i
		labels << 'Redo ${steps.last()}: ' + history_label(change)
	}
	if labels.len == 0 {
		app.notify('No edit history', 1500)
		return
	}
	at := app.list_choice_for(owner, 'History - restore through selected change', labels, 0)
	if at < 0 { return }
	for _ in 0 .. math.abs(steps[at]) {
		if steps[at] < 0 { editor.undo() } else { editor.redo() }
	}
}

fn history_label(change Change) string {
	text := if change.after == '' { 'delete ' + change.before } else { change.after }
	mut out := ''
	for r in text.runes()[..math.min(64, text.runes().len)] {
		out += if r < 32 || r == 127 { ' ' } else { r.str() }
	}
	return out
}

@[heap]
struct ColorPicker {
mut:
	sliders []&Ctl
	preview &Ctl
}

fn draw_color_preview(mut c Ctl, mut screen Screen) {
	screen.fill(c.rect(), ` `, c.value, c.value)
}

fn color_picker_changed(mut c Ctl, mut app App) {
	mut picker := c.context[ColorPicker]() or { return }
	picker.preview.value = color_rgb(picker.sliders[0].value, picker.sliders[1].value, picker.sliders[2].value)
	app.dirty = true
}

// Returns an RGB value (0xRRGGBB), or none on cancel.
pub fn (mut app App) color_pick(owner ?&Ctl, title string, rgb int) ?int {
	if !app.can_own_dialog(owner) { return none }
	mut body := box(true)
	mut r := slider(0, 255)
	r.set_value((rgb >> 16) & 255)
	mut g := slider(0, 255)
	g.set_value((rgb >> 8) & 255)
	mut b := slider(0, 255)
	b.set_value(rgb & 255)
	mut sliders := [r, g, b]
	mut preview := canvas(4, 2, draw_color_preview)
	preview.value = 0x1000000 | rgb
	picker := &ColorPicker{ sliders: sliders, preview: preview }
	for i, mut ctl in sliders {
		ctl.set_context(picker)
		ctl.changed = color_picker_changed
		mut name := label(['Red', 'Green', 'Blue'][i])
		body.add(mut name)
		body.add(mut ctl)
	}
	mut preview_row := box(false)
	mut preview_label := label('Preview:')
	preview_row.add(mut preview_label)
	preview_row.add(mut preview)
	body.add(mut preview_row)
	mut row := button_bar()
	mut ok := dialog_button('OK', true)
	mut cancel := dialog_button('Cancel', false)
	row.add(mut ok)
	row.add(mut cancel)
	body.add(mut row)
	mut w := app.dialog(title, mut body)
	app.set_default_button(mut w, ok)
	accepted := app.modal_for(mut w, owner) == 1
	result := r.value << 16 | g.value << 8 | b.value
	app.destroy_ctl(mut w)
	if !accepted { return none }
	return result
}

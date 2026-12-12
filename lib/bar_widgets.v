module vtk

import encoding.utf8
import math { max, min }

@[params]
pub struct BarWidgetOptions {
pub:
	label            string
	text             string
	default_disabled bool
	on_click         ?fn (Event, mut App)
	// Receives the Settings window so configuration dialogs can use it as their owner.
	on_configure     ?fn (&Ctl, mut App)
}

struct BarWidget {
	id string
mut:
	options       BarWidgetOptions
	columns       int
	ascii_columns int
	timer         int
}

fn valid_bar_widget_id(id string) bool {
	if id == '' { return false }
	for ch in id {
		if !ch.is_alnum() && ch !in [`.`, `-`, `_`] { return false }
	}
	return true
}

fn valid_bar_widget_text(text string) bool {
	if !utf8.validate_str(text) { return false }
	for ch in text.runes_iterator() {
		if ch < 32 || (ch >= 127 && ch < 160) { return false }
	}
	return true
}

fn (mut widget BarWidget) set_text(text string) {
	widget.options = BarWidgetOptions{ ...widget.options, text: text }
	widget.columns = text_width(text)
	widget.ascii_columns = Screen{ascii: true}.line_width(text)
}

fn (app &App) bar_widget_index(id string) int {
	for i, widget in app.bar_widgets {
		if widget.id == id { return i }
	}
	return -1
}

// register_bar_widget adds a desktop item. Use a stable, namespaced ID so the
// user's visibility preference applies when the widget is registered again.
pub fn (mut app App) register_bar_widget(id string, options BarWidgetOptions) ! {
	if !valid_bar_widget_id(id) { return error('Invalid desktop bar widget ID: ${id}') }
	if app.bar_widget_index(id) >= 0 { return error('Desktop bar widget already registered: ${id}') }
	if options.label.trim_space() == '' || !valid_bar_widget_text(options.label)
		|| !valid_bar_widget_text(options.text) {
		return error('Desktop bar widgets require a label and single-line text')
	}
	mut widget := BarWidget{ id: id, options: options }
	widget.set_text(options.text)
	app.bar_widgets << widget
	app.refresh_bar_widget_settings()
	app.invalidate_bar_widgets()
}

// unregister_bar_widget releases the widget and its callbacks. Its visibility
// preference is retained for the next registration with the same ID.
pub fn (mut app App) unregister_bar_widget(id string) bool {
	index := app.bar_widget_index(id)
	if index < 0 { return false }
	if app.bar_widgets[index].timer != 0 { app.cancel_hook(app.bar_widgets[index].timer) }
	app.bar_widgets.delete(index)
	app.refresh_bar_widget_settings()
	app.invalidate_bar_widgets()
	return true
}

// set_bar_widget_text accepts an empty string to temporarily hide the display.
// It returns false for an unknown ID or invalid single-line text.
pub fn (mut app App) set_bar_widget_text(id string, text string) bool {
	index := app.bar_widget_index(id)
	if index < 0 || !valid_bar_widget_text(text) { return false }
	if app.bar_widgets[index].options.text != text {
		app.bar_widgets[index].set_text(text)
		app.invalidate_bar_widgets()
	}
	return true
}

// set_bar_widget_click replaces the click handler. Pass none to clear it.
pub fn (mut app App) set_bar_widget_click(id string, click ?fn (Event, mut App)) bool {
	index := app.bar_widget_index(id)
	if index < 0 { return false }
	widget := app.bar_widgets[index]
	app.bar_widgets[index].options = BarWidgetOptions{ ...widget.options, on_click: click }
	app.invalidate_bar_widgets()
	return true
}

fn (app &App) bar_widget_is_enabled(widget &BarWidget) bool {
	return app.bar_widget_preferences[widget.id] or { !widget.options.default_disabled }
}

// bar_widget_enabled returns none for an ID that is not registered.
pub fn (app &App) bar_widget_enabled(id string) ?bool {
	index := app.bar_widget_index(id)
	if index < 0 { return none }
	return app.bar_widget_is_enabled(&app.bar_widgets[index])
}

// set_bar_widget_enabled returns false for an unknown ID. Use settings_save()
// to persist the preference.
pub fn (mut app App) set_bar_widget_enabled(id string, enabled bool) bool {
	current := app.bar_widget_enabled(id) or { return false }
	if current != enabled {
		app.bar_widget_preferences[id] = enabled
		app.invalidate_bar_widgets()
	}
	return true
}

fn (mut app App) invalidate_bar_widgets() {
	if app.desktop && app.bar_height() > 0 {
		if app.bar_offset > 0 {
			app.bar_offset = clamp(app.bar_offset, 0, app.bar_scroll_limit(app.bar_buttons_rect()))
		}
		if app.popup_at_bar { app.dirty = true }
		app.invalidate_area(Rect{0, app.bar_y(), app.width, 1})
	}
}

struct BarWidgetSlot {
	index int
	rect  Rect
}

struct BarWidgetSlots {
	app  &App
	left int
mut:
	index int
	right int
}

fn (app &App) bar_widget_slots() BarWidgetSlots {
	first := if app.desktop && app.bar_height() > 0 { 0 } else { app.bar_widgets.len }
	// Preserve the left controls where space permits. On narrower screens,
	// give the left controls and the status region room to remain reachable.
	left := min(9 + app.desktop_count * 3, app.width / 2)
	return BarWidgetSlots{ app: app, left: left, index: first, right: app.width }
}

fn (mut slots BarWidgetSlots) next() ?BarWidgetSlot {
	for slots.right > slots.left && slots.index < slots.app.bar_widgets.len {
		i := slots.index
		slots.index++
		widget := &slots.app.bar_widgets[i]
		ascii := slots.app.theme.ascii || slots.app.rendering.slow_terminal
		mut width := if ascii { widget.ascii_columns } else { widget.columns }
		if width <= 0 || !slots.app.bar_widget_is_enabled(widget) { continue }
		available := slots.right - slots.left
		if width > available {
			if slots.right != slots.app.width || (!ascii && !is_ascii(widget.options.text)) { continue }
			width = available
		}
		x := slots.right - width
		slots.right = max(slots.left, x - 1)
		return BarWidgetSlot{i, Rect{x, slots.app.bar_y(), width, 1}}
	}
	return none
}

fn (app &App) bar_controls_end() int {
	mut slots := app.bar_widget_slots()
	for {
		slots.next() or { return slots.right }
	}
}

fn (mut app App) draw_bar_widgets(hover bool) {
	mut slots := app.bar_widget_slots()
	for {
		slot := slots.next() or { return }
		widget := app.bar_widgets[slot.index]
		app.draw_bar_button(slot.rect, widget.options.text, 0, false, hover && widget.options.on_click != none)
	}
}

fn (app &App) bar_widget_at(x int, y int) ?BarWidgetSlot {
	mut slots := app.bar_widget_slots()
	for {
		slot := slots.next() or { return none }
		if slot.rect.contains(x, y) { return slot }
	}
}

fn (app &App) bar_widget_rect(id string) ?Rect {
	mut slots := app.bar_widget_slots()
	for {
		slot := slots.next() or { return none }
		if app.bar_widgets[slot.index].id == id { return slot.rect }
	}
}

fn (mut app App) bar_widget_mouse(e Event) bool {
	slot := app.bar_widget_at(e.x, e.y) or { return false }
	if click := app.bar_widgets[slot.index].options.on_click {
		click(e, mut app)
	}
	return true
}

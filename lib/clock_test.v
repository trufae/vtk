module vtk

import os
import time

fn clock_record(e Event, mut app App) {
	app.clipboard_set('${e.button}:${e.x}:${e.y}')
	app.notify('Clock clicked', 0)
}

fn test_clock_clicks_report_button_coordinates_and_ignore_other_mouse_events() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		app.set_bar_widget_click(desktop_clock_id, clock_record)
		app.redraw()
		x, y := app.width - 3, app.bar_y()
		for button in [MouseButton.left, .right, .middle] {
			count := app.notices.len
			app.dispatch(Event{ kind: .mouse, x: x, y: y, button: button, pressed: true })
			assert app.notices.len == count + 1
			assert app.clipboard_text() == '${button}:${x}:${y}'
			app.dispatch(Event{ kind: .mouse, x: x, y: y, button: button })
			app.dispatch(Event{ kind: .mouse, x: x, y: y, button: button, pressed: true, motion: true })
			assert app.notices.len == count + 1
		}
		for button in [MouseButton.wheel_up, .wheel_down, .wheel_left, .wheel_right, .none] {
			app.dispatch(Event{ kind: .mouse, x: x, y: y, button: button, pressed: true })
			assert app.notices.len == 3
		}
		for cx in [app.width - 6, app.width] {
			app.dispatch(Event{ kind: .mouse, x: cx, y: y, button: .left, pressed: true })
			assert app.notices.len == 3
		}
		app.set_bar_widget_enabled(desktop_clock_id, false)
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
		assert app.notices.len == 3
		app.set_bar_widget_enabled(desktop_clock_id, true)
		app.desktop = false
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
		assert app.notices.len == 3
		app.desktop = true
		app.bar_always = false
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
		assert app.notices.len == 3
	}
}

fn test_clock_clicks_match_visible_clock_on_narrow_screens_and_respect_modals() {
	for width in [1, 3, 5, 8, 10] {
		mut app := new_app()
		app.width = width
		app.set_bar_widget_click(desktop_clock_id, clock_record)
		app.redraw()
		app.dispatch(Event{ kind: .mouse, x: width - 1, y: app.bar_y(), button: .left, pressed: true })
		assert app.notices.len == 1 && app.popups.len == 0
	}
	mut app := new_app()
	app.set_bar_widget_click(desktop_clock_id, clock_record)
	mut modal := app.window('Modal', 30, 8)
	assert app.begin_modal(mut modal, none, .desktop)
	app.dispatch(Event{ kind: .mouse, x: app.width - 1, y: app.bar_y(), button: .left, pressed: true })
	assert app.notices.len == 0
}

fn test_clock_callback_can_open_a_menu_and_date_picker() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut menu := context_menu()
		menu.menu_item('Calendar', fn (mut _ Ctl, mut app App) { app.clipboard_set('Calendar') })
		app.set_bar_widget_click(desktop_clock_id, fn [menu] (e Event, mut app App) { app.open_menu(menu, e.x, e.y) })
		app.dispatch(Event{ kind: .mouse, x: app.width - 2, y: app.bar_y(), button: .right, pressed: true })
		assert app.popups.len == 1
		p := app.popups[0]
		assert p.x >= 0 && p.x + p.w <= app.width
		assert !p.rect().contains(p.x, app.bar_y())
		app.dispatch(Event{ key: int(Key.enter) })
		assert app.clipboard_text() == 'Calendar'
	}
	mut app := new_app()
	app.window('Desktop', 30, 12)
	app.set_bar_widget_click(desktop_clock_id, fn (_ Event, mut app App) {
		if date := app.date_pick(app.top_window(), 'Calendar', time.Time{ year: 2024, month: 2, day: 28 }) {
			app.clipboard_set(picker_date_text(date))
		}
	})
	app.after(0, fn (mut app App) {
		app.dispatch(Event{ key: int(Key.right) })
		app.dispatch(Event{ key: int(Key.enter) })
	})
	app.dispatch(Event{ kind: .mouse, x: app.width - 2, y: app.bar_y(), button: .left, pressed: true })
	assert app.clipboard_text() == '2024-02-29' && app.windows.len == 1
}

fn test_clock_menu_follows_the_bar_during_resize() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		app.dispatch(Event{ kind: .mouse, x: app.width - 2, y: app.bar_y(), button: .right, pressed: true })
		assert app.popups.len == 1
		p := app.popups[0]
		app.dispatch(Event{ kind: .resize, width: 120, height: 36 })
		assert p.x + p.w == 120
		assert if bar_top { p.y == 1 } else { p.y + p.h == 35 }
		app.set_bar_widget_enabled(desktop_clock_id, false)
		app.redraw()
		assert app.popups.len == 0
	}
}

fn test_clock_migrates_visibility_and_saves_format() ! {
	path := os.join_path(os.temp_dir(), 'vtk-clock-preferences-${os.getpid()}.ini')
	defer {
		os.rm(path) or {}
		os.rm(path + '.lock') or {}
	}
	os.write_file(path, '[vtk]\nbar_clock = 0\n')!
	mut app := new_app()
	app.settings_file(path)
	app.settings_load()!
	assert app.bar_widget_enabled(desktop_clock_id) == ?bool(false)
	assert app.clock_text(time.Time{hour: 0, minute: 5}) == '00:05'

	app.settings_dialog()
	mut settings := app.top_window() or { panic('expected Settings') }
	body := settings.kids[0]
	mut strip := body.kids[0]
	widgets := strip.kids.map(it.text()).index('Bar widgets')
	assert widgets >= 0
	strip.set_value(widgets)
	form := strip.kids[widgets].kids[0].kids[0]
	option := form.kids[0].kids[0]
	assert option.text() == 'Clock' && option.value == 0
	app.after(0, fn (mut app App) {
		dialog := app.top_window() or { panic('expected Clock format') }
		assert dialog.text() == 'Clock format'
		app.set_focus(dialog.kids[0].kids[0])
		app.dispatch(Event{key: int(Key.space)})
		app.set_focus(dialog.default_button or { panic('expected OK button') })
		app.dispatch(Event{key: int(Key.enter)})
	})
	form.kids[0].kids[1].fire()
	body.kids.last().kids[0].fire()
	app.close(mut settings)

	mut restored := new_app()
	restored.settings_file(path)
	restored.settings_load()!
	assert restored.bar_widget_enabled(desktop_clock_id) == ?bool(false)
	assert restored.clock_text(time.Time{hour: 0, minute: 5}) == '12:05 AM'
	assert restored.clock_text(time.Time{hour: 12, minute: 5}) == '12:05 PM'
	assert !os.read_file(path)!.contains('\nbar_clock =')
	os.write_file(path, '[vtk]\nbar_widget.vtk.clock = 1\nbar_clock = 0\n')!
	restored.settings_load()!
	assert restored.bar_widget_enabled(desktop_clock_id) == ?bool(true)
	restored.settings_reset()!
	assert restored.clock_text(time.Time{hour: 23, minute: 5}) == '23:05'
}

fn test_unregistering_the_clock_cancels_its_update() ! {
	mut app := new_app()
	assert app.hooks.len == 1
	assert app.unregister_bar_widget(desktop_clock_id)
	assert app.hooks.len == 0
	app.register_bar_widget(desktop_clock_id, label: 'Custom clock', text: 'fixed')!
	app.update_clock_text(time.now())
	assert app.bar_widgets[0].options.text == 'fixed'
}

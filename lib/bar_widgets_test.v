module vtk

import os

fn bar_widget_press(mut app App, x int, button MouseButton) {
	app.dispatch(Event{ kind: .mouse, x: x, y: app.bar_y(), button: button, pressed: true })
}

fn test_bar_widgets_draw_right_aligned_and_share_hit_geometry() ! {
	for bar_top in [false, true] {
		mut app := new_app()
		app.set_bar_widget_enabled(desktop_clock_id, false)
		app.bar_top = bar_top
		app.register_bar_widget('demo.power', label: 'Power', text: '界9', on_click: fn (e Event, mut app App) {
			app.clipboard_set(e.button.str())
			app.unregister_bar_widget('demo.power')
		})!
		app.register_bar_widget('demo.network', label: 'Network', text: 'NET')!
		mut w := app.window('A long window title that takes up quite a bit of room on the desktop bar', 40, 4)
		app.redraw()
		at := app.bar_y() * app.width + app.width - 7
		assert app.screen.cells[at .. at + 7].map(it.glyph).join('') == 'NET 界9'
		assert app.screen.cells[at + 5].continuation
		assert app.bar_buttons_rect().w == app.width - 20
		bar_widget_press(mut app, app.width - 2, .wheel_up)
		assert app.clipboard_text() == ''
		assert app.set_fullscreen(mut w, true)
		bar_widget_press(mut app, app.width - 2, .left)
		assert app.clipboard_text() == ''
		assert app.set_fullscreen(mut w, false)
		bar_widget_press(mut app, app.width - 2, .middle)
		assert app.clipboard_text() == 'middle'
		assert app.bar_widget_enabled('demo.power') == none
		assert app.set_bar_widget_text('demo.network', '')
		app.redraw()
		assert app.bar_buttons_rect().w == app.width - 12
	}
}

fn test_custom_bar_menu_follows_the_widget_on_resize() ! {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		app.set_bar_widget_enabled(desktop_clock_id, false)
		mut menu := context_menu()
		menu.menu_item('Action', fn (mut _ Ctl, mut app App) { app.clipboard_set('chosen') })
		app.register_bar_widget('demo.menu', label: 'Demo', text: 'MENU', on_click: fn [menu] (e Event, mut app App) {
			app.open_menu(menu, e.x, e.y)
		})!
		bar_widget_press(mut app, app.width - 2, .right)
		assert app.popups.len == 1
		p := app.popups[0]
		app.dispatch(Event{ kind: .resize, width: 120, height: 36 })
		assert p.x + p.w == 120
		assert if bar_top { p.y == 1 } else { p.y + p.h == 35 }
		app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 1, button: .left, pressed: true })
		assert app.clipboard_text() == 'chosen'
	}
}

fn test_bar_widgets_validate_and_clip_without_covering_desktop_controls() ! {
	mut app := new_app()
	app.set_bar_widget_enabled(desktop_clock_id, false)
	app.width = 15
	app.register_bar_widget('demo.short', label: 'Short', text: '界')!
	app.register_bar_widget('demo.wide', label: 'Wide', text: '界界界界界界界界界界')!
	app.register_bar_widget('demo.short', label: 'Duplicate') or {
		assert err.msg().contains('already registered')
	}
	app.register_bar_widget('bad=id', label: 'Invalid') or {
		assert err.msg().contains('Invalid desktop bar widget ID')
	}
	assert app.bar_widgets.len == 3
	assert !app.set_bar_widget_text('demo.short', 'x\ny')
	assert !app.set_bar_widget_text('demo.short', '\x1b')
	assert !app.set_bar_widget_text('unknown', 'text')
	assert !app.set_bar_widget_enabled('unknown', true)
	app.redraw()
	at := app.bar_y() * app.width
	assert app.screen.cells[at .. at + app.width].map(it.glyph).join('') == '[Start] [1]  界'
	app.rendering = RenderOptions{ slow_terminal: true }
	app.redraw()
	assert !app.screen.cells[at + app.width - 1].continuation
	assert app.bar_buttons_rect().w == 1
	app.fini()
	assert app.bar_widget_enabled('demo.short') == none
}

fn test_bar_widget_preferences_survive_loading_before_registration_and_reset() ! {
	path := os.join_path(os.temp_dir(), 'vtk-bar-widgets-${os.getpid()}.ini')
	defer {
		os.rm(path) or {}
		os.rm(path + '.lock') or {}
	}
	mut first := new_app()
	first.settings_file(path)
	first.register_bar_widget('demo.power', label: 'Power', text: 'PWR')!
	first.register_bar_widget('demo.network', label: 'Network', default_disabled: true)!
	assert first.set_bar_widget_enabled('demo.power', false)
	assert first.set_bar_widget_enabled('demo.network', true)
	assert first.unregister_bar_widget('demo.network')
	assert !first.unregister_bar_widget('demo.network')
	first.settings_save()!

	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load()!
	assert loaded.bar_widget_enabled('demo.power') == none
	loaded.settings_save()!
	loaded.register_bar_widget('demo.power', label: 'Power')!
	loaded.register_bar_widget('demo.network', label: 'Network', default_disabled: true)!
	assert loaded.bar_widget_enabled('demo.power') == ?bool(false)
	assert loaded.bar_widget_enabled('demo.network') == ?bool(true)
	loaded.settings_reset()!
	assert loaded.bar_widget_enabled('demo.power') == ?bool(true)
	assert loaded.bar_widget_enabled('demo.network') == ?bool(false)
}

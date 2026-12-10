module vtk

import os

fn test_explicit_modal_scopes_control_window_and_desktop_input() {
	for scope in [ModalScope.window, .application, .desktop, .screen] {
		mut app := new_app()
		defer { app.fini() }
		app.set_desktop_count(2)
		app.register('Test launcher', fn (mut app App) { app.clipboard_set('launched') })
		mut owner := app.window('Owner', 24, 6, application_id: 'editor')
		mut peer := app.window('Peer', 24, 6, application_id: 'editor')
		mut other := app.window('Peer', 24, 6, application_id: 'browser')
		mut remote := app.window('Remote', 24, 6, application_id: 'editor')
		assert app.move_window_to_desktop(mut remote, 2)
		mut dialog := app.window('Dialog', 24, 6)
		mut owner_field := entry('', 0)
		mut peer_field := entry('', 0)
		mut other_field := entry('', 0)
		mut remote_field := entry('', 0)
		owner.add(mut owner_field)
		peer.add(mut peer_field)
		other.add(mut other_field)
		remote.add(mut remote_field)
		app.set_focus(owner_field)
		app.after(0, fn [scope, owner, peer, other, remote] (mut app App) {
			mut modal := app.top_window() or { panic('expected modal window') }
			assert (modal.get_modal_scope() or { panic('expected modal scope') }) == scope
			assert same_ctl(modal.get_modal_owner(), owner)
			desktop_locked := scope in [.desktop, .screen]
			for i, w in [owner, peer, other] {
				blocked := i == 0 || desktop_locked || (i == 1 && scope == .application)
				app.set_focus(w.kids[0])
				app.dispatch(Event{key: int(`x`)})
				assert (w.kids[0].text() == '') == blocked
			}
			for trigger in [
				Event{kind: .mouse, button: .left, pressed: true, x: 1, y: app.bar_y()},
				Event{key: int(Key.escape), ctrl: true},
				Event{key: int(Key.f10), ctrl: true},
				Event{key: int(`a`), alt: true},
			] {
				app.dispatch(trigger)
				assert (app.app_popup == none) == (scope == .screen)
				if scope != .screen { app.dispatch(Event{key: int(Key.enter)}) }
				assert app.popups.len == 0
			}
			assert (app.clipboard_text() == 'launched') == (scope != .screen)
			app.dispatch(Event{kind: .mouse, button: .right, pressed: true, x: app.width - 1, y: 1})
			assert (app.popups.len == 0) == desktop_locked
			app.close_popups()
			assert app.switch_desktop(2) == !desktop_locked
			if !desktop_locked {
				assert app.get_active_desktop() == 2
				app.dispatch(Event{kind: .paste, text: 'remote input'})
				assert (remote.kids[0].text() == '') == (scope == .application)
				app.dispatch(Event{kind: .mouse, button: .left, pressed: true, x: remote.x, y: remote.y})
				assert app.get_active_desktop() == if scope == .application { 1 } else { 2 }
			}
			modal.dialog_result = 1
			assert app.close(mut modal)
		})
		assert app.modal_for(mut dialog, owner, scope: scope) == 1
		assert dialog.get_modal_scope() == none && dialog.get_modal_owner() == none
		app.dispatch(Event{key: int(Key.escape), ctrl: true})
		assert app.app_popup != none
		app.close_popups()
		assert app.switch_desktop(1)
		app.set_focus(owner_field)
		app.dispatch(Event{key: int(`x`)})
		assert owner_field.text() == 'x'
	}
}

fn test_ownerless_application_modal_blocks_new_windows_and_supports_nested_dialogs() {
	mut app := new_app()
	defer { app.fini() }
	mut document := app.window('Document', 30, 8, application_id: 'editor')
	mut outside := app.window('Outside', 30, 8)
	mut body := box(true)
	mut dialog := app.dialog('Application modal', mut body, application_id: 'editor')
	app.after(0, fn [mut document, mut outside] (mut app App) {
		mut outer := app.top_window() or { panic('expected application modal') }
		assert outer.get_modal_owner() == none
		mut peer := app.window('New editor window', 30, 8, application_id: 'editor')
		app.always_on_top(mut peer, true)
		assert same_ctl(app.top_window(), outer)
		app.raise(mut outside)
		// The pinned peer and its modal remain stacked together.
		assert app.blocker(outside) == none
		app.always_on_top(mut peer, false)
		app.raise(mut outside)
		assert same_ctl(app.top_window(), outside)
		mut nested := app.window('Window modal', 24, 6)
		app.after(0, fn [outer, mut document] (mut app App) {
			mut inner := app.top_window() or { panic('expected window modal') }
			assert same_ctl(app.blocker(document), outer) && same_ctl(app.blocker(outer), inner)
			app.raise(mut document)
			assert same_ctl(app.top_window(), inner)
			assert app.close(mut inner)
		})
		app.modal_for(mut nested, outer, scope: .window)
		assert same_ctl(app.blocker(peer), outer)
		assert app.close(mut outer)
	})
	app.modal_for(mut dialog, none, scope: .application)
	assert app.blocker(document) == none
}

fn test_detaching_modal_owner_releases_scope_and_ends_the_dialog_loop() {
	mut app := new_app()
	defer { app.fini() }
	mut owner := app.window('Owner', 30, 8)
	mut dialog := app.window('Modal', 24, 6)
	app.after(0, fn [mut owner] (mut _ App) { owner.detach() })
	app.after(150, fn (mut app App) { app.quit() })
	dialog.dialog_result = 7
	assert app.modal_for(mut dialog, owner, scope: .application) == -1
	assert dialog.get_modal_scope() == none && dialog.get_modal_owner() == none && app.is_running()
}

fn close_nested_modal(mut app App) {
	mut child := app.top_window() or { panic('expected a window') }
	assert child.is_modal() && child.modal_parent != none
	assert same_ctl(app.blocker(child.modal_parent), child)
	assert same_ctl(app.blocker(app.windows[0]), child)
	app.dispatch(Event{key: int(Key.escape), ctrl: true})
	assert app.app_popup == none
	app.close(mut child)
}

fn check_settings_modality(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	assert settings.text() == 'Settings' && settings.modal_owner == none
	assert (settings.get_modal_scope() or { panic('expected modal scope') }) == .screen
	assert app.drag == none && app.scroll_drag == none && app.placement == none
	assert app.popups.len == 0
	app.redraw()
	for w in app.windows {
		if w == settings { continue }
		assert same_ctl(app.blocker(w), settings)
		app.set_focus(w.kids[0])
		assert same_ctl((app.focus or { panic('expected focus') }).owner_window(), settings)
		// Even stale focus from application callbacks cannot route input behind it.
		app.focus = w.kids[0]
		app.dispatch(Event{ key: int(`x`) })
		app.focus = w.kids[0]
		app.dispatch(Event{ kind: .paste, text: 'paste' })
		assert w.kids[0].text() == 'unchanged'
		app.drag = w.kids[0]
		app.dispatch(Event{ kind: .mouse, x: w.x, y: w.y, button: .left, pressed: true, motion: true })
		assert app.drag == none && same_ctl((app.focus or { panic('expected focus') }).owner_window(), settings)
	}
	mut created := app.window('New window', 24, 6)
	mut field := entry('unchanged', 0)
	created.add(mut field)
	assert same_ctl(app.blocker(created), settings)
	assert same_ctl(app.top_window(), settings), '${app.windows}'
	assert app.bar_windows().last() == created
	app.always_on_top(mut created, true)
	app.set_focus(field)
	assert same_ctl(app.top_window(), settings) && same_ctl((app.focus or { panic('expected focus') }).owner_window(), settings)
	app.dispatch(Event{ key: int(Key.tab), ctrl: true })
	app.dispatch(Event{ key: int(`a`), alt: true })
	app.dispatch(Event{ key: int(`o`), ctrl: true })
	app.app_menu(0, app.height - 1)
	app.window_menu(mut created, 0, 0)
	assert app.popups.len == 0 && same_ctl(app.top_window(), settings)
	app.minimize(mut settings)
	assert !settings.minimized && same_ctl(app.blocker(created), settings)
	mut nested := app.window('Nested desktop modal', 24, 6)
	app.after(0, close_nested_modal)
	app.modal_for(mut nested, none, scope: .desktop)
	assert same_ctl(app.blocker(created), settings) && same_ctl(app.top_window(), settings)
	app.close(mut created)
	app.close(mut settings)
}

fn test_settings_blocks_existing_new_windows_and_stale_input() {
	mut app := new_app()
	mut one := app.window('One', 30, 8)
	mut first := entry('unchanged', 0)
	one.add(mut first)
	mut two := app.window('Two', 30, 8)
	mut second := entry('unchanged', 0)
	two.add(mut second)
	app.set_focus(second)
	app.drag = first
	app.scroll_drag = first
	app.begin_placement(mut one, false)
	mut menu := two.add_menu('Menu')
	menu.menu_item('Action', dialog_accept)
	app.open_menu(menu, 0, 0)
	assert app.popups.len == 1
	app.after(0, check_settings_modality)
	app.settings_dialog()
	assert app.blocker(one) == none && app.blocker(two) == none
	assert same_ctl(app.focus, second)
	app.set_focus(first)
	app.dispatch(Event{ key: int(`x`) })
	assert first.text() == 'unchangedx'
}

fn select_settings_tab(body &Ctl, title string) &Ctl {
	mut strip := body.kids[0]
	for i, page in strip.kids {
		if page.text() != title { continue }
		strip.set_value(i)
		return page.kids[0]
	}
	panic('Missing Settings tab: ${title}')
}

fn check_settings_bar_position(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Desktop').kids[0]
	options := form.kids.filter(it.kind == .checkbox && it.text() == 'Window bar at top')
	assert options.len == 1
	assert form.kids.filter(it.kind == .checkbox).len == 1
	option := options[0]
	buttons := body.kids.last().kids
	app.set_focus(option)
	app.dispatch(Event{ key: int(Key.space) })
	assert app.bar_top && !app.settings_saved()
	app.redraw()
	assert app.bar_top && settings.y >= 1
	assert app.screen.cells[..7].map(it.glyph).join('') == '[Start]'
	app.set_focus(buttons[0]) // Save
	app.dispatch(Event{ key: int(Key.enter) })
	mut loaded := new_app()
	loaded.settings_file(app.settings_filename())
	loaded.settings_load() or { panic(err) }
	assert loaded.bar_top
	app.set_focus(buttons[1]) // Reset
	app.dispatch(Event{ key: int(Key.enter) })
	assert !app.bar_top && option.value == 0 && !app.settings_saved()
	app.close(mut settings)
}

fn test_settings_applies_saves_and_resets_bar_position() {
	path := os.join_path(os.temp_dir(), 'vtk-bar-settings-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	app.after(0, check_settings_bar_position)
	app.settings_dialog()
}

fn check_settings_mouse_cursor_transparency(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Input').kids[0]
	option := form.kids.filter(it.kind == .checkbox && it.text() == 'Transparent block mouse cursor')[0]
	buttons := body.kids.last().kids
	assert option.value == 0
	app.set_focus(option)
	app.dispatch(Event{ key: int(Key.space) })
	assert app.mouse_cursor.enabled && app.mouse_cursor.transparent
	buttons[0].fire() // Save
	mut loaded := new_app()
	loaded.settings_file(app.settings_filename())
	loaded.settings_load() or { panic(err) }
	assert loaded.mouse_cursor.enabled && loaded.mouse_cursor.transparent
	buttons[1].fire() // Reset
	assert !app.mouse_cursor.enabled && !app.mouse_cursor.transparent
	assert option.value == 0 && !app.settings_saved()
	app.close(mut settings)
}

fn test_settings_applies_saves_and_resets_mouse_cursor_transparency() {
	path := os.join_path(os.temp_dir(), 'vtk-mouse-cursor-settings-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	os.write_file(path, '[vtk]\nmouse_cursor = 1\n') or { panic(err) }
	mut app := new_app()
	app.settings_file(path)
	app.settings_load() or { panic(err) }
	assert app.mouse_cursor.enabled && !app.mouse_cursor.transparent
	app.after(0, check_settings_mouse_cursor_transparency)
	app.settings_dialog()
}

fn check_settings_wheel_lines(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Input').kids[0]
	fields := form.kids.filter(it.kind == .grid)[0]
	mut option := fields.kids.filter(it.kind == .entry && it.row == 2)[0]
	buttons := body.kids.last().kids
	assert option.text() == '1'
	assert option.replace_range(0, 1, '4')
	assert app.wheel_lines == 4
	assert option.replace_range(0, 1, '0')
	assert app.wheel_lines == 4
	mut move := fields.kids.filter(it.kind == .entry && it.row == 0)[0]
	assert move.replace_range(0, move.text().len, 'Ctrl+F5')
	assert app.move_key == (parse_binding('Ctrl+F5') or { panic(err) })
	assert move.replace_range(0, move.text().len, app.resize_key.str())
	assert app.move_key != app.resize_key
	assert move.replace_range(0, move.text().len, app.move_key.str())
	assert option.replace_range(0, 1, '4')
	buttons[0].fire() // Save
	mut loaded := new_app()
	loaded.settings_file(app.settings_filename())
	loaded.settings_load() or { panic(err) }
	assert loaded.wheel_lines == 4 && loaded.move_key == app.move_key
	buttons[1].fire() // Reset
	assert app.wheel_lines == 1 && option.text() == '1' && !app.settings_saved()
	app.close(mut settings)
}

fn test_settings_applies_saves_and_resets_wheel_lines() ! {
	path := os.join_path(os.temp_dir(), 'vtk-wheel-settings-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	app.after(0, check_settings_wheel_lines)
	app.settings_dialog()
	os.write_file(path, '[vtk]\nterminal_wheel_lines = 3\n')!
	app.settings_load()!
	assert app.wheel_lines == 3
	os.write_file(path, '[vtk]\nwheel_lines = 4\nterminal_wheel_lines = 3\n')!
	app.settings_load()!
	assert app.wheel_lines == 4
}

fn change_settings_window_buttons(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Appearance').kids[0]
	option := form.kids.filter(it.kind == .checkbox && it.text() == 'macOS window buttons')[0]
	buttons := body.kids.last().kids
	assert option.value == int(app.macos_buttons)
	if !app.macos_buttons {
		app.set_focus(option)
		app.dispatch(Event{ key: int(Key.space) })
		assert app.macos_buttons
		app.redraw()
		at := settings.y * app.width + settings.x + 1
		assert app.screen.cells[at .. at + 3].map(it.glyph).join('') == '[■]'
		app.set_focus(buttons[0]) // Save
		app.dispatch(Event{ key: int(Key.enter) })
	} else {
		app.set_focus(buttons[1]) // Reset
		app.dispatch(Event{ key: int(Key.enter) })
		assert !app.macos_buttons && option.value == 0 && !app.settings_saved()
	}
	app.close(mut settings)
}

fn test_settings_applies_saves_reopens_and_resets_macos_window_buttons() {
	path := os.join_path(os.temp_dir(), 'vtk-window-buttons-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	// Existing settings files keep the default layout.
	os.write_file(path, '[vtk]\nbar_top = 1\n') or { panic(err) }
	app.settings_load() or { panic(err) }
	assert !app.macos_buttons
	app.after(0, change_settings_window_buttons)
	app.settings_dialog()
	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load() or { panic(err) }
	assert loaded.macos_buttons
	loaded.after(0, change_settings_window_buttons)
	loaded.settings_dialog()
}

fn choose_settings_desktop_color(mut app App) {
	mut picker := app.top_window() or { panic('expected a window') }
	assert picker.text() == 'Desktop background' && (picker.modal_owner or { panic('expected modal owner') }).text() == 'Settings'
	mut sliders := picker.kids[0].kids.filter(it.kind == .slider)
	assert sliders.map(it.value) == [12, 34, 56]
	preview := picker.kids[0].kids[6].kids[1]
	app.redraw()
	assert app.screen.cells[preview.y * app.width + preview.x].bg == color_rgb(12, 34, 56)
	for i, mut slider in sliders { slider.set_value([65, 43, 21][i]) }
	app.redraw()
	assert app.screen.cells[preview.y * app.width + preview.x].bg == color_rgb(65, 43, 21)
	app.set_focus(picker.default_button or { panic('expected a default button') })
	app.dispatch(Event{ key: int(Key.enter) })
}

fn change_settings_appearance(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Appearance').kids[0]
	theme := form.kids[1].kids[1]
	gradient := form.kids.filter(it.text() == 'Gradient window titles')[0]
	buttons := body.kids.last().kids
	app.redraw()
	assert form.kids[0].text() == '' && theme.y == form.y + 1
	assert theme.w == theme.pw && theme.x + theme.w < form.x + form.w
	assert theme.value == int(Preset.dark)
	app.set_focus(gradient)
	app.dispatch(Event{ key: int(Key.space) })
	assert app.title_gradient && app.theme.desk_bg == color_rgb(12, 34, 56)
	assert form.kids.all(it.kind != .box || !it.kids.any(it.text() == 'Desktop background:'))
	desktop_form := select_settings_tab(body, 'Desktop').kids[0]
	desktop := desktop_form.kids[1].kids[0]
	app.after(0, choose_settings_desktop_color)
	app.set_focus(desktop)
	app.dispatch(Event{ key: int(Key.enter) })
	assert app.title_gradient && app.theme.desk_bg == color_rgb(65, 43, 21)
	assert app.theme.bg == theme_preset(.dark).bg
	app.redraw()
	assert app.screen.cells[0].bg == app.theme.desk_bg
	swatch := desktop_form.kids[2]
	assert app.screen.cells[swatch.y * app.width + swatch.x].bg == app.theme.desk_bg
	app.set_focus(buttons[0])
	app.dispatch(Event{ key: int(Key.enter) })
	app.close(mut settings)
}

fn check_saved_settings_appearance_and_reset(mut app App) {
	mut settings := app.top_window() or { panic('expected a window') }
	body := settings.kids[0]
	form := select_settings_tab(body, 'Appearance').kids[0]
	theme := form.kids[1].kids[1]
	gradient := form.kids.filter(it.text() == 'Gradient window titles')[0]
	buttons := body.kids.last().kids
	assert theme.value == int(Preset.dark) && gradient.value == 1
	assert app.title_gradient && app.theme.desk_bg == color_rgb(65, 43, 21)
	app.set_focus(theme)
	app.dispatch(Event{ key: int(Key.down) })
	app.dispatch(Event{ key: int(Key.down) })
	app.dispatch(Event{ key: int(Key.enter) })
	assert app.theme == theme_preset(.light)
	app.set_focus(theme)
	app.dispatch(Event{ key: int(Key.down) })
	for _ in int(Preset.light) .. int(Preset.wineight) { app.dispatch(Event{ key: int(Key.down) }) }
	app.dispatch(Event{ key: int(Key.enter) })
	assert theme.kids[theme.value].text() == 'wineight' && gradient.value == 1
	assert app.theme == theme_preset(.wineight) && app.title_gradient
	app.set_focus(buttons[1])
	app.dispatch(Event{ key: int(Key.enter) })
	assert app.theme == theme_default() && !app.title_gradient && gradient.value == 0
	assert theme.value == int(Preset.ansi)
	assert !app.settings_saved()
	app.close(mut settings)
}

fn test_settings_appearance_color_picker_save_reopen_and_reset() {
	path := os.join_path(os.temp_dir(), 'vtk-appearance-settings-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	app.theme = theme_preset(.dark)
	app.theme.desk_bg = color_rgb(12, 34, 56)
	app.after(0, change_settings_appearance)
	app.settings_dialog()
	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load() or { panic(err) }
	assert loaded.theme == app.theme && loaded.title_gradient
	loaded.after(0, check_saved_settings_appearance_and_reset)
	loaded.settings_dialog()
}

fn test_settings_applies_saves_reopens_and_resets_window_borders() ! {
	path := os.join_path(os.temp_dir(), 'vtk-window-borders-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	app.after(0, fn (mut app App) {
		mut settings := app.top_window() or { panic('expected Settings') }
		body := settings.kids[0]
		form := select_settings_tab(body, 'Appearance').kids[0]
		border := form.kids[2].kids[1]
		assert form.kids[2].kids[0].text() == 'Window borders:'
		assert border.kids.map(it.text()) == ['Double line', 'Single line', 'No border', 'Thin Braille']
		assert border.value == int(WindowBorderStyle.double)
		app.set_focus(border)
		for _ in 0 .. 4 { app.dispatch(Event{key: int(Key.down)}) }
		app.dispatch(Event{key: int(Key.enter)})
		assert app.window_border == .braille && !app.settings_saved()
		app.redraw()
		assert app.screen.cells[(settings.y + 1) * app.width + settings.x].glyph == '⡇'
		body.kids.last().kids[0].fire()
		app.close(mut settings)
	})
	app.settings_dialog()
	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load()!
	assert loaded.window_border == .braille
	loaded.after(0, fn (mut app App) {
		mut settings := app.top_window() or { panic('expected Settings') }
		body := settings.kids[0]
		border := select_settings_tab(body, 'Appearance').kids[0].kids[2].kids[1]
		assert border.value == int(WindowBorderStyle.braille)
		body.kids.last().kids[1].fire()
		assert app.window_border == .double && border.value == int(WindowBorderStyle.double)
		assert !app.settings_saved()
		app.close(mut settings)
	})
	loaded.settings_dialog()
}

fn test_settings_scrolls_in_a_short_terminal_with_buttons_fixed_below() {
	mut app := new_app()
	app.dispatch(Event{ kind: .resize, width: 60, height: 9 })
	app.after(0, fn (mut app App) {
		settings := app.top_window() or { panic('expected settings') }
		body := settings.kids[0]
		strip := body.kids[0]
		assert strip.kids.map(it.text()) == ['Appearance', 'Desktop', 'Input', 'Bar widgets']
		app.redraw()
		assert strip.tab_style == .classic && strip.tab_header_rows() == 2
		input := strip.kids[2]
		app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, x: input.tab_x, y: strip.y })
		assert strip.value == 2 && strip.kids[0].hidden && !input.hidden
		viewport := input.kids[0]
		form := viewport.kids[0]
		fields := form.kids.filter(it.kind == .grid)[0]
		wheel_step := fields.kids.filter(it.kind == .entry && it.row == 2)[0]
		buttons := body.kids.last().kids
		app.dispatch(Event{ kind: .resize, width: 60, height: 6 })
		app.redraw()
		footer_y := buttons[0].y
		assert viewport.kind == .scroll && viewport.h > 0 && viewport.h < form.ph
		assert strip.y + 1 == viewport.y && viewport.y + viewport.h == footer_y && wheel_step.y >= footer_y
		assert buttons.map(it.text()) == ['Save', 'Reset', 'Close']
		app.dispatch(Event{ kind: .mouse, button: .wheel_down, pressed: true, x: viewport.x, y: viewport.y })
		app.redraw()
		assert viewport.top == 1
		for _ in 0 .. form.ph {
			app.dispatch(Event{ key: int(Key.tab) })
			app.redraw()
			focused := app.focus or { panic('expected a focused control') }
			assert focused == strip || viewport.rect().contains(focused.x, focused.y)
			if focused == wheel_step { break }
		}
		assert same_ctl(app.focus, wheel_step) && same_ctl(settings.hit(wheel_step.x, wheel_step.y), wheel_step)
		assert viewport.top == form.ph - viewport.h
		label_start := wheel_step.y * app.width + fields.x
		assert app.screen.cells[label_start .. label_start + 'Mouse wheel step'.len].map(it.glyph).join('') == 'Mouse wheel step'
		for b in buttons {
			assert b.y == footer_y && app.work_area().contains(b.x + b.w - 1, b.y)
			assert same_ctl(settings.hit(b.x, b.y), b)
		}
		close := buttons.last()
		app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, x: close.x, y: close.y })
		assert settings.closed
	})
	app.settings_dialog()
}

fn test_settings_bar_widgets_change_visibility_and_run_owned_configuration() ! {
	path := os.join_path(os.temp_dir(), 'vtk-widget-panel-${os.getpid()}.ini')
	defer {
		os.rm(path) or {}
		os.rm(path + '.lock') or {}
	}
	mut app := new_app()
	app.settings_file(path)
	app.unregister_bar_widget(desktop_clock_id)
	app.register_bar_widget('demo.power', label: 'Power', text: 'BAT', on_configure: fn (owner &Ctl, mut app App) {
		app.after(0, fn (mut app App) {
			prompt := app.top_window() or { panic('expected prompt') }
			assert prompt.text() == 'Power options'
			assert prompt.modal_owner != none && prompt.modal_owner.text() == 'Settings'
			app.dispatch(Event{ key: int(Key.enter) })
		})
		if text := app.prompt_for(owner, 'Power options', 'Text', 'Updated') {
			app.set_bar_widget_text('demo.power', text)
		}
	})!
	app.after(0, fn (mut app App) {
		mut settings := app.top_window() or { panic('expected settings') }
		body := settings.kids[0]
		form := select_settings_tab(body, 'Bar widgets').kids[0]
		buttons := body.kids.last().kids
		app.set_focus(form.kids[0].kids[0])
		app.dispatch(Event{ key: int(Key.space) })
		assert form.kids[0].kids[0].value == 0
		assert app.bar_widget_enabled('demo.power') == ?bool(false)
		app.register_bar_widget('demo.network', label: 'Network', text: 'NET') or { panic(err) }
		assert form.kids.map(it.kids[0].text()) == ['Power', 'Network']
		assert form.kids[0].kids[0].value == 0
		assert form.kids[1].kids.len == 1
		assert !app.settings_saved()
		form.kids[0].kids[1].fire()
		assert app.bar_widgets[app.bar_widget_index('demo.power')].options.text == 'Updated'
		buttons[0].fire()
		mut loaded := new_app()
		loaded.settings_file(app.settings_filename())
		loaded.settings_load() or { panic(err) }
		loaded.register_bar_widget('demo.power', label: 'Power') or { panic(err) }
		assert loaded.bar_widget_enabled('demo.power') == ?bool(false)
		buttons[1].fire()
		assert app.bar_widget_enabled('demo.power') == ?bool(true)
		assert form.kids[0].kids[0].value == 1
		assert app.unregister_bar_widget('demo.power')
		assert form.kids.map(it.kids[0].text()) == ['Network']
		app.close(mut settings)
	})
	app.settings_dialog()
}

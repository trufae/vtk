module vtk

fn app_button_click(mut app App) {
	app.dispatch(Event{ kind: .mouse, x: 2, y: app.bar_y(), button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: 2, y: app.bar_y(), button: .left })
}

fn test_app_menu_opens_above_button_and_click_toggles_it() {
	mut app := new_app()
	app.redraw()
	app_button_click(mut app)
	assert app.popups.len == 1
	p := app.popups[0]
	assert same_ctl(app.app_popup, p)
	assert p.y + p.h == app.height - 1
	assert !p.rect().contains(2, app.height - 1)
	app.redraw()
	assert app.screen.cells[(app.height - 1) * app.width..(app.height - 1) * app.width + 7].map(it.glyph).join('') == '[Start]'
	app_button_click(mut app)
	assert app.popups.len == 0 && app.app_popup == none
	app_button_click(mut app)
	assert app.popups.len == 1
	app.app_menu(0, app.height - 1)
	assert app.popups.len == 0
	app.app_menu(10, 8)
	assert app.popups.len == 1 && app.app_popup == none
	assert app.popups[0].x == 10 && app.popups[0].y == 8
	app.close_popups()
	app.dispatch(Event{ kind: .resize, width: 20, height: 3 })
	app.app_menu(0, 2)
	assert app.popups.len == 0
}

fn test_start_button_highlights_on_hover_and_while_open() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		app.register('Test', menu_test_launcher)
		app.redraw()
		y := app.bar_y()
		at := y * app.width
		assert app.screen.cells[at].bg == app.theme.bar_bg
		app.dispatch(Event{kind: .mouse, x: 2, y: y, motion: true})
		app.step(0)
		assert app.screen.cells[at].bg != app.theme.bar_bg && app.app_popup == none
		app_button_click(mut app)
		p := start_popup(app)
		app.dispatch(Event{kind: .mouse, x: p.x + 2, y: p.y + 1, motion: true})
		app.step(0)
		assert app.screen.cells[at].bg == app.theme.sel_bg
		app.dispatch(Event{key: int(Key.escape)})
		app.step(0)
		assert app.screen.cells[at].bg == app.theme.bar_bg
	}
}

fn test_menu_title_and_popup_rows_follow_pointer_and_keyboard_selection() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Menus', 30, 8)
	mut title := w.add_menu('File')
	first := title.menu_item('First', menu_test_launcher_action)
	mut disabled := title.menu_item('Disabled', menu_test_launcher_action)
	disabled.disabled = true
	title.menu_separator()
	second := title.menu_item('Second', menu_test_launcher_action)
	app.redraw()
	title_at := title.y * app.width + title.x
	title_end := title_at + title.w
	app.dispatch(Event{kind: .mouse, x: title.x, y: title.y, motion: true})
	app.step(0)
	assert title.is_hovered()
	hover_bg := hover_background(app.theme.menu_bg, app.theme.menu_fg, true)
	assert app.screen.cells[title_at..title_end].map(it.glyph).join('') == ' File '
	assert app.screen.cells[title_at..title_end].all(it.bg == hover_bg)
	assert app.screen.cells[title_at - 1].bg == app.theme.menu_bg
	assert app.screen.cells[title_end].bg == app.theme.menu_bg
	app.dispatch(Event{kind: .mouse, x: title.x, y: title.y, button: .left, pressed: true})
	app.step(0)
	assert app.screen.cells[title_at..title_end].all(it.bg == app.theme.sel_bg)
	p := app.popups.last()
	x, y := p.x + 2, p.y + 1
	assert app.screen.cells[y * app.width + x].bg == app.theme.sel_bg
	app.dispatch(Event{kind: .mouse, x: x, y: y + 3, motion: true})
	app.step(0)
	assert second.is_hovered() && app.screen.cells[(y + 3) * app.width + x].bg == app.theme.sel_bg
	assert app.screen.cells[y * app.width + x].bg == app.theme.bg
	for hit in [Rect{x, y + 1, 1, 1}, Rect{x, y + 2, 1, 1}, Rect{p.x, y, 1, 1}] {
		app.dispatch(Event{kind: .mouse, x: hit.x, y: hit.y, button: .left, pressed: true})
		assert app.popups.len == 1 && p.value == 3 && app.clipboard == ''
	}
	app.dispatch(Event{key: int(Key.up)})
	app.step(0)
	assert p.value == 0 && app.screen.cells[y * app.width + x].bg == app.theme.sel_bg
	app.dispatch(Event{kind: .mouse, x: x, y: y, motion: true})
	assert first.is_hovered()
}

fn start_popup(app &App) &Ctl {
	return app.app_popup or { panic('expected a Start menu') }
}

fn popup_source(popup &Ctl) &Ctl {
	return popup.popup_owner or { panic('expected a popup owner') }
}

fn test_context_gestures_prepare_and_retarget_menus_without_a_primary_click() {
	mut app := new_app()
	mut window := app.window('Context', 26, 10)
	mut body := box(true)
	mut first := button('First')
	first.changed = fn (mut _ Ctl, mut app App) { app.clipboard_set('Primary') }
	mut parent_menu := context_menu()
	parent_menu.menu_item('Inherited', fn (mut _ Ctl, mut app App) { app.clipboard_set('Inherited') })
	body.set_menu(mut parent_menu)
	mut menu := context_menu()
	menu.menu_item('Control', fn (mut _ Ctl, mut app App) { app.clipboard_set('Control') })
	first.set_menu(mut menu)
	first.prepare_context_menu = fn (mut c Ctl, e Event, mut _ App) bool {
		c.data++
		return e.ctrl
	}
	body.add(mut first)
	window.add(mut body)
	app.redraw()
	mut input := Input{}
	for e in input.feed('\x1b[<16;${first.x + 1};${first.y + 1}M\x1b[<0;${first.x + 1};${first.y + 1}m') {
		app.dispatch(e)
	}
	assert first.data == 1 && app.clipboard_text() == ''
	assert popup_source(app.popups[0]) == menu
	pc := app.popups[0]
	app.dispatch(Event{kind: .mouse, x: pc.x + 2, y: pc.y + 1, button: .left, ctrl: true, pressed: true})
	assert app.popups.len == 1 && app.clipboard_text() == ''
	app.dispatch(Event{key: int(Key.enter)})
	assert app.clipboard_text() == 'Control'
	app.dispatch(Event{kind: .mouse, x: first.x, y: first.y, button: .right, pressed: true, motion: true})
	assert app.popups.len == 0 && first.data == 1
	app.dispatch(Event{kind: .mouse, x: first.x, y: first.y, button: .right, pressed: true})
	assert first.data == 2 && popup_source(app.popups[0]) == parent_menu
	app.dispatch(Event{kind: .mouse, x: 2, y: app.bar_y(), button: .left, ctrl: true, pressed: true})
	assert app.popups.len == 1 && app.app_popup != none
}

fn test_context_preparation_can_destroy_its_control() {
	mut app := new_app()
	mut window := app.window('Context', 28, 8)
	mut control := button('Delete me')
	control.changed = fn (mut _ Ctl, mut app App) { app.clipboard_set('Primary') }
	control.prepare_context_menu = fn (mut c Ctl, _ Event, mut app App) bool {
		app.destroy_ctl(mut c)
		return true
	}
	window.add(mut control)
	app.redraw()
	app.dispatch(Event{kind: .mouse, x: control.x, y: control.y, button: .left, ctrl: true, pressed: true})
	assert control.parent_ctl() == none && app.popups.len == 0 && app.clipboard_text() == ''
}

fn test_context_menu_restores_minimized_window_from_the_bar() {
	for top in [true, false] {
		mut app := new_app()
		app.bar_top = top
		mut window := app.window('Minimized', 26, 8)
		app.minimize(mut window)
		app.redraw()
		x := app.bar_buttons_rect().x + 4
		app.dispatch(Event{kind: .mouse, x: x, y: app.bar_y(), button: .left, ctrl: true, pressed: true})
		assert window.is_minimized() && app.popups.len == 1
		popup := app.popups[0]
		assert !popup.rect().contains(x, app.bar_y())
		assert popup_source(popup).kids[0].text() == 'Restore window'
		app.dispatch(Event{key: int(Key.enter)})
		assert !window.is_minimized()
	}
}

fn test_context_clicks_ignore_empty_desktop_bar_space() {
	for top in [true, false] {
		mut app := new_app()
		defer { app.fini() }
		app.bar_top = top
		app.set_desktop_count(2)
		window := app.window('Work', 26, 8)
		app.redraw()
		buttons := app.bar_buttons_rect()
		desktops := app.bar_desktops_rect(app.bar_controls_end())
		for button in [MouseButton.right, .left] {
			click := Event{kind: .mouse, pressed: true, button: button, ctrl: button == .left, y: app.bar_y()}
			for x in [desktops.x - 1, buttons.x + text_width(window.caption) + 5] {
				app.dispatch(Event{...click, x: x})
				assert app.popups.len == 0
			}
			app.dispatch(Event{...click, x: buttons.x + 3})
			assert app.popups.len == 1 && popup_source(app.popups[0]).kids[0].text() == 'Minimize'
			app.close_popups()
			app.dispatch(Event{...click, x: desktops.x + 4})
			assert app.popups.len == 1 && popup_source(app.popups[0]).kids[0].text() == 'Switch to Desktop 2'
			assert app.active_desktop == 1
			app.close_popups()
		}
		app.dispatch(Event{kind: .mouse, pressed: true, button: .left, x: 1, y: app.bar_y()})
		assert app.app_popup != none
	}
}

fn test_editor_context_menu_preserves_selection_and_drops_with_its_source() {
	mut app := new_app()
	mut window := app.window('Editor', 26, 8)
	mut editor := entry('alpha beta', 0)
	window.add(mut editor)
	app.redraw()
	editor.select_bounds(0, 5)
	click := Event{kind: .mouse, x: editor.x + 8, y: editor.y, button: .left, ctrl: true, pressed: true}
	app.dispatch(click)
	assert app.popups.len == 1 && editor.anchor == 0 && editor.cursor == 5
	app.dispatch(Event{key: int(Key.down)})
	app.dispatch(Event{key: int(Key.enter)})
	assert app.clipboard_text() == 'alpha' && editor.text() == 'alpha beta'
	app.dispatch(click)
	editor.detach()
	assert app.popups.len == 0
}

fn menu_test_launcher(mut app App) { app.clipboard = 'launched' }

fn test_start_menu_order_and_desktop_app_details() {
	mut app := new_app()
	defer { app.fini() }
	app.desktop_info = AppInfo{ name: 'Test Desktop', version: '1.2.3', description: 'A desktop fixture' }
	app.register('Word', menu_test_launcher, category: 'Office')
	app.register('Paint', menu_test_launcher, category: 'Graphics')
	app.register('Clock', menu_test_launcher, category: 'Utilities')
	app.register('Tool', menu_test_launcher, category: 'Other')
	app_button_click(mut app)
	items := popup_source(start_popup(app)).children()
	assert items.map(it.text()) == ['Programs', '', 'Settings...', 'About', 'Run...', '', 'Quit']
	categories := items[0].children()
	assert categories.map(it.text()) == ['Office', 'Graphics', 'Utilities', 'Other']
	assert categories[2].children().map(it.text()) == ['Clock', 'Terminal']
	assert items[1].kind == .separator && items[5].kind == .separator
	for _ in 0 .. 2 { app.dispatch(Event{key: int(Key.down)}) }
	app.after(0, fn (mut app App) {
		app.redraw()
		text := app.snapshot()
		assert text.contains('Test Desktop version 1.2.3')
		assert text.contains('A desktop fixture')
		app.dispatch(Event{key: int(Key.enter)})
	})
	app.dispatch(Event{key: int(Key.enter)})
}

fn test_start_category_shows_app_tooltips_and_launches_with_the_mouse() {
	mut app := new_app()
	app.start_programs = true
	app.set_bar_widget_enabled(desktop_clock_id, false)
	app.set_mouse_cursor(MouseCursor{enabled: true})
	app.register('Word', menu_test_launcher, category: 'Office', icon: '▤',
		description: 'Edit documents')
	app.register('Slides', menu_test_launcher, category: 'Office', icon: '👩‍💻',
		description: 'Create and present slide decks')
	app_button_click(mut app)
	for _ in 0 .. 2 {
		p := app.popups.last()
		app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 1, button: .left, pressed: true })
	}
	assert app.popups.len == 3
	app.step(0)
	popup := app.popups.last()
	bounds := popup.rect()
	assert bounds.w == 12 && bounds.h == 4
	assert app.snapshot().contains('W Word')
	assert app.snapshot().contains('S Slides')
	assert !app.snapshot().contains('Edit documents')
	x, y := popup.x + 2, popup.y + 1
	app.dispatch(Event{ kind: .mouse, x: x, y: y, motion: true })
	app.step(0)
	tip := (y - 1) * app.width + x + 1
	assert app.screen.cells[tip].glyph == '◢'
	assert app.screen.cells[tip].fg == app.theme.tool_bg
	assert app.screen.cells[tip].bg == app.theme.bg
	assert app.screen.cells[tip + 1].bg == app.theme.tool_bg
	assert app.screen.cells[y * app.width + x].glyph == '█'
	assert app.snapshot().contains('Edit documents')
	app.dispatch(Event{ kind: .mouse, x: x + 1, y: y, motion: true })
	app.step(0)
	assert app.screen.cells[tip].glyph == '─' && app.screen.cells[tip + 1].glyph == '◢'
	app.dispatch(Event{ kind: .mouse, x: x, y: y + 1, motion: true })
	app.step(0)
	assert popup.rect() == bounds
	assert !app.snapshot().contains('Edit documents')
	assert app.snapshot().contains('Create and present slide decks')
	app.dispatch(Event{ kind: .mouse, x: 0, y: 0, motion: true })
	app.step(0)
	assert !app.snapshot().contains('Create and present slide decks')
	app.dispatch(Event{ kind: .mouse, x: x, y: y + 1, button: .left, pressed: true })
	app.step(0)
	assert app.clipboard == 'launched' && app.popups.len == 0
	assert !app.snapshot().contains('Create and present slide decks')
}

fn test_app_menu_reanchors_on_resize_and_clears_the_old_frame() {
	mut app := new_app()
	app.set_bar_widget_enabled(desktop_clock_id, false)
	app.app_menu(0, app.height - 1)
	app.redraw()
	old_y := start_popup(app).y
	app.dispatch(Event{ kind: .resize, width: 40, height: 30 })
	assert start_popup(app).y + start_popup(app).h == 29
	app.redraw()
	assert app.screen.cells[old_y * app.width].glyph == '▒'
	assert app.screen.cells[start_popup(app).y * app.width].glyph == '┌'
	app_button_click(mut app)
	assert app.popups.len == 0
	for i in 0 .. 20 { app.register('Tool ${i}', menu_test_launcher) }
	app.app_menu(0, app.height - 1)
	for _ in 0 .. 30 { app.dispatch(Event{ key: int(Key.down) }) }
	selected := start_popup(app).value
	app.dispatch(Event{ kind: .resize, width: 12, height: 10 })
	p := app.app_popup or { panic('expected a Start menu') }
	assert p.w == 12 && p.h == 9 && p.y == 0
	assert p.value == selected && p.value >= p.top && p.value < p.top + p.h - 2
	app.dispatch(Event{ kind: .resize, width: 80, height: 50 })
	assert p.y + p.h == 49 && p.top == 0 && p.value == selected
	app_button_click(mut app)
	assert app.popups.len == 0
	app.app_menu(0, 49)
	app.dispatch(Event{ kind: .resize, width: 80, height: 3 })
	assert app.popups.len == 0 && app.app_popup == none
	app.dispatch(Event{ kind: .resize, width: 80, height: 24 })
	app.app_menu(0, 23)
	app.dispatch(Event{ kind: .resize, width: 4, height: 24 })
	assert app.popups.len == 0
}

fn test_resize_keeps_context_menus_and_submenus_in_bounds() {
	mut app := new_app()
	app.app_menu(0, app.height - 1)
	for _ in 0 .. 2 { app.dispatch(Event{key: int(Key.right)}) }
	assert app.popups.len == 3
	assert popup_source(app.popups.last()).children().map(it.text()) == ['Terminal']
	app.dispatch(Event{ kind: .resize, width: 20, height: 12 })
	for p in app.popups {
		assert p.x >= 0 && p.x + p.w <= 20
		assert p.y >= 0 && p.y + p.h <= 11
	}
	app_button_click(mut app)
	assert app.popups.len == 0
	app.app_menu(18, 10)
	app.dispatch(Event{ kind: .resize, width: 10, height: 6 })
	assert app.popups[0].x + app.popups[0].w <= 10
	assert app.popups[0].y + app.popups[0].h <= 6
}

fn test_file_menu_and_submenu_follow_the_window_during_resize() {
	mut app := new_app()
	mut w := app.window('Menus', 32, 10)
	w.x, w.y = 20, 6
	mut file := w.add_menu('File')
	mut recent := file.add_menu('Recent')
	recent.menu_item('Document', menu_test_launcher_action)
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: file.x, y: file.y, button: .left, pressed: true })
	app.dispatch(Event{ key: int(Key.right) })
	assert app.popups.len == 2
	menu, submenu := app.popups[0], app.popups[1]
	original := file.rect()
	app.dispatch(Event{ kind: .resize, width: 120, height: 36 })
	assert file.x > original.x && file.y > original.y
	assert menu.x == file.x && menu.y == file.y + 1
	assert submenu.x == menu.x + menu.w - 1 && submenu.y == menu.y
	app.redraw()
	x, y := submenu.x + 2, submenu.y + 1
	assert app.screen.cells[y * app.width + x].glyph == 'D'
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	assert app.clipboard == 'launched' && app.popups.len == 0
}

fn test_open_menu_repaints_when_its_window_moves() {
	mut app := new_app()
	mut w := app.window('Menus', 24, 4)
	mut file := w.add_menu('File')
	for i in 0 .. 5 { file.menu_item('Action ${i}', menu_test_launcher_action) }
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: file.x, y: file.y, button: .left, pressed: true })
	app.step(0)
	p := app.popups[0]
	old_x, old_y := p.x, p.y + p.h - 1
	assert old_y >= w.y + w.h && app.screen.cells[old_y * app.width + old_x].glyph == '└'
	app.move(mut w, 20, 10)
	assert p.x == file.x && p.y == file.y + 1
	app.step(0)
	assert app.screen.cells[old_y * app.width + old_x].glyph == '▒'
	assert app.screen.cells[p.y * app.width + p.x].glyph == '┌'
}

fn test_control_menus_follow_their_controls_during_resize() {
	mut app := new_app()
	mut w := app.window('Controls', 32, 10)
	w.x, w.y = 20, 6
	mut body := box(true)
	mut dropdown := combo()
	dropdown.add_item('Choice')
	mut field := entry('Text', 12)
	mut menu := context_menu()
	menu.menu_item('Action', menu_test_launcher_action)
	field.set_menu(mut menu)
	body.add(mut dropdown)
	body.add(mut field)
	w.add(mut body)
	app.redraw()
	app.set_focus(dropdown)
	app.dispatch(Event{ key: int(Key.down) })
	app.dispatch(Event{ kind: .resize, width: 120, height: 36 })
	assert app.popups.len == 1
	assert app.popups[0].x == dropdown.x && app.popups[0].y == dropdown.y + 1
	app.close_popups()
	app.dispatch(Event{ kind: .mouse, x: field.x + 2, y: field.y, button: .right, pressed: true })
	assert app.popups.len == 1 && popup_source(app.popups[0]) == menu
	app.dispatch(Event{ kind: .resize, width: 80, height: 24 })
	assert app.popups[0].x == field.x + 2 && app.popups[0].y == field.y
}

fn test_dropdown_opens_above_its_title_when_there_is_room_only_above() {
	mut app := new_app()
	mut w := app.window('Menus', 32, 4)
	w.y = 14
	mut file := w.add_menu('File')
	for i in 0 .. 5 { file.menu_item('Action ${i}', menu_test_launcher_action) }
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: file.x, y: file.y, button: .left, pressed: true })
	p := app.popups[0]
	assert p.y == file.y + 1
	app.dispatch(Event{ kind: .resize, width: 80, height: 20 })
	assert p.x == file.x && p.y + p.h == file.y
	app.dispatch(Event{ kind: .resize, width: 80, height: 24 })
	assert p.x == file.x && p.y == file.y + 1
}

fn test_resize_restores_a_standalone_menu_to_its_opening_cell() {
	mut app := new_app()
	mut menu := context_menu()
	menu.menu_item('Action', menu_test_launcher_action)
	app.open_menu(menu, 30, 12)
	p := app.popups[0]
	app.dispatch(Event{ kind: .resize, width: 20, height: 8 })
	assert p.x + p.w == 20 && p.y + p.h == 7
	app.dispatch(Event{ kind: .resize, width: 80, height: 24 })
	assert p.x == 30 && p.y == 12
}

fn test_top_app_menu_opens_downward_and_survives_resizing() {
	mut app := new_app()
	app.bar_top = true
	app.redraw()
	assert app.screen.cells[..7].map(it.glyph).join('') == '[Start]'
	assert app.screen.cells[(app.height - 1) * app.width].glyph == '▒'
	mut input := Input{}
	for shortcut in [input.feed('\x13')[0], Event{ key: int(`a`), alt: true },
		Event{ key: int(Key.f10), alt: true }, Event{ key: int(`o`), ctrl: true }] {
		app.dispatch(shortcut)
		assert start_popup(app).y == 1
		app_button_click(mut app)
		assert app.popups.len == 0
	}
	for i in 0 .. 20 { app.register('Tool ${i}', menu_test_launcher) }
	app_button_click(mut app)
	mut menu := popup_source(start_popup(app))
	mut more := menu.add_menu('More')
	more.menu_item('Action', menu_test_launcher_action)
	for _ in 0 .. 30 { app.dispatch(Event{ key: int(Key.down) }) }
	selected := start_popup(app).value
	app.dispatch(Event{ kind: .resize, width: 20, height: 10 })
	assert start_popup(app).y == 1 && start_popup(app).h == 9
	assert start_popup(app).value == selected && start_popup(app).top > 0
	app.dispatch(Event{ key: int(Key.right) })
	assert app.popups.len == 2
	for p in app.popups {
		assert p.y >= 1 && p.y + p.h <= 10
		assert p.x >= 0 && p.x + p.w <= 20
	}
	app.dispatch(Event{ kind: .resize, width: 80, height: 50 })
	assert start_popup(app).y == 1 && start_popup(app).top == 0
	app.bar_top = false
	app.redraw()
	assert start_popup(app).y + start_popup(app).h == 49
	app.bar_top = true
	app.redraw()
	assert start_popup(app).y == 1
	app.dispatch(Event{ key: int(Key.enter) })
	assert app.clipboard == 'launched' && app.popups.len == 0
}

fn test_start_shortcuts_preserve_save_handlers_and_work_from_a_window() {
	mut app := new_app()
	defer { app.fini() }
	mut w := app.window('Editor', 30, 8)
	mut field := entry('', 0)
	w.add(mut field)
	app.set_focus(field)
	mut input := Input{}
	save := input.feed('\x13')[0]
	start := input.feed('\x1b[21;5~')[0]
	field.keyfn = fn (mut _ Ctl, e Event, mut app App) bool {
		if !e.ctrl || e.key != `s` { return false }
		app.clipboard = 'saved by control'
		return true
	}
	app.dispatch(save)
	assert app.clipboard == 'saved by control' && app.popups.len == 0
	field.keyfn = none
	w.keyfn = fn (mut _ Ctl, e Event, mut app App) bool {
		if !e.ctrl || e.key != `s` { return false }
		app.clipboard = 'saved by window'
		return true
	}
	app.dispatch(save)
	assert app.clipboard == 'saved by window' && app.popups.len == 0
	app.dispatch(start)
	assert app.app_popup != none
	app.dispatch(save)
	assert app.popups.len == 0
	w.keyfn = none
	app.dispatch(save)
	assert app.app_popup != none
}

fn test_control_escape_toggles_desktop_start_from_a_focused_control() {
	mut app := new_app()
	defer { app.fini() }
	mut w := app.window('Editor', 30, 8)
	mut field := entry('', 0)
	w.add(mut field)
	app.set_focus(field)
	mut input := Input{}
	for e in input.feed('0\x1b[48;5u\x1b[27u\x1b[27;6u\x1b[27;5:3u') {
		app.dispatch(e)
		assert app.popups.len == 0
	}
	assert field.text() == '0'
	app.dispatch(input.feed('\x1b[27;5u')[0])
	assert app.app_popup != none && app.popup_at_bar
	app.dispatch(input.feed('\x1b[27;5;27~')[0])
	assert app.popups.len == 0 && same_ctl(app.focus, field)
	app.desktop = false
	app.dispatch(input.feed('\x1b[27;5u')[0])
	assert app.popups.len == 0 && field.text() == '0' && !w.is_fullscreen()
}

fn menu_test_launcher_action(mut _ Ctl, mut app App) { menu_test_launcher(mut app) }

fn test_short_window_menu_shows_scrollbar_and_reaches_clipped_commands() {
	mut app := new_app()
	mut w := app.window('Terminal', 30, 8)
	mut menu := w.add_menu('File')
	for i in 0 .. 8 {
		menu.menu_item('Action ${i}', fn (mut item Ctl, mut app App) {
			app.clipboard = item.text()
		}, shortcut: 'Ctrl+T')
	}
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: menu.x, y: menu.y, button: .left, pressed: true })
	p := app.popups.last()
	app.redraw()
	x := p.x + p.w - 1
	assert app.screen.cells[(p.y + 1) * app.width + x].glyph == '│'
	app.dispatch(Event{ kind: .resize, width: app.width, height: 6 })
	app.step(0)
	y := p.y + 1
	assert p.h == 5 && p.x + p.w - 1 == x
	assert app.screen.cells[y * app.width + x].glyph == '█'
	assert app.screen.cells[(y + 2) * app.width + x].glyph == '░'
	assert app.screen.cells[y * app.width + x - 7..y * app.width + x - 1].map(it.glyph).join('') == 'Ctrl+T'
	assert app.snapshot().contains('[Start]')
	app.wheel_lines = 3
	wheel := Event{ kind: .mouse, x: p.x + 2, y: y, button: .wheel_down, pressed: true }
	app.dispatch(wheel)
	app.step(0)
	assert p.top == 3 && app.snapshot().contains('Action 3')
	app.dispatch(Event{ key: int(Key.enter) })
	assert app.clipboard == '' && app.popups.len == 1
	app.dispatch(Event{ key: int(Key.down) })
	assert p.value == 3 && p.top == 3
	app.dispatch(wheel)
	app.step(0)
	assert p.top == 5 && app.screen.cells[(y + 2) * app.width + x].glyph == '█'
	app.dispatch(Event{ ...wheel, y: y + 2, button: .left })
	assert app.clipboard == 'Action 7' && app.popups.len == 0
}

fn test_popup_scrollbar_pages_drags_and_steps_on_a_one_row_menu() {
	mut app := new_app()
	app.desktop = false
	app.keep_running_without_windows = true
	app.height = 8
	mut menu := context_menu()
	for i in 0 .. 10 { menu.menu_item('Action ${i}', menu_test_launcher_action) }
	app.open_menu(menu, 10, 0)
	p := app.popups.last()
	x, y := p.x + p.w - 1, p.y + 1
	press := Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true }
	app.dispatch(Event{ ...press, y: y + 4 })
	assert p.top == 4 && app.scroll_drag == none
	app.dispatch(press)
	assert p.top == 0 && app.scroll_drag == none
	app.dispatch(Event{ ...press, y: y + 1 })
	assert p.top == 0 && same_ctl(app.scroll_drag, p)
	app.dispatch(Event{ ...press, button: .wheel_down })
	assert p.top == 0 && same_ctl(app.scroll_drag, p)
	app.dispatch(Event{ ...press, x: 0, y: y + 2, motion: true })
	assert p.top == 2 && app.popups.len == 1
	app.dispatch(Event{ ...press, x: 0, y: y + 2, pressed: false })
	assert app.scroll_drag == none && app.clipboard == '' && app.popups.len == 1
	app.dispatch(Event{ kind: .resize, width: app.width, height: 3 })
	app.step(0)
	assert app.screen.cells[x].glyph == '▲'
	assert app.screen.cells[2 * app.width + x].glyph == '▼'
	app.dispatch(Event{ ...press, y: 0 })
	assert p.top == 1
	app.dispatch(Event{ ...press, y: 2 })
	assert p.top == 2
	app.dispatch(Event{ kind: .resize, width: app.width, height: 12 })
	app.step(0)
	assert p.top == 0 && app.screen.cells[x].glyph == '┐'
}

fn test_wheel_scrolls_the_addressed_popup_and_dismisses_its_submenus() {
	mut app := new_app()
	app.desktop = false
	app.height = 6
	mut menu := context_menu()
	mut more := menu.add_menu('More')
	for i in 0 .. 8 {
		menu.menu_item('Action ${i}', menu_test_launcher_action)
		more.menu_item('Detail ${i}', menu_test_launcher_action)
	}
	app.open_menu(menu, 4, 0)
	app.dispatch(Event{ key: int(Key.right) })
	assert app.popups.len == 2
	parent, child := app.popups[0], app.popups[1]
	app.dispatch(Event{ kind: .mouse, x: child.x + 2, y: child.y + 1, button: .wheel_down, pressed: true })
	assert parent.top == 0 && child.top == 1 && app.popups.len == 2
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: parent.y + 1, button: .wheel_down, pressed: true })
	assert parent.top == 1 && app.popups.len == 1
}

fn test_menu_shortcuts_share_the_right_edge_with_long_items_and_after_resize() {
	mut app := new_app()
	app.desktop = false
	mut menu := context_menu()
	menu.menu_item('New', menu_test_launcher_action, shortcut: 'Ctrl-N')
	menu.menu_item('Save a copy...', menu_test_launcher_action, shortcut: 'Ctrl-Shift-S')
	menu.menu_item('Rename', menu_test_launcher_action, shortcut: 'F2')
	menu.menu_separator()
	menu.add_menu('Open a much longer recent file list')
	app.open_menu(menu, 4, 3)
	app.redraw()
	p := app.popups[0]
	arrow := (p.y + 5) * app.width + p.x + p.w - 2
	assert app.screen.cells[arrow].glyph == '▸'
	for width in [app.width, 22] {
		app.dispatch(Event{ kind: .resize, width: width, height: app.height })
		app.redraw()
		for i, shortcut in ['Ctrl-N', 'Ctrl-Shift-S', 'F2'] {
			start := (p.y + 1 + i) * app.width + p.x + 2
			end := start + p.w - 4
			key_start := end - shortcut.len
			assert app.screen.cells[key_start..end].map(it.glyph).join('') == shortcut
			assert app.screen.cells[key_start - 1].glyph == ' '
			assert app.screen.cells[end].glyph == ' '
		}
		start := (p.y + 2) * app.width + p.x + 2
		label := if width == 22 { 'Save ' } else { 'Save a copy...' }
		assert app.screen.cells[start..start + label.len].map(it.glyph).join('') == label
	}
	app.dispatch(Event{ kind: .resize, width: 9, height: app.height })
	app.redraw()
	start := (p.y + 1) * app.width + p.x + 2
	assert app.screen.cells[start..start + 5].map(it.glyph).join('') == 'New  '
}

fn test_window_actions_have_visible_separators_and_close_at_the_bottom() {
	mut app := new_app()
	app.set_desktop_count(2)
	mut w := app.window('Editor', 30, 8)
	app.window_menu(mut w, 4, 3)
	app.redraw()
	p := app.popups[0]
	items := popup_source(p).kids
	assert items.map(if it.kind == .separator { '─' } else { it.text() }) == ['Minimize',
		'Maximize', 'Fullscreen', '[ ] Always on top', '─', 'Move', 'Resize', 'Tile',
		'Move to desktop', '─', 'Close']
	for i, item in items {
		if item.kind != .separator { continue }
		x, y := p.x + 2, p.y + 1 + i
		assert app.screen.cells[y * app.width + x].glyph == '─'
		app.dispatch(Event{kind: .mouse, x: x, y: y, button: .left, pressed: true})
		assert app.popups.len == 1 && p.value == 0
	}
}

fn test_control_w_opens_the_active_window_menu_and_moves_it_by_keyboard() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Editor', 30, 8)
	mut field := entry('two words', 0)
	window.add(mut field)
	app.set_focus(field)
	field.cursor = field.text().len
	mut input := Input{}
	app.dispatch(input.feed('\x07')[0])
	assert app.popups.len == 0 && app.manage_mode == .window
	app.dispatch(input.feed('\x07')[0])
	app.dispatch(input.feed('\x17')[0])
	assert app.popups.len == 1
	assert field.text() == 'two words'
	for _ in 0 .. 4 { app.dispatch(Event{key: int(Key.down)}) }
	menu := app.popups[0]
	assert popup_source(menu).kids[menu.value].text() == 'Move'
	app.dispatch(Event{key: int(Key.enter)})
	assert same_ctl(app.placement, window)
	x := window.rect().x
	app.dispatch(Event{key: int(Key.right)})
	app.dispatch(Event{key: int(Key.enter)})
	assert app.placement == none && window.rect().x == x + 1
	app.dispatch(input.feed('\x1b[127;5u')[0])
	assert field.text() == 'two '
}

fn test_top_bar_window_menu_and_window_dropdowns_open_below_their_controls() {
	mut app := new_app()
	app.bar_top = true
	mut w := app.window('One', 40, 12)
	mut menu := w.add_menu('File')
	menu.menu_item('Action', menu_test_launcher_action)
	mut dropdown := combo()
	dropdown.add_item('Choice')
	w.add(mut dropdown)
	app.maximize(mut w)
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: 13, y: 0, button: .left, pressed: true })
	assert app.popups.len == 1 && app.popups[0].x == 13 && app.popups[0].y == 1
	assert (app.hovered_ctl() == none)
	app.dispatch(Event{ key: int(Key.enter) })
	assert w.minimized
	app.dispatch(Event{ kind: .mouse, x: 13, y: 0, button: .left, pressed: true })
	assert app.popups.len == 1 && w.minimized
	app.dispatch(Event{ key: int(Key.escape) })
	app.dispatch(Event{ kind: .mouse, x: 15, y: 0, button: .left, pressed: true })
	assert !w.minimized
	app.redraw()
	app.dispatch(Event{ key: int(Key.f10) })
	assert app.popups[0].y == menu.y + 1
	app.close_popups()
	app.set_focus(dropdown)
	app.dispatch(Event{ key: int(Key.down) })
	assert app.popups[0].y == dropdown.y + 1
}

fn test_bar_window_menu_targets_the_clicked_window_without_raising_it() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		app.set_bar_widget_enabled(desktop_clock_id, false)
		mut first := app.window('界e\u0301', 30, 8)
		mut second := app.window('Two', 30, 8)
		app.redraw()
		at := app.bar_y() * app.width
		assert app.screen.cells[at..at + 28].map(it.glyph).join('') == '[Start] [1] [= 界e\u0301] [= Two] '
		app.window_menu(mut first, first.x, first.y + 1)
		actions := popup_source(app.popups[0]).kids.map(it.text())
		app.close_popups()
		app.dispatch(Event{ kind: .mouse, x: 13, y: app.bar_y(), button: .left, pressed: true })
		assert same_ctl(app.top_window(), second) && app.popups.len == 1
		p := app.popups[0]
		assert popup_source(p).kids[0].link == ?&Ctl(first) && popup_source(p).kids.map(it.text()) == actions
		if bar_top {
			assert p.y == 1
		} else {
			assert p.y + p.h == app.height - 1
		}
		app.dispatch(Event{ key: int(Key.escape) })
		app.dispatch(Event{ kind: .mouse, x: 21, y: app.bar_y(), button: .left, pressed: true })
		assert popup_source(app.popups[0]).kids[0].link == ?&Ctl(second)
		app.dispatch(Event{ key: int(Key.escape) })
		app.dispatch(Event{ kind: .mouse, x: 15, y: app.bar_y(), button: .left, pressed: true })
		assert same_ctl(app.top_window(), first) && app.popups.len == 0
		app.dispatch(Event{ kind: .mouse, x: 21, y: app.bar_y(), button: .left, pressed: true })
		items := popup_source(app.popups[0]).kids
		for _ in 1 .. items.count(it.kind != .separator) { app.dispatch(Event{ key: int(Key.down) }) }
		assert items[app.popups[0].value].text() == 'Close'
		app.dispatch(Event{ key: int(Key.enter) })
		assert second.closed && !first.closed && same_ctl(app.top_window(), first)
	}
}

fn test_window_bar_keeps_creation_order_when_windows_are_raised_minimized_or_pinned() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut first := app.window('One', 30, 8)
		mut second := app.window('Two', 30, 8)
		mut third := app.window('Tri', 30, 8)
		mut raised := [first, second, third, first]
		for mut window in raised {
			app.raise(mut window)
			app.redraw()
			row := app.bar_y() * app.width
			assert app.screen.cells[row + 12..row + 36].map(it.glyph).join('') == '[= One] [= Two] [= Tri] '
		}
		app.minimize(mut first)
		app.dispatch(Event{ kind: .mouse, x: 15, y: app.bar_y(), button: .left, pressed: true })
		assert same_ctl(app.top_window(), first) && !first.minimized
		app.always_on_top(mut first, true)
		app.raise(mut third)
		app.redraw()
		row := app.bar_y() * app.width
		assert app.screen.cells[row + 12..row + 36].map(it.glyph).join('') == '[= One] [= Two] [= Tri] '
		app.dispatch(Event{ kind: .mouse, x: 21, y: app.bar_y(), button: .left, pressed: true })
		assert popup_source(app.popups[0]).kids[0].link == ?&Ctl(second)
		app.close_popups()
		app.close(mut first)
		app.redraw()
		assert app.screen.cells[row + 12..row + 28].map(it.glyph).join('') == '[= Two] [= Tri] '
		app.destroy_ctl(mut second)
		app.window('New', 30, 8)
		app.redraw()
		assert app.screen.cells[row + 12..row + 28].map(it.glyph).join('') == '[= Tri] [= New] '
	}
}

fn test_bar_menu_targets_follow_scrolling_and_ignore_clipped_buttons() {
	mut app := new_app()
	app.width = 32
	app.window('First界!', 20, 8)
	second := app.window('Two', 20, 8)
	app.redraw()
	for x in [11, 26, 29] {
		app.dispatch(Event{ kind: .mouse, x: x, y: app.bar_y(), button: .left, pressed: true })
		assert app.popups.len == 0 && same_ctl(app.top_window(), second)
	}
	app.dispatch(Event{ kind: .mouse, x: 16, y: app.bar_y(), button: .wheel_down, pressed: true })
	assert app.bar_offset == 1
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: 25, y: app.bar_y(), button: .left, pressed: true })
	assert app.popups.len == 1 && popup_source(app.popups[0]).kids[0].link == ?&Ctl(second)
	app.dispatch(Event{ key: int(Key.escape) })
	app.bar_offset = 2
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: 11, y: app.bar_y(), button: .left, pressed: true })
	assert app.popups.len == 0
}

fn test_widening_the_taskbar_reveals_its_buttons_and_moves_the_open_menu() {
	mut app := new_app()
	app.set_bar_widget_enabled(desktop_clock_id, false)
	app.dispatch(Event{ kind: .resize, width: 32, height: 24 })
	first := app.window('First window', 20, 8)
	second := app.window('Second window', 20, 8)
	for _ in 0 .. 10 {
		app.dispatch(Event{ kind: .mouse, x: 16, y: 23, button: .wheel_down, pressed: true })
	}
	app.redraw()
	assert !app.snapshot().split('\n')[23].contains('[= First window]')
	app.dispatch(Event{ kind: .mouse, x: 20, y: 23, button: .right, pressed: true })
	assert app.popups.len == 1
	p := app.popups[0]
	assert popup_source(p).kids[0].link == ?&Ctl(second)
	app.dispatch(Event{ kind: .resize, width: 120, height: 24 })
	app.redraw()
	assert app.snapshot().split('\n')[23].contains('[= First window] [= Second window]')
	assert p.x == 30 && p.y + p.h == 23
	app.dispatch(Event{ key: int(Key.escape) })
	app.dispatch(Event{ kind: .mouse, x: 15, y: 23, button: .left, pressed: true })
	assert same_ctl(app.top_window(), first)
}

fn test_clicking_a_parent_item_switches_submenus_instead_of_closing() {
	mut app := new_app()
	app.desktop = false
	mut menu := context_menu()
	mut wrap := menu.add_menu('Wrap')
	wrap.menu_item('Word', menu_test_launcher_action)
	mut page := menu.add_menu('Page')
	page.menu_item('Ruler', menu_test_launcher_action)
	app.open_menu(menu, 10, 5)
	assert app.popups.len == 1
	parent := app.popups[0]
	wrap_y := parent.y + 1
	page_y := parent.y + 2
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: wrap_y, button: .left, pressed: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	// The release that follows the opening press must not close the submenu.
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: wrap_y, button: .left })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	// Moving across the parent towards the submenu keeps it open.
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: page_y, motion: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	app.dispatch(Event{ kind: .mouse, x: 0, y: 0, motion: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	// The sibling item stays reachable while the Wrap submenu is open.
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: page_y, button: .left, pressed: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, page)
	app.dispatch(Event{ kind: .mouse, x: parent.x + 2, y: page_y, button: .left })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, page)
	app.dispatch(Event{ kind: .mouse, x: 0, y: 0, button: .left, pressed: true })
	assert app.popups.len == 0
}

fn test_clicking_another_menu_title_switches_menus_instead_of_closing() {
	mut app := new_app()
	app.desktop = false
	app.width = 40
	app.height = 14
	mut w := app.window('Doc', 30, 10)
	mut text := label('Body')
	w.add(mut text)
	mut file := w.add_menu('File')
	file.menu_item('Save', menu_test_launcher_action)
	mut edit := w.add_menu('Edit')
	edit.menu_item('Undo', menu_test_launcher_action)
	app.redraw()
	press := fn (mut app App, x int, y int) {
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	}
	press(mut app, file.x + 1, file.y)
	assert app.popups.len == 1 && same_ctl(app.popups[0].popup_owner, file)
	press(mut app, edit.x + 1, edit.y)
	assert app.popups.len == 1 && same_ctl(app.popups[0].popup_owner, edit)
	// The title of the open menu still toggles it closed.
	press(mut app, edit.x + 1, edit.y)
	assert app.popups.len == 0
	// A press away from every menu dismisses them.
	press(mut app, file.x + 1, file.y)
	assert app.popups.len == 1
	press(mut app, w.x + 1, w.y + 4)
	assert app.popups.len == 0
}

fn test_bar_menu_switches_windows_while_open() {
	mut app := new_app()
	app.set_bar_widget_enabled(desktop_clock_id, false)
	mut first := app.window('One', 30, 8)
	mut second := app.window('Two', 30, 8)
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: 13, y: app.bar_y(), button: .left, pressed: true })
	assert app.popups.len == 1 && popup_source(app.popups[0]).kids[0].link == ?&Ctl(first)
	app.dispatch(Event{ kind: .mouse, x: 21, y: app.bar_y(), button: .left, pressed: true })
	assert app.popups.len == 1 && popup_source(app.popups[0]).kids[0].link == ?&Ctl(second)
	app.dispatch(Event{ kind: .mouse, x: 70, y: app.bar_y(), button: .left, pressed: true })
	assert app.popups.len == 0
}

fn test_mouse_press_and_release_open_window_submenus_without_closing_them() {
	mut app := new_app()
	app.desktop = false
	app.width = 60
	app.height = 20
	mut w := app.window('Doc', 40, 12)
	mut text := label('Body')
	w.add(mut text)
	mut menu := w.add_menu('View')
	mut wrap := menu.add_menu('Wrap')
	wrap.menu_item('Word', menu_test_launcher_action)
	mut page := menu.add_menu('Page')
	page.menu_item('Ruler', menu_test_launcher_action)
	app.redraw()
	assert menu.y == w.y + 1
	app.dispatch(Event{ kind: .mouse, x: menu.x + 1, y: menu.y, button: .left, pressed: true })
	assert app.popups.len == 1 && same_ctl(app.popups[0].popup_owner, menu)
	// The release that ends the opening click must not close the menu.
	app.dispatch(Event{ kind: .mouse, x: menu.x + 1, y: menu.y, button: .left })
	assert app.popups.len == 1
	p := app.popups[0]
	app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 1, button: .left, pressed: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 1, button: .left })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 2, motion: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, wrap)
	app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 2, button: .left, pressed: true })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, page)
	app.dispatch(Event{ kind: .mouse, x: p.x + 2, y: p.y + 2, button: .left })
	assert app.popups.len == 2 && same_ctl(app.popups[1].popup_owner, page)
}

fn test_context_menus_and_submenus_leave_the_bar_row_available_at_both_edges() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut menu := context_menu()
		mut more := menu.add_menu('More')
		for i in 0 .. 30 { more.menu_item('Action ${i}', menu_test_launcher_action) }
		app.open_menu(menu, 10, app.height - 1)
		app.choose_popup()
		assert app.popups.len == 2
		for p in app.popups {
			assert p.y >= int(bar_top) && p.y + p.h <= 23 + int(bar_top)
			assert !p.rect().contains(p.x, app.bar_y())
		}
		app.redraw()
		row := app.bar_y() * app.width
		assert app.screen.cells[row..row + 7].map(it.glyph).join('') == '[Start]'
		app.dispatch(Event{ kind: .resize, width: 20, height: 6 })
		for p in app.popups {
			assert p.y >= int(bar_top) && p.y + p.h <= 5 + int(bar_top)
		}
	}
}

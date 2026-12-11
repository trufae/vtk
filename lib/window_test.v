module vtk

fn window_mouse_click(mut app App, x int, y int) {
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left })
}

fn test_title_double_click_maximizes_and_restores_for_mouse_and_touch_titles() {
	for touch_titles in [false, true] {
		for bar_top in [false, true] {
			mut app := new_app()
			app.touch_titles = touch_titles
			app.bar_top = bar_top
			mut w := app.window('Double click', 30, 8)
			original := w.rect()
			x, y := w.x + 8, w.y
			window_mouse_click(mut app, x, y)
			assert !w.maximized && w.rect() == original
			window_mouse_click(mut app, x, y)
			assert w.maximized && w.rect() == app.work_area() && w.saved == original
			assert app.drag == none && app.placement == none
			max_x, max_y := w.x + 8, w.y
			window_mouse_click(mut app, max_x, max_y)
			assert w.maximized
			window_mouse_click(mut app, max_x, max_y)
			assert !w.maximized && w.rect() == original
			assert app.drag == none && app.placement == none
		}
	}
}

fn test_title_double_click_requires_matching_clicks_without_a_drag_or_interruption() {
	for interruption in ['timeout', 'position', 'drag', 'body', 'other_window', 'menu', 'focus', 'disabled'] {
		mut app := new_app()
		mut w := app.window('Title', 30, 8)
		if interruption == 'disabled' { w.controls = window_close }
		x, y := w.x + 8, w.y
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
		if interruption == 'drag' {
			app.dispatch(Event{ kind: .mouse, x: x + 1, y: y, button: .left, pressed: true, motion: true })
			app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true, motion: true })
		}
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left })
		match interruption {
			'timeout' { app.title_click_at = app.now() - 401 }
			'body' { window_mouse_click(mut app, x, y + 2) }
			'other_window' {
				mut other := app.window('Other', 25, 6)
				other.x = 45
				other.y = 10
				window_mouse_click(mut app, other.x + 8, other.y)
			}
			'menu' {
				window_mouse_click(mut app, w.x + 2, y)
				assert app.popups.len == 1
				app.close_popups()
			}
			'focus' {
				app.dispatch(Event{ kind: .focus_out })
				app.dispatch(Event{ kind: .focus_in })
			}
			else {}
		}
		window_mouse_click(mut app, x + int(interruption == 'position'), y)
		assert !w.maximized
	}
}

fn test_window_titles_stop_before_controls_and_preserve_the_frame() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('X'.repeat(80), 40, 8)
	app.redraw()
	row := w.y * app.width + w.x
	assert app.screen.cells[row + 29].glyph == 'X'
	assert app.screen.cells[row + 30..row + 39].map(it.glyph).join('') == '[_][□][■]'
	w.controls = window_close
	app.redraw()
	assert app.screen.cells[row + 35].glyph == 'X'
	assert app.screen.cells[row + 36..row + 39].map(it.glyph).join('') == '[■]'
	w.controls = 0
	app.redraw()
	assert app.screen.cells[row + 38].glyph == 'X'
	assert app.screen.cells[row + 39].glyph == ' '
	w.controls = window_default_controls
	w.set_text('界'.repeat(80))
	app.redraw()
	assert app.screen.cells[row + 28].glyph == '界' && app.screen.cells[row + 29].continuation
	assert app.screen.cells[row + 30].glyph == '['
	w.set_text('e\u0301'.repeat(80))
	app.redraw()
	assert app.screen.cells[row + 29].glyph == 'e\u0301'
	assert app.screen.cells[row + 30].glyph == '['
}

fn test_window_border_styles_draw_the_edges_without_changing_window_geometry() {
	mut app := new_app()
	mut w := app.window('Borders', 30, 8)
	w.x, w.y = 10, 5
	interior := w.content_rect()
	left := (w.y + 1) * app.width + w.x
	right := left + w.w - 1
	bottom := (w.y + w.h - 1) * app.width + w.x
	glyphs := [['║', '║', '╚', '═', '╝'], ['│', '│', '└', '─', '┘'],
		[' ', ' ', ' ', ' ', ' '], ['│', '│', '│', ' ', '│'], ['⡇', '⢸', '⣇', '⣀', '⣸']]
	for i, style in [WindowBorderStyle.double, .single, .none, .sides, .braille] {
		app.window_border = style
		app.redraw()
		assert w.rect() == Rect{10, 5, 30, 8}
		assert w.content_rect() == match style {
			.none { Rect{10, 6, 30, 7} }
			.sides { Rect{11, 6, 28, 7} }
			else { interior }
		}
		assert [left, right, bottom, bottom + 1, bottom + w.w - 1].map(app.screen.cells[it].glyph) == glyphs[i]
		assert app.screen.cells[bottom].bg == app.theme.bg
		assert app.screen.cells[w.y * app.width + w.x + 1].glyph == '['
	}
	w.hide_bottom_border = true
	app.redraw()
	assert app.screen.cells[bottom].glyph == '⡇'
	assert app.screen.cells[bottom + 1].glyph == ' '
	w.hide_bottom_border = false
	app.theme.ascii = true
	app.redraw()
	assert app.screen.cells[left].glyph == '|' && app.screen.cells[bottom + 1].glyph == '-'
}

fn test_borderless_maximized_window_draws_and_accepts_input_at_its_edges() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut w := app.window('Client area', 30, 8)
		mut menu := w.add_menu('File')
		menu.menu_item('Open', none)
		mut body := canvas(1, 1, fn (mut c Ctl, mut screen Screen) {
			screen.fill(c.content_rect(), `X`, white, black)
		})
		body.mousefn = fn (mut c Ctl, e Event, mut _ App) bool {
			if e.button != .left || !e.pressed || e.motion { return false }
			c.data++
			return true
		}
		w.add(mut body)
		app.maximize(mut w)
		area := app.work_area()
		app.redraw()
		framed_body := body.rect()

		app.window_border = .none
		app.redraw()
		assert w.rect() == area && w.maximized
		assert body.rect() == Rect{area.x, area.y + 2, area.w, area.h - 2}
		left, right, bottom := area.x, area.x + area.w - 1, area.y + area.h - 1
		menu_y := area.y + 1
		assert menu.x == left + 1 && menu.y == menu_y
		assert app.screen.cells[menu_y * app.width + left].bg == app.theme.menu_bg
		assert app.screen.cells[menu_y * app.width + right].bg == app.theme.menu_bg
		window_mouse_click(mut app, menu.x, menu.y)
		assert app.popups.len == 1
		app.close_popups()

		for i, cell in [[left, body.y], [right, body.y], [left + 1, bottom]] {
			x, y := cell[0], cell[1]
			assert app.screen.cells[y * app.width + x].glyph == 'X'
			window_mouse_click(mut app, x, y)
			assert same_ctl(app.hover, body) && body.data == i + 1
			assert w.rect() == area && app.drag == none
		}
		assert app.screen.cells[bottom * app.width + left].glyph == 'X'
		assert app.screen.cells[bottom * app.width + right].glyph == 'X'

		app.window_border = .sides
		app.redraw()
		assert body.rect() == Rect{framed_body.x, framed_body.y, framed_body.w, framed_body.h + 1}
		assert app.screen.cells[bottom * app.width + left].glyph == '│'
		assert app.screen.cells[bottom * app.width + left + 1].glyph == 'X'
		assert app.screen.cells[bottom * app.width + right].glyph == '│'
		window_mouse_click(mut app, left + 1, bottom)
		assert body.data == 4 && same_ctl(app.hover, body) && app.drag == none

		app.window_border = .single
		app.redraw()
		assert body.rect() == framed_body && w.rect() == area
	}
}

fn test_window_button_layouts_draw_and_click_each_enabled_control() {
	for macos in [false, true] {
		for controls in 0 .. 16 {
			order := if macos { [window_close, window_menu, window_minimize] }
				else { [window_minimize, window_maximize, window_close] }
			buttons := order.filter(controls & it != 0)
			if macos {
				mut app := new_app()
				app.macos_buttons = true
				mut w := app.window('X'.repeat(80), 40, 8)
				w.controls = controls
				app.redraw()
				assert app.window_title_layout(w).maximize == -1
				row := w.y * app.width + w.x
				assert !app.screen.cells[row .. row + w.w].map(it.glyph).join('').contains('[□]')
			}
			for control in [window_menu, window_close, window_minimize, window_maximize] {
				if controls & control == 0 || (macos && control == window_maximize) { continue }
				for column in 0 .. 3 {
					mut app := new_app()
					app.macos_buttons = macos
					mut w := app.window('X'.repeat(80), 40, 8)
					w.controls = controls
					app.redraw()
					original := w.rect()
					offset := if !macos && control == window_menu {
						1
					} else if macos { 1 + buttons.index(control) * 3 }
						else { w.w - 1 - (buttons.len - buttons.index(control)) * 3 }
					x, y := w.x + offset, w.y
					glyphs := match control {
						window_menu { '[=]' }
						window_close { '[■]' }
						window_minimize { '[_]' }
						else { '[□]' }
					}
					at := y * app.width + x
					assert app.screen.cells[at .. at + 3].map(it.glyph).join('') == glyphs
					window_mouse_click(mut app, x + column, y)
					match control {
						window_menu { assert app.popups.len == 1 && !w.closed && !w.minimized && !w.maximized }
						window_close { assert w.closed }
						window_minimize { assert w.minimized && !w.closed }
						else {
							assert w.maximized && w.rect() == app.work_area()
							app.redraw()
							restore_x := w.x + if macos { offset } else { w.w - original.w + offset }
							restore_at := w.y * app.width + restore_x
							assert app.screen.cells[restore_at .. restore_at + 3].map(it.glyph).join('') == '[▣]'
							window_mouse_click(mut app, restore_x + column, w.y)
							assert !w.maximized && w.rect() == original
						}
					}
					assert app.drag == none && app.placement == none
				}
			}
		}
	}
}

fn test_macos_title_clipping_and_dragging_keep_buttons_clear() {
	mut app := new_app()
	app.macos_buttons = true
	mut w := app.window('界'.repeat(80), 40, 8)
	app.redraw()
	row := w.y * app.width + w.x
	assert app.screen.cells[row + 1 .. row + 10].map(it.glyph).join('') == '[■][=][_]'
	assert app.screen.cells[row + 36].glyph == '界' && app.screen.cells[row + 37].continuation
	assert app.screen.cells[row + 38].glyph == ' ' && app.screen.cells[row + 39].glyph == ' '
	x, y := w.x + 15, w.y
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: x + 3, y: y + 2, button: .left, pressed: true, motion: true })
	app.dispatch(Event{ kind: .mouse, x: x + 3, y: y + 2, button: .left })
	assert w.x + 15 == x + 3 && w.y == y + 2
	assert !w.closed && !w.minimized && !w.maximized && app.popups.len == 0
	window_mouse_click(mut app, w.x + 15, w.y)
	window_mouse_click(mut app, w.x + 15, w.y)
	assert w.maximized
}

fn test_window_titlebars_use_their_own_colors_and_clear_the_top_frame_line() {
	mut app := new_app()
	app.desktop = false
	mut first := app.window('Title', 40, 8)
	app.redraw()
	row := first.y * app.width + first.x
	for cell in app.screen.cells[row..row + first.w] {
		assert cell.bg == app.theme.title_bg && cell.fg == app.theme.title
		assert cell.glyph != '═'
	}
	assert app.screen.cells[row + 4].glyph == ' '
	assert app.screen.cells[row].glyph == ' ' && app.screen.cells[row + 39].glyph == ' '
	assert app.screen.cells[row + app.width + 1].bg == app.theme.bg
	mut second := app.window('Active', 20, 6)
	second.x = 50
	second.y = 10
	app.redraw()
	for cell in app.screen.cells[row..row + first.w] {
		assert cell.bg == app.theme.inactive_title_bg && cell.fg == app.theme.inactive_title
	}
	app.dim_inactive = false
	app.redraw()
	assert app.screen.cells[row + 1].bg == app.theme.title_bg
	assert app.screen.cells[row + 1].fg == app.theme.title
	app.dim_inactive = true
	app.raise(mut first)
	app.redraw()
	assert app.screen.cells[row + 1].bg == app.theme.title_bg
	assert app.screen.cells[row + 1].fg == app.theme.title
}

fn test_title_gradient_covers_text_controls_and_both_ends_of_the_titlebar() {
	for background in [blue, color_256(130), color_rgb(80, 120, 160)] {
		mut app := new_app()
		app.desktop = false
		app.title_gradient = true
		app.theme.title_bg = background
		app.theme.inactive_title_bg = background
		mut w := app.window('Gradient', 40, 8)
		mut other := app.window('Other', 20, 6)
		other.x = 50
		other.y = 10
		for active in [false, true] {
			if active { app.raise(mut w) }
			app.redraw()
			row := w.y * app.width + w.x
			cells := app.screen.cells[row..row + w.w].clone()
			assert cells[0].bg != cells.last().bg
			assert color_as_rgb(cells[0].bg) == color_as_rgb(background)
			assert cells.last().bg == if active { app.theme.title_bg_end } else { app.theme.inactive_title_bg_end }
			for cell in cells {
				assert cell.fg == if active { app.theme.title } else { app.theme.inactive_title }
				assert cell.bg & 0x1000000 != 0
			}
			assert cells[0].glyph == ' ' && cells.last().glyph == ' '
			assert cells[6..14].map(it.glyph).join('') == 'Gradient'
			assert cells[30..39].map(it.glyph).join('') == '[_][□][■]'
		}
	}
}

fn test_window_minimum_size_limits_and_resizing() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tiny', 1, 1)
	assert w.w == 16 && w.h == 3 && w.min_w == 16 && w.min_h == 3
	assert app.set_size_limits(mut w, 1, 1, 8, 2)
	assert w.w == 16 && w.h == 3 && w.max_w == 16 && w.max_h == 3
	assert app.set_size_limits(mut w, 16, 3, 0, 0)
	w.w = 30
	w.h = 10
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: w.x + w.w - 1, y: w.y + w.h - 1, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: 0, y: 0, button: .left, pressed: true, motion: true })
	app.dispatch(Event{ kind: .mouse, x: 0, y: 0, button: .left })
	assert w.w == 16 && w.h == 3
	app.begin_placement(mut w, true)
	for _ in 0 .. 30 {
		app.dispatch(Event{ key: int(Key.left) })
		app.dispatch(Event{ key: int(Key.up) })
	}
	app.dispatch(Event{ key: int(Key.enter) })
	assert w.w == 16 && w.h == 3
	app.width = 12
	app.height = 2
	app.tile()
	assert w.w == 16 && w.h == 3
	app.cascade()
	assert w.w == 16 && w.h == 3
	assert app.set_size_limits(mut w, 20, 6, 0, 0)
	app.cascade()
	assert w.w == 20 && w.h == 6
}

fn test_top_bar_reserves_first_row_for_windows_dialogs_and_placement() {
	mut app := new_app()
	app.bar_top = true
	mut w := app.window('Top', 30, 8)
	app.maximize(mut w)
	assert w.y == 1 && w.h == 23
	app.dispatch(Event{ kind: .resize, width: 100, height: 30 })
	app.redraw()
	assert w.y == 1 && w.h == 29
	for side in [TileSide.left, .right, .top, .bottom] {
		app.tile_side(mut w, side)
		assert w.y >= 1 && w.y + w.h == if side == .top { 15 } else { 30 }
	}
	mut second := app.window('Second', 30, 8)
	app.tile()
	assert w.y == 1 && second.y == 1
	app.cascade()
	assert w.y == 1 && second.y == 2
	app.begin_placement(mut w, false)
	app.dispatch(Event{ key: int(Key.up), shift: true })
	assert w.y == 1
	app.redraw()
	assert app.screen.cells[..4].map(it.glyph).join('') == 'Move'
	app.dispatch(Event{ key: int(Key.enter) })
	app.raise(mut w)
	app.redraw()
	app.dispatch(Event{ kind: .mouse, x: w.x + 5, y: w.y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: w.x + 5, y: 0, button: .left, pressed: true, motion: true })
	app.dispatch(Event{ kind: .mouse, button: .left })
	assert w.y == 1
	mut body := label('Dialog body')
	mut dialog := app.dialog('Centered', mut body)
	assert dialog.y == 1 + (29 - dialog.h) / 2
	app.notify('Notice', 0)
	app.redraw()
	assert app.notices[0].rect.y + 3 == 30
	app.bar_always = false
	app.maximize(mut w)
	assert w.y == 0 && w.h == 30
	app.minimize(mut second)
	app.redraw()
	assert w.y == 1 && w.h == 29
}

fn test_terminal_resize_keeps_windows_inside_the_workspace() {
	for bar_top in [false, true] {
		for bar_always in [false, true] {
			mut app := new_app()
			app.width = 100
			app.height = 40
			app.bar_top = bar_top
			app.bar_always = bar_always
			inside := app.window('Inside', 20, 5)
			original := inside.rect()
			mut displaced := app.window('Displaced', 25, 8)
			displaced.x = 70
			displaced.y = 25
			original_displaced := displaced.rect()
			mut oversized := app.window('Oversized', 90, 30)
			mut field := entry('Keep this text', 0)
			oversized.add(mut field)
			app.set_focus(field)
			order := app.windows.clone()
			app.dispatch(Event{ kind: .resize, width: 40, height: 12 })
			area := app.work_area()
			assert inside.w == original.w && inside.h == original.h
			assert oversized.w == 40 && oversized.h == area.h
			for w in app.windows {
				assert w.x >= area.x && w.x + w.w <= area.x + area.w
				assert w.y >= area.y && w.y + w.h <= area.y + area.h
			}
			assert app.windows == order && same_ctl(app.focus, field) && field.text() == 'Keep this text'
			app.raise(mut displaced)
			app.redraw()
			app.dispatch(Event{ kind: .mouse, x: displaced.x + 2, y: displaced.y, button: .left, pressed: true })
			assert app.popups.len == 1 && (app.popups[0].popup_owner or { panic('expected popup owner') }).kids[0].link == ?&Ctl(displaced)
			app.close_popups()
			app.dispatch(Event{ kind: .resize, width: 100, height: 40 })
			assert displaced.rect() == original_displaced && inside.rect() == original
		}
	}
}

fn test_terminal_resize_keeps_minimized_hidden_and_restored_windows_reachable() {
	mut app := new_app()
	mut minimized := app.window('Minimized', 25, 8)
	minimized.x = 50
	minimized.y = 15
	app.minimize(mut minimized)
	mut hidden := app.window('Hidden', 30, 10)
	hidden.x = 45
	hidden.y = 12
	hidden.hidden = true
	mut maximized := app.window('Maximized', 25, 8)
	maximized.x = 50
	maximized.y = 15
	app.maximize(mut maximized)
	saved := maximized.saved
	app.dispatch(Event{ kind: .resize, width: 30, height: 10 })
	assert maximized.rect() == Rect{0, 0, 30, 9}
	assert maximized.saved == saved && minimized.minimized && hidden.hidden
	app.raise(mut minimized)
	assert !minimized.minimized && minimized.rect() == Rect{5, 1, 25, 8}
	hidden.hidden = false
	app.raise(mut hidden)
	assert hidden.rect() == Rect{0, 0, 30, 9}
	app.restore(mut maximized)
	assert !maximized.maximized && maximized.rect() == Rect{19, 8, 25, 8}
}

fn test_terminal_resize_preserves_minimum_sizes_and_cancels_stale_placement() {
	mut app := new_app()
	app.bar_top = true
	mut w := app.window('Bounded', 30, 10)
	assert app.set_size_limits(mut w, 24, 6, 40, 12)
	app.begin_placement(mut w, false)
	app.dispatch(Event{ key: int(Key.right), shift: true })
	app.drag = w
	app.dispatch(Event{ kind: .resize, width: 12, height: 3 })
	assert app.placement == none && app.drag == none && app.scroll_drag == none
	assert w.rect() == Rect{0, 1, 24, 6}
	app.redraw()
	assert app.screen.cells[app.width..app.width + 4].map(it.glyph).join('') == ' [=]'
	app.dispatch(Event{ kind: .resize, width: 80, height: 24 })
	app.dispatch(Event{ key: int(Key.escape) })
	// Both attached and floating axes recover their original geometry.
	assert w.rect() == Rect{2, 1, 30, 10}
}

fn test_new_windows_fit_the_workspace_and_bar_changes_keep_the_title_visible() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut w := app.window('Oversized', 100, 40)
		assert w.rect() == Rect{0, if bar_top { 1 } else { 0 }, 80, 23}
		w.x = 10
		w.y = 20
		w.w = 30
		w.h = 4
		app.redraw()
		assert w.y == 20 && w.h == 4
		app.bar_top = !bar_top
		app.redraw()
		assert w.y == 20 && w.h == 4
		app.bar_always = false
		w.x = 0
		w.y = 0
		w.w = 80
		w.h = 24
		app.redraw()
		assert w.rect() == Rect{0, 0, 80, 24}
		mut second := app.window('Minimized', 20, 5)
		app.minimize(mut second)
		app.redraw()
		assert w.rect() == Rect{0, if app.bar_top { 1 } else { 0 }, 80, 24}
	}
}

fn test_offscreen_windows_keep_the_title_draggable_and_the_menu_usable() {
	for bar_top in [false, true] {
		for macos in [false, true] {
			mut app := new_app()
			app.bar_top = bar_top
			app.macos_buttons = macos
			mut w := app.window('Window title', 30, 8)
			area := app.work_area()
			app.redraw()
			app.dispatch(Event{kind: .mouse, x: app.window_title_layout(w).start, y: w.y, button: .left, pressed: true})
			app.dispatch(Event{kind: .mouse, x: app.width - 1, y: app.height - 1, button: .left, pressed: true, motion: true})
			app.dispatch(Event{kind: .mouse, x: app.width - 1, y: app.height - 1, button: .left})
			edge := w.rect()
			assert edge.x + edge.w > area.w && edge.y == area.y + area.h - 1
			assert edge.w == 30 && edge.h == 8
			app.maximize(mut w)
			app.restore(mut w)
			assert w.rect() == edge

			app.redraw()
			row := w.y * app.width
			assert app.screen.cells[row..row + app.width].map(it.glyph).join('').ends_with('Windo')
			window_mouse_click(mut app, app.window_title_layout(w).menu + 1, w.y)
			assert app.popups.len == 1
			for _ in 0 .. 5 { app.dispatch(Event{key: int(Key.down)}) }
			app.dispatch(Event{key: int(Key.enter)})
			assert same_ctl(app.placement, w) && app.placement_resize
			app.dispatch(Event{key: int(Key.left)})
			assert w.rect() == Rect{edge.x, edge.y, 29, edge.h}
			app.dispatch(Event{key: int(Key.right), shift: true})
			assert w.rect() == Rect{edge.x, edge.y, 34, edge.h}
			app.dispatch(Event{key: int(Key.escape)})
			assert w.rect() == edge

			window_mouse_click(mut app, app.window_title_layout(w).menu + 1, w.y)
			assert app.popups.len == 1
			for _ in 0 .. 4 { app.dispatch(Event{key: int(Key.down)}) }
			app.dispatch(Event{key: int(Key.enter)})
			assert same_ctl(app.placement, w) && !app.placement_resize
			for _ in 0 .. 30 {
				app.dispatch(Event{key: int(Key.left), shift: true})
				app.dispatch(Event{key: int(Key.up), shift: true})
			}
			app.dispatch(Event{key: int(Key.enter)})
			assert w.x < area.x && w.y == area.y
			app.redraw()
			left_title := app.screen.cells[w.y * app.width..(w.y + 1) * app.width].map(it.glyph).join('')
			assert left_title.contains('[=]') && left_title.contains('Windo')
			window_mouse_click(mut app, app.window_title_layout(w).menu + 1, w.y)
			assert app.popups.len == 1
			app.dispatch(Event{key: int(Key.escape)})

			x, y := app.window_title_layout(w).start, w.y
			target_x := x - w.x
			app.dispatch(Event{kind: .mouse, x: x, y: y, button: .left, pressed: true})
			app.dispatch(Event{kind: .mouse, x: target_x, y: y + 2, button: .left, pressed: true, motion: true})
			app.dispatch(Event{kind: .mouse, x: target_x, y: y + 2, button: .left})
			assert w.rect() == Rect{0, y + 2, 30, 8}

			app.begin_placement(mut w, false)
			window_mouse_click(mut app, app.width - 15, y + 2)
			assert w.x == app.width - (if macos { 17 } else { 15 })
		}
	}
}

fn test_minimum_width_windows_keep_five_title_columns_when_clipped() {
	for macos in [false, true] {
		mut app := new_app()
		app.macos_buttons = macos
		mut w := app.window('Window title', 16, 5)
		app.move(mut w, app.width - 1, app.height - 1)
		app.redraw()
		row := app.screen.cells[w.y * app.width..(w.y + 1) * app.width].map(it.glyph).join('')
		assert row.contains('[=]') && row.ends_with('Windo')
	}
}

fn test_maximized_corner_drag_resizes_from_current_bounds_and_preserves_the_opposite_corner() {
	for style in [WindowBorderStyle.double, .none] {
		for bar_top in [false, true] {
			for from_left in [false, true] {
				for from_top in [false, true] {
					mut app := new_app()
					app.window_border = style
					app.bar_top = bar_top
					mut w := app.window('Maximized', 30, 8)
					app.maximize(mut w)
					area := app.work_area()
					x := if from_left { w.x } else { w.x + w.w - 1 }
					y := if from_top { w.y } else { w.y + w.h - 1 }
					app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
					app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true, motion: true })
					assert w.maximized && w.rect() == area && same_ctl(app.drag, w)
					new_x := x + if from_left { 7 } else { -7 }
					new_y := y + if from_top { 3 } else { -3 }
					app.dispatch(Event{ kind: .mouse, x: new_x, y: new_y, button: .left, pressed: true, motion: true })
					resized := Rect{area.x + if from_left { 7 } else { 0 },
						area.y + if from_top { 3 } else { 0 }, area.w - 7, area.h - 3}
					assert !w.maximized && w.rect() == resized
					app.redraw()
					assert w.rect() == resized
					app.dispatch(Event{ kind: .mouse, x: new_x, y: new_y, button: .left })
					assert app.drag == none
					app.maximize(mut w)
					app.restore(mut w)
					assert w.rect() == resized
				}
			}
		}
	}
}

fn test_maximized_frame_resize_respects_size_limits_and_only_unmaximizes_when_size_changes() {
	mut app := new_app()
	mut w := app.window('Maximized', 30, 8)
	assert app.set_size_limits(mut w, 24, 6, 50, 12)
	app.maximize(mut w)
	area := app.work_area()
	app.dispatch(Event{ kind: .mouse, x: w.x, y: w.y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: 5, y: 2, button: .left, pressed: true, motion: true })
	assert !w.maximized && w.rect() == Rect{30, area.y + area.h - 12, 50, 12}
	app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left, pressed: true, motion: true })
	assert w.rect() == Rect{56, area.y + area.h - 6, 24, 6}
	app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left })
	assert app.set_size_limits(mut w, 16, 3, 0, 0)
	app.maximize(mut w)
	x, y := w.x + w.w - 1, w.y + w.h - 1
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left, pressed: true, motion: true })
	assert w.maximized && w.rect() == area
	app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left })
	assert w.maximized && app.drag == none
	// Side borders resize only their horizontal axis.
	app.dispatch(Event{ kind: .mouse, x: w.x, y: w.y + 3, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: 10, y: w.y + 6, button: .left, pressed: true, motion: true })
	assert !w.maximized && w.rect() == Rect{10, area.y, area.w - 10, area.h}
	app.dispatch(Event{ kind: .mouse, x: 10, y: w.y + 6, button: .left })
}

fn test_frame_and_placement_resize_respect_the_bar_and_preserve_the_fixed_edges() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.bar_top = bar_top
		mut w := app.window('Resize', 30, 8)
		w.x = 10
		w.y = 5
		app.redraw()
		app.dispatch(Event{ kind: .mouse, x: 39, y: 12, button: .left, pressed: true })
		app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left, pressed: true, motion: true })
		assert w.rect() == Rect{10, 5, 70, if bar_top { 19 } else { 18 }}
		app.dispatch(Event{ kind: .mouse, button: .left })
		w.layout(Rect{10, 5, 30, 8})
		app.dispatch(Event{ kind: .mouse, x: 10, y: 5, button: .left, pressed: true })
		app.dispatch(Event{ kind: .mouse, x: -100, y: -100, button: .left, pressed: true, motion: true })
		assert w.rect() == Rect{0, if bar_top { 1 } else { 0 }, 40, if bar_top { 12 } else { 13 }}
		app.dispatch(Event{ kind: .mouse, button: .left })
		w.layout(Rect{10, 5, 30, 8})
		app.begin_placement(mut w, true)
		for _ in 0 .. 30 {
			app.dispatch(Event{ key: int(Key.right), shift: true })
			app.dispatch(Event{ key: int(Key.down), shift: true })
		}
		assert w.rect() == Rect{10, 5, 70, if bar_top { 19 } else { 18 }}
		app.dispatch(Event{ key: int(Key.escape) })
		assert w.rect() == Rect{10, 5, 30, 8}
		app.begin_placement(mut w, true)
		app.dispatch(Event{ kind: .mouse, x: 200, y: 200, button: .left, pressed: true })
		assert w.rect() == Rect{10, 5, 70, if bar_top { 19 } else { 18 }}
	}
}

fn test_tiling_and_cascading_keep_minimum_sized_windows_inside_the_workspace() {
	for bar_top in [false, true] {
		mut app := new_app()
		app.height = 10
		app.bar_top = bar_top
		for i in 0 .. 4 {
			mut w := app.window('Window ${i}', 30, 6)
			assert app.set_size_limits(mut w, 20, 6, 0, 0)
		}
		for side in [TileSide.left, .right, .top, .bottom] {
			for mut w in app.windows.clone() { app.tile_side(mut w, side) }
			for w in app.windows {
				assert w.y >= int(bar_top) && w.y + w.h <= 9 + int(bar_top)
			}
		}
		app.tile()
		for w in app.windows {
			assert w.y >= int(bar_top) && w.y + w.h <= 9 + int(bar_top)
		}
		app.cascade()
		for w in app.windows {
			assert w.y >= int(bar_top) && w.y + w.h <= 9 + int(bar_top)
		}
	}
}

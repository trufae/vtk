module vtk

fn test_mouse_hook_cannot_capture_or_activate_a_transferred_button() {
	mut app := new_app()
	mut other := new_app()
	defer { app.fini(); other.fini() }
	mut origin := app.window('Origin', 30, 8)
	mut target := other.window('Target', 30, 8)
	for consumed in [false, true] {
		mut button := button('Move')
		button.link = target
		button.mouse_capture = true
		button.changed = fn (mut c Ctl, mut _ App) { c.data++ }
		button.mousefn = fn [consumed] (mut c Ctl, _ Event, mut _ App) bool {
			mut destination := c.link or { return false }
			destination.add(mut c)
			return consumed
		}
		origin.add(mut button)
		app.redraw()
		rect := button.rect()
		app.dispatch(Event{kind: .mouse, x: rect.x, y: rect.y, button: .left, pressed: true})
		assert button.owner_window() == ?&Ctl(target) && button.data == 0 && app.drag == none
	}
}

@[heap]
struct HoverLog {
mut:
	events []string
}

fn record_enter(mut c Ctl, mut app App) {
	assert c.hovered && app.hovered_ctl() == ?&Ctl(&c)
	mut log := c.context[HoverLog]() or { panic('missing callback context') }
	log.events << 'enter:${c.text()}'
}

fn record_leave(mut c Ctl, mut app App) {
	assert !c.hovered && app.hovered_ctl() != ?&Ctl(&c)
	mut log := c.context[HoverLog]() or { panic('missing callback context') }
	log.events << 'leave:${c.text()}'
}

fn watch_hover(mut c Ctl, log &HoverLog) {
	c.set_context(log)
	c.mouse_enter = record_enter
	c.mouse_leave = record_leave
}

fn pointer_move(mut app App, x int, y int) {
	app.dispatch(Event{ kind: .mouse, x: x, y: y, motion: true })
}

fn test_control_tooltip_fits_the_top_right_edge_and_clears_on_focus_loss() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Window', 30, 8)
	app.maximize(mut w)
	w.set_tooltip('Window actions')
	app.redraw()
	pointer_move(mut app, app.width - 1, 0)
	app.step(0)
	tip := 2 * app.width - 2
	assert app.screen.cells[tip].glyph == '◤'
	assert app.screen.cells[tip - 1].bg == app.theme.tool_bg
	assert app.snapshot().contains('Window actions')
	w.set_tooltip('界')
	app.step(0)
	assert app.screen.cells[tip - 3].glyph == '界' && app.screen.cells[tip - 2].continuation
	assert !app.snapshot().contains('Window actions')
	app.dispatch(Event{kind: .focus_out})
	app.step(0)
	assert app.screen.cells[tip].glyph != '◤'
	assert !app.snapshot().contains('界')
}

fn count_click(mut c Ctl, mut app App) {
	c.value++
	app.dirty = true
}

fn test_mouse_input_idle_drag_release_focus_and_chunking() {
	sequence := '\x1b[<35;301;42M'
	for split_at in 1 .. sequence.len {
		mut input := Input{}
		assert input.feed(sequence[..split_at]).len == 0
		events := input.feed(sequence[split_at..])
		assert events.len == 1
		e := events[0]
		assert e.kind == .mouse && e.motion && e.button == .none && !e.pressed
		assert e.x == 300 && e.y == 41
	}
	mut input := Input{}
	events := input.feed('\x1b[<0;4;3M\x1b[<32;5;3M\x1b[<0;5;3m\x1b[I\x1b[Oa')
	assert events.len == 6
	assert events[0].button == .left && events[0].pressed && !events[0].motion
	assert events[1].button == .left && events[1].pressed && events[1].motion
	assert events[2].button == .left && !events[2].pressed
	assert events[3].kind == .focus_in && events[4].kind == .focus_out
	assert events[5].kind == .key && events[5].key == `a`
}

fn test_hover_transitions_do_not_activate_or_focus_controls() {
	mut app := new_app()
	app.desktop = false
	mut log := &HoverLog{}
	mut w := app.window('Hover', 30, 8)
	mut body := box(true)
	mut one := button('One')
	mut two := button('Two')
	watch_hover(mut one, log)
	watch_hover(mut two, log)
	one.changed = count_click
	two.changed = count_click
	body.add(mut one)
	body.add(mut two)
	w.add(mut body)
	app.redraw()
	app.set_focus(two)
	pointer_move(mut app, one.x, one.y)
	pointer_move(mut app, one.x + 1, one.y)
	app.redraw()
	assert log.events == ['enter:One']
	assert one.value == 0 && two.value == 0 && same_ctl(app.focus, two)
	pointer_move(mut app, two.x, two.y)
	assert log.events == ['enter:One', 'leave:One', 'enter:Two']
	assert !one.hovered && two.hovered
	app.dispatch(Event{ kind: .mouse, x: one.x, y: one.y, button: .left, pressed: true })
	assert same_ctl(app.focus, one) && one.value == 1
	app.dispatch(Event{ kind: .mouse, x: two.x, y: two.y, button: .left, pressed: true, motion: true })
	app.dispatch(Event{ kind: .mouse, x: two.x, y: two.y, button: .left })
	assert one.value == 1 && two.value == 0 && same_ctl(app.focus, one)
	pointer_move(mut app, 0, 0)
	assert (app.hovered_ctl() == none) && !two.hovered
	assert log.events.last() == 'leave:Two'
}

fn test_hover_paints_controls_and_custom_canvas_without_relayout() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Hover colors', 32, 10)
	mut body := box(true)
	mut run := button('Run')
	mut disabled := button('Unavailable')
	disabled.disabled = true
	mut custom := canvas(8, 1, fn (mut c Ctl, mut screen Screen) {
		screen.fill(c.content_rect(), ` `, white, hover_background(blue, white, c.is_hovered()))
	})
	body.add(mut run)
	body.add(mut disabled)
	body.add(mut custom)
	w.add(mut body)
	app.set_focus(run)
	app.redraw()
	base := app.screen.cells.clone()
	at := run.y * app.width + run.x
	canvas_at := custom.y * app.width + custom.x
	pointer_move(mut app, run.x, run.y)
	assert !app.dirty
	app.step(0)
	assert app.screen.cells[at].bg != base[at].bg
	assert app.screen.cells[at].fg == base[at].fg
	assert run.has_focus()
	pointer_move(mut app, disabled.x, disabled.y)
	app.step(0)
	assert app.screen.cells == base
	pointer_move(mut app, custom.x, custom.y)
	app.step(0)
	assert app.screen.cells[canvas_at].bg != base[canvas_at].bg
	app.dispatch(Event{kind: .focus_out})
	app.step(0)
	assert app.screen.cells == base
}

fn test_hover_repaints_each_radio_row_without_changing_selection() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Radio', 24, 8)
	mut choices := radio()
	choices.add_item('One')
	choices.add_item('Two')
	w.add(mut choices)
	app.redraw()
	base := app.screen.cells.clone()
	first := choices.y * app.width + choices.x
	second := first + app.width
	pointer_move(mut app, choices.x, choices.y)
	app.step(0)
	assert choices.is_hovered() && app.screen.cells[first].bg != base[first].bg
	pointer_move(mut app, choices.x, choices.y + 1)
	app.step(0)
	assert app.screen.cells[first] == base[first]
	assert app.screen.cells[second].bg != base[second].bg
	assert choices.value == -1
}

fn test_hover_rechecks_tabs_visibility_detach_and_lifecycle() {
	mut app := new_app()
	app.desktop = false
	mut log := &HoverLog{}
	mut w := app.window('Tabs', 30, 10)
	mut pages := tabs()
	mut one := button('One')
	mut two := button('Two')
	watch_hover(mut one, log)
	watch_hover(mut two, log)
	pages.add_tab('First', mut one)
	pages.add_tab('Second', mut two)
	w.add(mut pages)
	app.redraw()
	pointer_move(mut app, one.x, one.y)
	pages.value = 1
	app.redraw()
	assert log.events == ['enter:One', 'leave:One', 'enter:Two']
	two.disabled = true
	app.redraw()
	assert !two.hovered && (app.hovered_ctl() == none)
	two.disabled = false
	app.redraw()
	assert two.hovered
	two.detach()
	app.redraw()
	assert !two.hovered && app.hovered_ctl() != ?&Ctl(two)
	mut page := pages.kids[1]
	page.add(mut two)
	app.redraw()
	assert two.hovered
	app.minimize(mut w)
	assert !two.hovered && (app.hovered_ctl() == none)
	app.raise(mut w)
	app.redraw()
	assert two.hovered
	assert app.close(mut w)
	assert !two.hovered && (app.hovered_ctl() == none)
}

fn test_hover_respects_occlusion_modals_popups_notices_and_clipping() {
	mut app := new_app()
	app.desktop = false
	app.width = 44
	app.height = 13
	mut back := app.window('Back', 40, 12)
	mut one := button('One')
	back.add(mut one)
	mut front := app.window('Front', 40, 12)
	front.x = back.x
	front.y = back.y
	mut two := button('Two')
	front.add(mut two)
	app.redraw()
	pointer_move(mut app, two.x, two.y)
	assert two.hovered && !one.hovered
	front.hidden = true
	app.redraw()
	assert one.hovered && !two.hovered
	front.hidden = false
	front.x = 24
	front.w = 20
	front.h = 6
	assert app.begin_modal(mut front, none, .desktop)
	app.redraw()
	assert (app.hovered_ctl() == none)
	order := app.windows.clone()
	focus := app.focus
	pointer_move(mut app, one.x, one.y)
	assert app.windows == order && same_ctl(app.focus, focus)
	front.clear_modality()
	mut menu := context_menu()
	mut item := menu.menu_item('Action', count_click)
	app.open_menu(menu, one.x - 1, one.y - 1)
	app.redraw()
	assert item.hovered && !one.hovered
	item.disabled = true
	app.redraw()
	assert (app.hovered_ctl() == none)
	app.close_popups()
	app.redraw()
	assert one.hovered
	// A notice's rectangle is laid out before hover is recalculated.
	pointer_move(mut app, app.width - 10, app.height - 2)
	assert one.hovered
	app.notify('Overlay', 0)
	app.redraw()
	mut n := app.notices[0]
	assert (app.hovered_ctl() == none)
	n.closed = true
	app.redraw()
	assert app.hovered_ctl() == ?&Ctl(one)
	mut viewport := scroll()
	mut wide := label('a long clipped row\nsecond\nthird')
	viewport.add(mut wide)
	one.detach()
	back.add(mut viewport)
	back.w = 15
	back.h = 4
	app.redraw()
	pointer_move(mut app, viewport.x, viewport.y)
	assert wide.hovered
	pointer_move(mut app, viewport.x + viewport.w - 1, viewport.y)
	assert !wide.hovered && viewport.hovered
	pointer_move(mut app, back.x, viewport.y)
	assert !wide.hovered && back.hovered
}

fn leave_hides_next(mut c Ctl, mut app App) {
	record_leave(mut c, mut app)
	mut next := c.link or { return }
	next.hidden = true
	app.redraw()
}

fn destroy_on_enter(mut c Ctl, mut app App) {
	record_enter(mut c, mut app)
	app.destroy_ctl(mut c)
}

fn record_destroy(mut c Ctl, mut app App) {
	assert !c.hovered && app.hovered_ctl() != ?&Ctl(&c)
	mut log := c.context[HoverLog]() or { panic('missing callback context') }
	log.events << 'destroy:${c.text()}'
}

fn test_hover_callbacks_can_mutate_and_destroy_controls() {
	mut app := new_app()
	app.desktop = false
	mut log := &HoverLog{}
	mut w := app.window('Callbacks', 30, 8)
	mut body := box(true)
	mut one := button('One')
	mut two := button('Two')
	watch_hover(mut one, log)
	watch_hover(mut two, log)
	one.link = two
	one.mouse_leave = leave_hides_next
	body.add(mut one)
	body.add(mut two)
	w.add(mut body)
	app.redraw()
	pointer_move(mut app, one.x, one.y)
	pointer_move(mut app, two.x, two.y)
	assert log.events == ['enter:One', 'leave:One']
	assert !one.hovered && !two.hovered
	assert app.hovered_ctl() == ?&Ctl(body)
	one.mouse_leave = record_leave
	one.mouse_enter = destroy_on_enter
	one.destroy = record_destroy
	pointer_move(mut app, one.x, one.y)
	assert log.events == ['enter:One', 'leave:One', 'enter:One', 'leave:One', 'destroy:One']
	assert !one.hovered && app.hovered_ctl() != ?&Ctl(one) && body.kids.len == 1
}

fn pointer_canvas(mut c Ctl, mut screen Screen) {
	screen.text(c.x, c.y, 'A界BC', white, blue, 0)
}

fn assert_terminal_cells(t &Terminal, s &Screen) {
	for i, cell in s.cells {
		assert t.cells[i].glyph == cell.glyph
		assert t.cells[i].continuation == cell.continuation
	}
}

fn test_mouse_cursor_restores_unicode_cells_and_preserves_caret() {
	mut app := new_app()
	app.desktop = false
	app.width = 30
	app.height = 10
	mut w := app.window('Pointer', 24, 7)
	mut body := box(true)
	mut picture := canvas(8, 1, pointer_canvas)
	mut field := entry('typing', 0)
	body.add(mut picture)
	body.add(mut field)
	w.add(mut body)
	app.set_focus(field)
	app.redraw()
	base := app.screen.cells.clone()
	cx, cy := app.screen.cursor_x, app.screen.cursor_y
	mut terminal := new_terminal(app.width, app.height)
	terminal.feed(app.screen.diff())
	assert app.set_mouse_cursor(MouseCursor{ enabled: true, fg: color_rgb(20, 40, 60), bg: yellow, attr: bold })
	for x in [picture.x + 1, picture.x + 2, picture.x + 4] {
		pointer_move(mut app, x, picture.y)
		app.redraw()
		at := picture.y * app.width + x
		assert app.screen.cells[at].glyph == '█'
		assert app.screen.cells[at].fg == color_rgb(20, 40, 60)
		assert app.screen.cells[at].bg == yellow && app.screen.cells[at].attr == bold
		assert app.screen.cursor_x == cx && app.screen.cursor_y == cy
		terminal.feed(app.screen.diff())
		assert_terminal_cells(terminal, &app.screen)
	}
	previous := app.mouse_cursor
	for invalid in [`界`, `\u0301`, `\n`] {
		assert !app.set_mouse_cursor(MouseCursor{ enabled: true, glyph: invalid })
		assert app.mouse_cursor == previous
	}
	app.theme.ascii = true
	app.redraw()
	assert app.screen.cells[picture.y * app.width + picture.x + 4].glyph == '#'
	app.theme.ascii = false
	app.dispatch(Event{ kind: .focus_out })
	app.redraw()
	assert app.screen.cells == base
	mx, my := app.mouse_position()
	assert mx == -1 && my == -1
	assert (app.hovered_ctl() == none)
	app.dispatch(Event{ kind: .focus_in })
	app.redraw()
	assert app.screen.cells == base
	pointer_move(mut app, picture.x, picture.y)
	app.redraw()
	assert app.screen.cells[picture.y * app.width + picture.x].glyph == '█'
	assert app.set_mouse_cursor(MouseCursor{})
	app.redraw()
	assert app.screen.cells == base
	terminal.feed(app.screen.diff())
	assert_terminal_cells(terminal, &app.screen)
}

fn test_transparent_mouse_cursor_highlights_complete_graphemes() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Transparent pointer', 26, 6)
	mut picture := canvas(8, 1, fn (mut c Ctl, mut s Screen) {
		s.text(c.x, c.y, 'e\u0301', white, blue, bold | reverse)
		s.text(c.x + 1, c.y, '👩‍💻', white, blue, underline)
		s.put(c.x + 3, c.y, ` `, bright_white, bright_white, 0)
	})
	w.add(mut picture)
	app.redraw()
	base := app.screen.cells.clone()
	at := picture.y * app.width + picture.x
	mut terminal := new_terminal(app.width, app.height)
	terminal.feed(app.screen.diff())
	assert app.set_mouse_cursor(MouseCursor{ enabled: true, transparent: true })
	pointer_move(mut app, picture.x, picture.y)
	app.step(0)
	assert app.screen.cells[at] == Cell{ ...base[at], fg: bright_white, bg: black, attr: bold }
	terminal.feed(app.screen.diff())
	assert terminal.cells == app.screen.cells
	for x in [picture.x + 1, picture.x + 2] {
		pointer_move(mut app, x, picture.y)
		app.step(0)
		assert app.screen.cells[at] == base[at]
		assert app.screen.cells[at + 1] == Cell{ ...base[at + 1], fg: black, bg: bright_white }
		assert app.screen.cells[at + 2] == Cell{ ...base[at + 2], fg: black, bg: bright_white }
		terminal.feed(app.screen.diff())
		assert terminal.cells == app.screen.cells
	}
	pointer_move(mut app, picture.x + 3, picture.y)
	app.step(0)
	assert app.screen.cells[at .. at + 3] == base[at .. at + 3]
	assert app.screen.cells[at + 3] == Cell{ ...base[at + 3], bg: black }
	terminal.feed(app.screen.diff())
	assert terminal.cells == app.screen.cells
	app.dispatch(Event{ kind: .focus_out })
	app.step(0)
	assert app.screen.cells == base
	terminal.feed(app.screen.diff())
	assert terminal.cells == base
}

fn test_transparent_mouse_cursor_highlights_desktop_and_window_bar() {
	for preset in [Preset.dark, .light, .serial, .wineight] {
		mut app := new_app()
		app.theme = theme_preset(preset)
		app.set_bar_widget_enabled(desktop_clock_id, false)
		app.register('Test', fn (mut _ App) {})
		app.redraw()
		base := app.screen.cells.clone()
		bar := app.bar_y() * app.width
		mut terminal := new_terminal(app.width, app.height)
		terminal.feed(app.screen.diff())
		expected_bg := if preset == .light { black } else { bright_white }
		expected_fg := if preset == .light { bright_white } else { black }
		assert app.set_mouse_cursor(MouseCursor{ enabled: true, transparent: true })
		pointer_move(mut app, 0, 0)
		app.step(0)
		assert app.screen.cells[0] == Cell{ ...base[0], fg: expected_fg, bg: expected_bg }
		terminal.feed(app.screen.diff())
		assert terminal.cells == app.screen.cells
		pointer_move(mut app, 0, app.bar_y())
		app.step(0)
		assert app.screen.cells[0] == base[0]
		bar_fg, bar_bg := if preset == .wineight { bright_white, black } else { black, bright_white }
		assert app.screen.cells[bar] == Cell{ ...base[bar], fg: bar_fg, bg: bar_bg }
		terminal.feed(app.screen.diff())
		assert terminal.cells == app.screen.cells
	}
}

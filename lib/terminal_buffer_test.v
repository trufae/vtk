module vtk

fn test_scrollback_anchors_the_view_and_reuses_rows_at_capacity() {
	mut term := new_terminal(8, 2)
	term.history_limit = 4
	term.feed('\x1b[31mA\x1b[0m\r\nB\r\nC\r\nD')
	assert term.history_size() == 2
	term.view_offset = 2
	assert term.view_row(0)[0].glyph == 'A' && term.view_row(0)[0].fg == red
	term.feed('\r\nE\r\nF')
	assert term.view_offset == 4 && term.view_row(0)[0].glyph == 'A'
	storage := term.history[term.history_head].data
	term.feed('\r\nG')
	assert term.view_offset == 4 && term.view_row(0)[0].glyph == 'B' && term.view_damaged
	assert term.history.last().data != storage && term.history[0].data == storage
	live := term.cell_snapshot()
	term.feed('\x1b[3J')
	assert term.cell_snapshot() == live
	assert term.history.cap == 0 && term.view_offset == 0
}

fn test_alternate_screen_and_region_edits_keep_primary_history() {
	mut term := new_terminal(8, 3)
	term.feed('A\r\nB\r\nC\r\n\x1b[32mD')
	live, cursor := term.cell_snapshot(), term.current_cursor()
	assert term.history_size() == 1
	term.feed('\x1b[?1049h1\r\n2\r\n3\r\n4\r\n5\x1b[3J')
	assert term.history_size() == 0
	term.feed('\x1b[?1049l')
	assert term.cell_snapshot() == live && term.current_cursor() == cursor
	assert term.history_size() == 1 && term.history[0][0].glyph == 'A'
	term.feed('\x1b[1;2r\x1b[2;1H\n\x1b[r\x1b[M')
	assert term.history_size() == 1

	term.feed('\x1b[H12345678\x1b[?1049h\x1b[?1049l9')
	assert term.cells[7].glyph == '8' && term.cells[8].glyph == '9'
}

fn test_terminal_resize_keeps_the_cursor_row_and_crops_wide_glyphs() {
	mut term := new_terminal(6, 3)
	term.feed('one\r\nab界\r\nlast')
	term.resize(3, 2)
	assert term.history_size() == 1 && term.history[0][0].glyph == 'o'
	assert term.cy == 1 && term.cells[3].glyph == 'l'
	assert term.cells[2].glyph == ' ' && !term.cells[2].continuation
}

fn test_terminal_wheel_groups_host_bursts_and_uses_configured_lines() {
	mut app := new_app()
	defer { app.fini() }
	app.desktop = false
	mut window := app.window('Terminal', 24, 8)
	mut pane := &Ctl{kind: .terminal, term: new_terminal(10, 4), focusable: true, scrollbar: true}
	window.add(mut pane)
	app.set_focus(pane)
	app.redraw()
	mut term := pane.term or { panic('expected a terminal') }
	for i in 0 .. 20 { term.feed('line ${i}\r\n') }
	x, y := pane.x + 1, pane.y + 1
	mut input := Input{}
	packet := '\x1b[<64;${x + 1};${y + 1}M'
	burst := input.feed(packet.repeat(4))
	assert burst.len == 4
	for event in burst { app.dispatch(event) }
	assert term.view_offset == 1

	report := burst[0]
	// A duplicate from the next read must not extend the burst.
	app.dispatch(Event{...report, wheel_at: report.wheel_at + wheel_burst - 1})
	assert term.view_offset == 1
	app.wheel_lines = 3
	next := Event{...report, wheel_at: report.wheel_at + wheel_burst}
	app.dispatch(next)
	assert term.view_offset == 4
	app.dispatch(Event{...next, button: .wheel_down})
	assert term.view_offset == 1
	app.scroll_ctl(mut pane, 1)
	assert term.view_offset == 0

	// Programs that enable mouse tracking still receive every report.
	term.feed('\x1b[?1000;1006h')
	for event in input.feed(packet.repeat(4)) { app.dispatch(event) }
	assert term.view_offset == 0
	assert term.pending == '\x1b[<64;2;2M'.repeat(4)
}

fn test_terminal_scrollbar_has_its_own_column_and_captures_mouse() {
	mut app := new_app()
	defer { app.fini() }
	app.desktop = false
	mut window := app.window('Terminal', 24, 8)
	mut pane := &Ctl{kind: .terminal, term: new_terminal(10, 4), focusable: true, scrollbar: true,
		padding: Insets{left: 1, right: 1}}
	window.add(mut pane)
	app.set_focus(pane)
	app.redraw()
	mut term := pane.term or { panic('expected a terminal') }
	assert term.cols == pane.w - 1
	for _ in 0 .. pane.h { term.feed('old line\r\n') }
	term.feed('live line')
	term.feed('\x1b[?1000;1006;2004h')
	x, y := pane.x + pane.w - 1, pane.y
	press := Event{kind: .mouse, x: x, y: y, button: .left, pressed: true}
	app.dispatch(press)
	assert same_ctl(app.scroll_drag, pane) && term.view_offset == 0 && term.pending == ''
	app.dispatch(Event{...press, pressed: false})
	bottom := Event{...press, y: y + pane.h - 1}
	app.dispatch(bottom)
	assert same_ctl(app.scroll_drag, pane) && term.view_offset == 0 && term.pending == ''
	history := term.history_size()
	term.feed('\r\nmore output')
	assert term.history_size() > history
	app.dispatch(Event{...bottom, x: x + 3, motion: true})
	assert term.view_offset == 0
	app.dispatch(Event{kind: .mouse, x: x + 3, y: y, button: .left, motion: true, pressed: true})
	assert term.view_offset == term.history_size()
	app.redraw()
	assert app.screen.cursor_x == -1
	assert app.screen.cells[y * app.width + pane.x].glyph == 'o'
	app.dispatch(Event{kind: .mouse, x: x + 3, y: y + pane.h - 1, button: .left, motion: true, pressed: true})
	app.dispatch(Event{kind: .mouse, x: x + 3, y: y + pane.h - 1, button: .left})
	assert app.scroll_drag == none && term.view_offset == 0 && term.pending == ''
	app.dispatch(Event{key: int(Key.page_up), shift: true})
	app.dispatch(Event{kind: .mouse, x: x - 1, y: y, button: .wheel_up, pressed: true, shift: true})
	assert term.view_offset > 0 && term.pending == ''
	app.dispatch(Event{kind: .paste, text: 'some text'})
	assert term.view_offset == 0 && term.pending == '\x1b[200~some text\x1b[201~'
}

fn test_terminal_scrollbar_can_be_hidden_and_shown_again() {
	mut app := new_app()
	defer { app.fini() }
	app.desktop = false
	mut window := app.window('Terminal', 24, 8)
	mut pane := &Ctl{kind: .terminal, term: new_terminal(10, 4), focusable: true, scrollbar: true,
		padding: Insets{left: 1, right: 1}}
	window.add(mut pane)
	app.set_focus(pane)
	app.redraw()
	mut term := pane.term or { panic('expected a terminal') }
	full_width := pane.w
	assert pane.scrollbar && term.cols == full_width - 1

	set_terminal_scrollbar(mut window, false)
	assert !pane.scrollbar && term.cols == full_width
	assert pane.terminal_rect().w == full_width

	set_terminal_scrollbar(mut window, true)
	assert pane.scrollbar && term.cols == full_width - 1
	assert pane.terminal_rect().w == full_width - 1
}

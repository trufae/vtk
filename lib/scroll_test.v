module vtk

fn wheel_reports(mut app App, mut input Input, code int, c &Ctl) {
	packet := '\x1b[<${code};${c.x + 3};${c.y + 4}M'
	// PTY reads can split a single report at any byte boundary.
	for byte in packet.bytes() {
		for event in input.feed(byte.ascii_str()) { app.dispatch(event) }
	}
	app.redraw()
}

fn test_mixed_axis_wheel_reports_only_scroll_vertical_text_in_the_vertical_direction() {
	for kind in [Kind.markdown, .multiline] {
		mut app := new_app()
		app.desktop = false
		mut window := app.window('Wrapped text', 42, 12)
		text := 'Long text with é😀 and `code` that wraps over several screen rows. '.repeat(50)
		mut c := if kind == .markdown { markdown(text) } else { multiline(text) }
		c.wrap = true
		c.readonly = true
		c.scrollbar = true
		window.add(mut c)
		app.redraw()
		assert c.editor_rows().len > 50 && c.text().split('\n').len == 1
		mut input := Input{}
		mut expected := 0
		for code in [65, 66, 65, 67, 65, 66, 65, 67] {
			if code == 65 { expected++ }
			wheel_reports(mut app, mut input, code, c)
			assert c.top == expected, '${kind}: report ${code} moved to ${c.top}, expected ${expected}'
			assert c.cursor == 0 && c.anchor == -1
			// Repainting an unchanged wrapped document must preserve the viewport.
			for _ in 0 .. 3 {
				app.redraw()
				assert c.top == expected
			}
		}
		for code in [64, 66, 64, 67] {
			if code == 64 { expected-- }
			wheel_reports(mut app, mut input, code, c)
			assert c.top == expected
		}
	}
}

fn test_wheel_during_text_drag_scrolls_without_turning_into_a_selection_click() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Selecting text', 42, 12)
	mut c := markdown('A long wrapped paragraph with Unicode é😀. '.repeat(60))
	c.scrollbar = true
	window.add(mut c)
	app.redraw()
	app.scroll_ctl(mut c, 10)
	app.redraw()
	app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, x: c.x + 2, y: c.y + 3 })
	app.redraw()
	assert same_ctl(app.drag, c)
	cursor, anchor, top := c.cursor, c.anchor, c.top
	app.wheel_lines = 3
	mut input := Input{}
	for e in input.feed('\x1b[<65;${c.x + 3};${c.y + 4}M'.repeat(4)) { app.dispatch(e) }
	app.redraw()
	assert c.top == top + 3
	assert c.cursor == cursor && c.anchor == anchor && same_ctl(app.drag, c)
	app.dispatch(Event{ kind: .mouse, button: .wheel_down, x: c.x + 2, y: c.y + 3 })
	assert same_ctl(app.drag, c) // Wheel release cannot end a left-button capture.
	app.dispatch(Event{ kind: .mouse, button: .left, x: c.x + 2, y: c.y + 3 })
	assert app.drag == none
}

fn test_table_wheel_uses_the_shared_step_for_both_axes() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Table', 28, 12)
	mut c := table(fn (_ &Ctl, _ int, _ int) string { return 'cell' }, 50)
	c.table_column('Wide column', width: 60)
	window.add(mut c)
	app.redraw()
	mut input := Input{}
	for code in [65, 67, 69] {
		for e in input.feed('\x1b[<${code};${c.x + 3};${c.y + 4}M'.repeat(4)) { app.dispatch(e) }
	}
	assert c.top == 1 && c.left == 2
	app.wheel_lines = 4
	app.dispatch(Event{kind: .mouse, button: .wheel_down, pressed: true, x: c.x + 2, y: c.y + 3})
	assert c.top == 5 && c.left == 2
	app.wheel_lines = 2147483647
	app.dispatch(Event{kind: .mouse, button: .wheel_down, pressed: true, x: c.x + 2, y: c.y + 3})
	assert c.top == c.row_count - (c.h - 1)
}

fn test_wheel_burst_stays_grouped_when_children_move_under_the_pointer() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Scroll', 24, 10)
	mut viewport := scroll()
	mut content := box(true)
	for i in 0 .. 20 {
		mut row := label('Row ${i}')
		content.add(mut row)
	}
	viewport.add(mut content)
	window.add(mut viewport)
	app.redraw()
	x, y := viewport.x + 1, viewport.y + 1
	original := window.hit(x, y) or { panic('expected a row') }
	mut input := Input{}
	for e in input.feed('\x1b[<65;${x + 1};${y + 1}M'.repeat(4)) {
		app.dispatch(e)
		app.redraw()
	}
	assert viewport.top == 1
	assert !same_ctl(window.hit(x, y), original)
}

fn test_sgr_wheel_axes_and_modifiers_remain_distinct() {
	for flags in [0, 4, 8, 16, 28] {
		for direction, button in [MouseButton.wheel_up, .wheel_down, .wheel_left, .wheel_right] {
			mut input := Input{}
			events := input.feed('\x1b[<${64 + flags + direction};12;7M')
			assert events.len == 1 && events[0].button == button && events[0].pressed
			assert events[0].shift == (flags & 4 != 0)
			assert events[0].alt == (flags & 8 != 0)
			assert events[0].ctrl == (flags & 16 != 0)
		}
	}
}

fn test_scrollbar_drag_starts_at_the_current_position() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Scrollbar', 42, 12)
	mut c := markdown('line\n'.repeat(18))
	c.scrollbar = true
	c.md.ruler_top = true
	window.add(mut c)
	app.redraw()
	app.scroll_ctl(mut c, 3)
	app.redraw()
	start := c.top
	x := c.x + c.w - 1
	view := c.editor_height()
	track := c.y + 1
	rows := c.editor_rows().len
	thumb, at := scrollbar_thumb(rows, view, start, view)
	assert thumb > 1 && at + thumb < view
	thumb_y := track + at
	for y in [track - 1, track + view] {
		app.dispatch(Event{kind: .mouse, button: .left, pressed: true, x: x, y: y})
		assert app.scroll_drag == none && c.top == start
	}
	for y in [thumb_y + thumb - 1, track + view - 1] {
		press := Event{kind: .mouse, button: .left, pressed: true, x: x, y: y}
		app.dispatch(press)
		assert c.top == start && same_ctl(app.scroll_drag, c)
		app.dispatch(Event{...press, pressed: false})
		assert c.top == start && app.scroll_drag == none

		app.dispatch(press)
		move := Event{...press, x: x + 1, motion: true}
		app.dispatch(move)
		assert c.top == start
		app.dispatch(Event{...move, y: y + 1})
		app.redraw()
		assert c.top > start
		assert app.screen.cells[thumb_y * app.width + x].glyph == '░'
		assert app.screen.cells[(thumb_y + 1) * app.width + x].glyph == '█'
		app.dispatch(move)
		assert c.top == start
		app.dispatch(Event{...move, y: y - at})
		assert c.top == 0
		app.dispatch(Event{...move, y: y + view - thumb - at})
		assert c.top == rows - view
		app.dispatch(Event{...press, pressed: false})
		assert c.top == rows - view && app.scroll_drag == none
		app.scroll_ctl(mut c, start - c.top)
	}
}

fn test_wheel_does_not_reposition_or_release_a_dragged_scrollbar() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Scrollbar', 42, 12)
	mut c := markdown('wrapped text '.repeat(400))
	c.scrollbar = true
	window.add(mut c)
	app.redraw()
	x, y := c.x + c.w - 1, c.y + c.h / 2
	app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, x: x, y: y })
	app.redraw()
	assert same_ctl(app.scroll_drag, c)
	top := c.top
	for button in [MouseButton.wheel_up, .wheel_down, .wheel_left, .wheel_right] {
		for pressed in [true, false] {
			app.dispatch(Event{ kind: .mouse, button: button, pressed: pressed, x: x, y: y + 2 })
			app.redraw()
			assert c.top == top && same_ctl(app.scroll_drag, c)
		}
	}
	app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, motion: true, x: x, y: y + 1 })
	app.redraw()
	assert c.top > top
	app.dispatch(Event{ kind: .mouse, button: .left, x: x, y: y + 1 })
	assert app.scroll_drag == none
}

fn test_canvas_scrollbar_owns_the_painted_column_when_visible() {
	mut app := new_app()
	app.desktop = false
	mut window := app.window('Scrollable canvas', 28, 12)
	mut c := canvas(1, 1, fn (mut ctl Ctl, mut s Screen) {
		s.fill(ctl.rect(), `#`, white, black)
	})
	c.expand = true
	c.scrollbar = true
	c.row_count = 30
	c.canvas_rows = fn (ctl &Ctl) (int, int) { return ctl.row_count, 3 }
	c.mouse_capture = true
	c.mousefn = fn (mut ctl Ctl, _ Event, mut _ App) bool {
		ctl.data++
		return true
	}
	window.add(mut c)
	app.redraw()
	x, y := c.x + c.w - 1, c.y
	assert app.screen.cells[y * app.width + x - 1].glyph == '#'
	assert app.screen.cells[y * app.width + x].glyph == '█'
	press := Event{kind: .mouse, button: .left, pressed: true, x: x, y: y}
	app.dispatch(Event{...press, button: .wheel_down})
	assert c.top == 1 && c.data == 0
	app.dispatch(press)
	assert same_ctl(app.scroll_drag, c) && app.drag == none && c.data == 0
	app.dispatch(Event{...press, x: x - 2, y: y + c.h, motion: true})
	assert c.top == 27 && c.data == 0
	app.dispatch(Event{...press, x: x - 2, pressed: false})
	assert app.scroll_drag == none && c.data == 0

	c.row_count = 3
	app.redraw()
	assert c.top == 0 && app.screen.cells[y * app.width + x].glyph == '#'
	app.dispatch(press)
	assert c.data == 1 && c.has_mouse_capture()
}

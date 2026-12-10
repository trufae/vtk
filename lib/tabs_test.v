module vtk

fn tabs_mouse_click(mut app App, x int, y int) {
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left })
}

fn test_tabs_join_the_selected_header_to_its_page_in_unicode_and_ascii() {
	for ascii in [false, true] {
		mut app := new_app()
		app.screen.resize(42, 6)
		app.screen.ascii = ascii
		mut pages := tabs()
		for title in ['Details', 'Conversation', 'Diff'] {
			mut content := label(title + ' page')
			pages.add_tab(title, mut content)
		}
		pages.measure()
		assert pages.pw >= 40 && pages.ph == 4
		for selected in 0 .. 3 {
			pages.value = selected
			pages.layout(Rect{0, 0, 42, 6})
			app.screen.fill(pages.rect(), ` `, app.theme.fg, app.theme.bg)
			app.draw_ctl(mut pages)
			rows := app.screen.snapshot().split('\n')
			assert rows[0].trim_right(' ') == if ascii {
				'  + Details + + Conversation + + Diff +'
			} else {
				'  ╭ Details ╮ ╭ Conversation ╮ ╭ Diff ╮'
			}
			for i, page in pages.kids {
				bottom := app.screen.cells[42 + page.tab_x..42 + page.tab_x + page.tab_w].map(it.glyph).join('')
				assert bottom == if i == selected {
					(if ascii { '+' } else { '╯' }) + ' '.repeat(page.tab_w - 2) + (if ascii { '+' } else { '╰' })
				} else {
					(if ascii { '+' } else { '┴' }) + (if ascii { '-' } else { '─' }).repeat(page.tab_w - 2) + (if ascii { '+' } else { '┴' })
				}
			}
			assert rows[2].contains(pages.kids[selected].text() + ' page')
			assert app.screen.cells[42].glyph == if ascii { '+' } else { '┌' }
			assert app.screen.cells[83].glyph == if ascii { '+' } else { '┐' }
		}
	}
}

fn test_tab_style_switch_reflows_the_page_and_preserves_selection_and_focus() {
	for ascii in [false, true] {
		mut app := new_app()
		app.desktop = false
		app.theme.ascii = ascii
		mut w := app.window('Tabs', 40, 10)
		mut pages := tabs()
		probe := &TabReorderProbe{}
		pages.set_context(probe)
		pages.changed = tabs_changed
		mut first := label('First page')
		mut second := entry('Second page', 0)
		pages.add_tab('First', mut first)
		page := pages.add_tab('Second', mut second)
		w.add(mut pages)
		pages.set_value(1, notify: false)
		app.redraw()
		app.set_focus(second)
		height := pages.ph
		assert page.rect().y == pages.content_rect().y + 2
		pages.set_tab_style(.button)
		app.step(0)
		row := app.snapshot().split('\n')[pages.y]
		assert row.contains('[ First ] [ Second ]')
		assert page.rect().y == pages.content_rect().y + 1
		assert page.rect().w == pages.content_rect().w
		assert pages.ph == height - 2
		active := app.screen.cells[pages.y * app.width + page.tab_x + 2]
		inactive := app.screen.cells[pages.y * app.width + pages.kids[0].tab_x + 2]
		assert active.bg == app.theme.focus_bg && active.attr & bold != 0
		assert inactive.bg == app.theme.btn_bg && inactive.attr & bold == 0
		assert pages.get_value() == 1 && second.has_focus() && probe.changes == 0
		pages.set_tab_style(.combo)
		app.step(0)
		combo_row := app.snapshot().split('\n')[pages.y]
		assert combo_row.contains('Second') && !combo_row.contains('First')
		arrow := app.screen.cells[pages.y * app.width + pages.x + pages.w - 1]
		assert arrow.glyph == if ascii { 'v' } else { '▼' }
		assert page.rect().y == pages.content_rect().y + 1
		assert pages.get_value() == 1 && second.has_focus() && probe.changes == 0
		pages.set_tab_style(.classic)
		app.step(0)
		assert page.rect().y == pages.content_rect().y + 2 && pages.ph == height
		assert pages.get_value() == 1 && second.has_focus() && probe.changes == 0
	}
}

fn test_button_tabs_use_only_the_button_row_for_selection_and_reordering() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 45, 10)
	mut pages := tabs()
	pages.set_tab_style(.button)
	pages.reorderable = true
	probe := &TabReorderProbe{}
	pages.set_context(probe)
	pages.changed = tabs_changed
	pages.reordered = tabs_reordered
	for title in ['First', 'Second', 'Third'] {
		mut content := label(title + ' page')
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	app.redraw()
	second := pages.kids[1]
	tabs_mouse_click(mut app, second.tab_x + 2, pages.y + 1)
	assert pages.value == 0 && probe.changes == 0
	tabs_mouse_click(mut app, second.tab_x + 2, pages.y)
	assert pages.value == 1 && second.visible() && probe.changes == 1
	app.dispatch(Event{key: int(Key.left)})
	assert pages.value == 0

	first := pages.kids[0]
	x, y := first.tab_x + 2, pages.y
	app.dispatch(Event{kind: .mouse, x: x, y: y, button: .left, pressed: true})
	target := second.tab_x + second.tab_w / 2
	app.dispatch(Event{kind: .mouse, x: target, y: y + 1, button: .left, pressed: true, motion: true})
	assert pages.value == 0 && probe.moves.len == 0
	app.dispatch(Event{kind: .mouse, x: target, y: y, button: .left, pressed: true, motion: true})
	assert pages.value == 1 && pages.kids[1] == first && probe.moves == [[0, 1]]
	app.step(0)
	assert app.screen.cells[y * app.width + target - 2].glyph == '['
	app.dispatch(Event{kind: .mouse, x: target, y: y, button: .left})
	app.step(0)
	assert app.drag == none && app.screen.cells[y * app.width + first.tab_x].glyph == '['

	app.dispatch(Event{kind: .mouse, x: first.tab_x + 2, y: y, button: .left, pressed: true})
	assert same_ctl(app.drag, first)
	pages.set_tab_style(.classic)
	assert app.drag == none && pages.kids[pages.value] == first
}

fn test_combo_tabs_select_inactive_pages_with_mouse_and_keyboard() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 16, 10)
	mut pages := tabs()
	pages.set_tab_style(.combo)
	pages.reorderable = true
	probe := &TabReorderProbe{}
	pages.set_context(probe)
	pages.changed = tabs_changed
	pages.reordered = tabs_reordered
	for title in ['First', 'Second', 'Third'] {
		mut content := label(title)
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	pages.set_value(1, notify: false)
	app.redraw()
	assert pages.pw == 10
	tabs_mouse_click(mut app, pages.x + pages.w - 1, pages.y)
	assert app.popups.len == 1 && app.drag == none
	popup := app.popups[0]
	assert popup.value == 1
	app.step(0)
	rows := app.snapshot().split('\n')
	assert rows[popup.y + 1].contains('First') && rows[popup.y + 3].contains('Third')
	tabs_mouse_click(mut app, popup.x + 2, popup.y + 1)
	assert app.popups.len == 0 && pages.value == 0 && pages.kids[0].visible()
	assert probe.changes == 1 && probe.moves.len == 0

	app.dispatch(Event{key: int(Key.enter)})
	assert app.popups.len == 1 && app.popups[0].value == 0
	app.dispatch(Event{key: int(Key.down)})
	app.dispatch(Event{key: int(Key.enter)})
	assert app.popups.len == 0 && pages.value == 1 && pages.kids[1].visible()
	assert probe.changes == 2 && same_ctl(app.focus, pages)
	app.dispatch(Event{key: int(Key.down)})
	assert app.popups.len == 1
	pages.set_tab_style(.button)
	assert app.popups.len == 0 && pages.value == 1 && probe.changes == 2
}

fn test_tabs_keep_the_page_background_when_focused_and_preserve_the_frame_when_narrow() {
	for i in 0 .. theme_names.len {
		mut app := new_app()
		app.theme = theme_preset(Preset.from(i) or { continue })
		app.screen.resize(20, 6)
		app.screen.ascii = app.theme.ascii
		mut pages := tabs()
		for title in ['Details', 'Conversation', 'Diff 界e\u0301'] {
			mut content := label('Page')
			pages.add_tab(title, mut content)
		}
		for selected in 0 .. 3 {
			pages.value = selected
			pages.layout(Rect{0, 0, 20, 6})
			page := pages.kids[selected]
			assert page.tab_x >= 1 && page.tab_x + page.tab_w <= 19
			for focused in [false, true] {
				app.focus = if focused { pages } else { none }
				app.draw_ctl(mut pages)
				cell := app.screen.cells[page.tab_x + 2]
				assert cell.fg == app.theme.accent && cell.bg == app.theme.bg
				for header_cell in app.screen.cells[page.tab_x..page.tab_x + page.tab_w] {
					assert header_cell.bg == app.theme.bg
				}
				assert cell.attr & bold != 0
				assert app.screen.cells[20].glyph == if app.theme.ascii { '+' } else { '┌' }
				assert app.screen.cells[39].glyph == if app.theme.ascii { '+' } else { '┐' }
			}
		}
	}
}

fn test_tab_mouse_targets_include_both_header_rows_and_exclude_the_page_frame() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 50, 10)
	mut pages := tabs()
	for title in ['Details', 'Conversation', 'Diff'] {
		mut content := label(title)
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	app.redraw()
	for row in 0 .. 2 {
		tabs_mouse_click(mut app, pages.kids[1].tab_x + 2, pages.y + row)
		app.redraw()
		assert pages.value == 1 && pages.kids[1].visible() && same_ctl(app.focus, pages)
		tabs_mouse_click(mut app, pages.kids[2].tab_x + 2, pages.y + row)
		app.redraw()
		assert pages.value == 2 && pages.kids[2].visible()
	}
	tabs_mouse_click(mut app, pages.kids[0].tab_x + 2, pages.y + pages.h - 1)
	app.redraw()
	assert pages.value == 2
	app.dispatch(Event{ key: int(Key.left) })
	app.redraw()
	assert pages.value == 1 && pages.kids[1].visible()
}

fn test_overflow_arrows_reveal_headers_without_changing_the_active_page() {
	for style in [TabStyle.classic, .button] {
		mut app := new_app()
		defer { app.fini() }
		app.desktop = false
		mut w := app.window('Tabs', 34, 10)
		mut pages := tabs()
		pages.set_tab_style(style)
		if style == .button { pages.set_tab_placement(.bottom) }
		pages.set_tab_add(fn (mut tabs Ctl, mut _ App) { tabs.data++ })
		probe := &TabReorderProbe{}
		pages.set_context(probe)
		pages.changed = tabs_changed
		mut input := entry('Draft', 0)
		first := pages.add_tab('First', mut input)
		for title in ['Second tab', 'Third channel', 'Fourth', 'Last'] {
			mut content := label('Page: ${title}')
			pages.add_tab(title, mut content)
		}
		w.add(mut pages)
		app.set_focus(input)
		app.redraw()
		left, right := pages.tab_scroll_arrow(-1), pages.tab_scroll_arrow(1)
		view := pages.tab_viewport()
		y := pages.tab_label_y()
		last := pages.kids.last()
		assert left.x < view.x && right.x < pages.tab_add_rect().x
		assert app.screen.cells[y * app.width + left.x].glyph == '‹'
		assert app.screen.cells[y * app.width + right.x].glyph == '›'
		assert last.tab_x >= right.x
		for _ in pages.kids {
			tabs_mouse_click(mut app, right.x, y)
			app.step(0)
			assert pages.value == 0 && first.visible() && input.has_focus()
			assert probe.changes == 0
		}
		app.redraw()
		assert last.tab_x >= view.x && last.tab_x + last.tab_w == view.x + view.w
		assert app.snapshot().split('\n')[y].contains('Last')
		tabs_mouse_click(mut app, last.tab_x + 2, y)
		assert pages.value == 4 && last.visible() && probe.changes == 1
		for _ in 0 .. pages.kids.len + 1 {
			tabs_mouse_click(mut app, left.x, y)
		}
		app.step(0)
		assert pages.value == 4 && probe.changes == 1 && first.tab_x == view.x + 1
		assert app.snapshot().split('\n')[y].contains('First')
		app.dispatch(Event{key: int(Key.end)})
		app.step(0)
		assert app.snapshot().split('\n')[y].contains('Last') && probe.changes == 1
		add := pages.tab_add_rect()
		tabs_mouse_click(mut app, add.x + 1, add.y)
		assert pages.data == 1 && pages.value == 4
		w.w = 78
		app.redraw()
		row := app.snapshot().split('\n')[pages.tab_label_y()]
		assert row.contains('First') && row.contains('Last')
		assert !row.contains('‹') && !row.contains('›')
	}
}

fn test_overflow_draws_complete_headers_and_uses_the_strip_background() {
	mut app := new_app()
	defer { app.fini() }
	app.desktop = false
	app.theme = theme_preset(.ansi)
	app.theme.ascii = true
	mut w := app.window('Settings', 50, 10)
	mut pages := tabs()
	for title in ['Appearance', 'Desktop', 'Input', 'Bar widgets'] {
		mut content := label('Page: ${title}')
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	pages.set_value(1, notify: false)
	app.redraw()
	left, right := pages.tab_scroll_arrow(-1), pages.tab_scroll_arrow(1)
	tabs_mouse_click(mut app, right.x, right.y)
	app.redraw()
	view := pages.tab_viewport()
	first := pages.kids[0]
	assert first.tab_x < view.x && first.tab_x + first.tab_w > view.x
	row := app.snapshot().split('\n')[left.y]
	assert row.contains('Desktop') && row.contains('Input') && row.contains('Bar widgets')
	assert !row.contains('ance')
	start := left.y * app.width
	assert app.screen.cells[start + left.x].glyph == '<'
	assert app.screen.cells[start + left.x].fg == app.theme.accent
	assert app.screen.cells[start + left.x].bg == app.theme.bg
	assert app.screen.cells[start + right.x].glyph == '>'
	assert app.screen.cells[start + right.x].fg == app.theme.dim
	assert app.screen.cells[start + right.x].bg == app.theme.bg
	assert app.screen.cells[start + left.x + 1].glyph == ' '
	assert app.screen.cells[start + right.x - 1].glyph == ' '
	tabs_mouse_click(mut app, view.x, view.y)
	assert pages.value == 1
}

fn test_programmatic_tab_selection_repairs_focus_before_notification() {
	for focusable in [false, true] {
		mut app := new_app()
		defer { app.fini() }
		mut window := app.window('Tabs', 40, 10)
		mut pages := tabs()
		pages.focusable = focusable
		mut first := entry('first', 0)
		mut second := entry('second', 0)
		pages.add_tab('First', mut first)
		pages.add_tab('Second', mut second)
		window.add(mut pages)
		app.redraw()
		app.set_focus(first)
		pages.changed = fn (mut c Ctl, mut app App) {
			assert c.kids[c.value].visible()
			focus := app.focused_ctl() or { panic('expected eligible focus') }
			assert focus.visible()
			c.data++
		}
		pages.set_value(1)
		assert pages.data == 1 && !first.visible() && second.visible()
		assert app.focused_ctl() == if focusable { ?&Ctl(pages) } else { ?&Ctl(second) }
		app.redraw()
		assert !first.has_focus()
		pages.set_value(1)
		assert pages.data == 1
		app.set_focus(second)
		pages.set_value(0, notify: false)
		assert pages.data == 1 && first.visible() && !second.visible()
		assert app.focused_ctl() == if focusable { ?&Ctl(pages) } else { ?&Ctl(first) }
	}
}

fn test_control_number_selects_tabs_from_page_content_or_elsewhere_in_the_window() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 24, 10)
	mut body := box(true)
	mut outside := entry('', 0)
	body.add(mut outside)
	mut pages := tabs()
	mut inside := entry('', 0)
	pages.add_tab('First tab', mut inside)
	for i in 2 .. 10 {
		mut content := label('Page ${i}')
		pages.add_tab('Tab ${i}', mut content)
	}
	body.add(mut pages)
	w.add(mut body)
	mut probe := &TabReorderProbe{}
	pages.set_context(probe)
	pages.changed = tabs_changed
	app.redraw()
	app.set_focus(inside)
	mut input := Input{}
	for e in input.feed('9\x1b[57;6u\x1b[57;7u') { app.dispatch(e) }
	assert inside.text() == '9' && pages.value == 0 && probe.changes == 0
	app.dispatch(input.feed('\x1b[57;5u')[0])
	assert pages.value == 8 && probe.changes == 1 && pages.kids[8].visible()
	view := pages.tab_viewport()
	assert pages.kids[8].tab_x + pages.kids[8].tab_w == view.x + view.w
	assert same_ctl(app.focus, pages)
	app.set_focus(outside)
	app.dispatch(input.feed('\x1b[27;5;49~')[0])
	assert pages.value == 0 && probe.changes == 2 && inside.visible()
	assert same_ctl(app.focus, outside)
	mut dialog := app.window('Modal', 20, 6)
	assert app.begin_modal(mut dialog, none, .desktop)
	app.dispatch(input.feed('\x1b[57;5u')[0])
	assert pages.value == 0 && probe.changes == 2
}

fn test_control_number_uses_the_focused_tab_strip_and_its_current_order() {
	mut app := new_app()
	mut w := app.window('Tabs', 60, 12)
	mut body := box(false)
	mut left := tabs()
	left.reorderable = true
	right := tabs()
	mut strips := [left, right]
	for mut strip in strips {
		for title in ['First', 'Second'] {
			mut field := entry('', 0)
			strip.add_tab(title, mut field)
		}
		body.add(mut strip)
	}
	w.add(mut body)
	w.keyfn = fn (mut _ Ctl, e Event, mut app App) bool {
		if !e.ctrl || e.key != `9` { return false }
		app.clipboard = 'Ctrl+9 reached the window'
		return true
	}
	app.redraw()
	app.set_focus(right.kids[0].kids[0])
	app.dispatch(Event{key: `2`, ctrl: true})
	assert left.value == 0 && right.value == 1
	app.dispatch(Event{key: `9`, ctrl: true})
	assert right.value == 1 && app.clipboard == ''
	tabs_drag(mut app, left, 0, 1, 0)
	app.dispatch(Event{key: `1`, ctrl: true})
	assert left.kids[left.value].text() == 'Second' && right.value == 1
}

@[heap]
struct TabReorderProbe {
mut:
	changes int
	moves   [][]int
}

fn tabs_changed(mut c Ctl, mut _ App) {
	mut probe := c.context[TabReorderProbe]() or { panic('missing callback context') }
	probe.changes++
}

fn tabs_reordered(mut c Ctl, from int, to int, mut _ App) {
	mut probe := c.context[TabReorderProbe]() or { panic('missing callback context') }
	probe.moves << [from, to]
	assert c.value == to
	assert c.kids[to].visible()
}

fn tabs_drag(mut app App, pages &Ctl, from int, to int, row int) {
	x := pages.kids[from].tab_x + 2
	y := pages.y + row
	target := pages.kids[to].tab_x + pages.kids[to].tab_w / 2 + if to < from { -1 } else { 0 }
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	app.dispatch(Event{ kind: .mouse, x: target, y: y, button: .left, pressed: true, motion: true })
	app.dispatch(Event{ kind: .mouse, x: target, y: y, button: .left })
	app.redraw()
}

fn test_tabs_only_reorder_when_enabled_and_preserve_the_page_and_callback_contract() {
	for enabled in [false, true] {
		for row in 0 .. 2 {
			mut app := new_app()
			app.desktop = false
			mut w := app.window('Tabs', 70, 12)
			mut pages := tabs()
			assert !pages.reorderable
			pages.reorderable = enabled
			probe := &TabReorderProbe{}
			pages.set_context(probe)
			pages.changed = tabs_changed
			pages.reordered = tabs_reordered
			mut draft := entry('unsaved draft', 0)
			draft.cursor = 4
			first := pages.add_tab('First', mut draft)
			for title in ['A much longer second tab', 'Last'] {
				mut content := label(title)
				pages.add_tab(title, mut content)
			}
			w.add(mut pages)
			app.redraw()
			tabs_drag(mut app, pages, 0, 2, row)
			assert pages.kids.map(it.text()) == if enabled { ['A much longer second tab', 'Last', 'First'] } else { ['First', 'A much longer second tab', 'Last'] }
			assert pages.kids[pages.value] == first && first.visible()
			assert first.kids[0] == draft && draft.text() == 'unsaved draft' && draft.cursor == 4
			assert same_ctl(app.focus, pages) && app.drag == none
			assert probe.changes == 1
			assert probe.moves == if enabled { [[0, 2]] } else { [][]int{} }
			if enabled {
				tabs_drag(mut app, pages, 2, 0, row)
				assert pages.kids.map(it.text()) == ['First', 'A much longer second tab', 'Last']
				assert probe.moves == [[0, 2], [2, 0]]
				app.dispatch(Event{ key: int(Key.right) })
				app.redraw()
				assert pages.value == 1 && pages.kids[1].visible()
			}
		}
	}
}

fn test_tab_drag_captures_the_mouse_and_ignores_wheels_other_buttons_and_outside_targets() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 70, 12)
	mut pages := tabs()
	pages.reorderable = true
	for title in ['One', 'A much longer second tab', 'Three'] {
		mut content := label(title)
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	app.redraw()
	x, y := pages.kids[0].tab_x + 2, pages.y
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	assert same_ctl(app.drag, pages.kids[0])
	for event in [
		Event{ kind: .mouse, x: pages.kids[2].tab_x + 3, y: y, button: .right, pressed: true },
		Event{ kind: .mouse, x: pages.kids[2].tab_x + 3, y: y, button: .wheel_down, pressed: true },
		Event{ kind: .mouse, x: pages.kids[2].tab_x + 3, y: y, button: .wheel_down },
		Event{ kind: .mouse, x: pages.kids[2].tab_x + 3, y: y + 3, button: .left, pressed: true, motion: true },
		Event{ kind: .mouse, x: w.x + w.w + 1, y: y, button: .left, pressed: true, motion: true },
	] {
		app.dispatch(event)
		assert pages.kids.map(it.text()) == ['One', 'A much longer second tab', 'Three']
		assert same_ctl(app.drag, pages.kids[0])
	}
	// Releasing over a target works even if the terminal omitted its last motion.
	target := pages.kids[1].tab_x + pages.kids[1].tab_w - 2
	app.dispatch(Event{ kind: .mouse, x: target, y: y, button: .left })
	assert app.drag == none
	assert pages.kids.map(it.text()) == ['A much longer second tab', 'One', 'Three']
	app.redraw()
	// A stationary pointer must not move the tab back after the headers reflow.
	app.dispatch(Event{ kind: .mouse, x: pages.kids[1].tab_x + 2, y: y, button: .left, pressed: true })
	target_left := pages.kids[0].tab_x + pages.kids[0].tab_w / 2 - 1
	for _ in 0 .. 3 {
		app.dispatch(Event{ kind: .mouse, x: target_left, y: y, button: .left, pressed: true, motion: true })
		assert pages.kids[0].text() == 'One'
	}
	app.dispatch(Event{ kind: .mouse, x: target_left, y: y + 3, button: .left })
	assert app.drag == none
}

fn test_tab_drag_is_cancelled_when_disabled_or_its_page_is_no_longer_available() {
	for action in ['disable', 'close', 'detach', 'focus_out', 'resize', 'select_other', 'modal'] {
		mut app := new_app()
		app.desktop = false
		mut w := app.window('Tabs', 60, 12)
		mut pages := tabs()
		pages.reorderable = true
		for title in ['One', 'Two', 'Three'] {
			mut content := label(title)
			pages.add_tab(title, mut content)
		}
		w.add(mut pages)
		app.redraw()
		mut page := pages.kids[0]
		x, y := pages.kids[2].tab_x + 4, pages.y
		app.dispatch(Event{ kind: .mouse, x: page.tab_x + 2, y: y, button: .left, pressed: true })
		assert same_ctl(app.drag, page)
		match action {
			'disable' { pages.reorderable = false }
			'close' { app.close(mut w) }
			'detach' { page.detach() }
			'focus_out' { app.dispatch(Event{ kind: .focus_out }) }
			'resize' { app.dispatch(Event{ kind: .resize, width: 90, height: 30 }) }
			'select_other' { pages.set_value(1) }
			'modal' { mut dialog := app.window('Modal', 24, 6); assert app.begin_modal(mut dialog, w, .window) }
			else {}
		}
		before := pages.kids.clone()
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true, motion: true })
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left })
		assert app.drag == none, action
		assert pages.kids == before, action
	}
}

fn test_dragged_header_follows_each_mouse_move_and_tabs_reflow_before_release() {
	for ascii in [false, true] {
		mut app := new_app()
		app.desktop = false
		app.theme.ascii = ascii
		app.screen.ascii = ascii
		mut w := app.window('Tabs', 70, 12)
		mut pages := tabs()
		pages.reorderable = true
		for title in ['First 界e\u0301', 'A much longer second tab', 'Last'] {
			mut content := label(title + ' page')
			pages.add_tab(title, mut content)
		}
		w.add(mut pages)
		app.redraw()
		page := pages.kids[0]
		x, y := page.tab_x + 3, pages.y
		original_x := page.tab_x
		app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
		for dx in [1, 2, 4, 7] {
			app.dispatch(Event{ kind: .mouse, x: x + dx, y: y, button: .left, pressed: true, motion: true })
			app.redraw()
			assert pages.value == 0 && page.tab_x == original_x
			assert app.screen.cells[y * app.width + original_x + dx].glyph == if ascii { '+' } else { '╭' }, 'ascii=${ascii}, dx=${dx}\n${app.screen.snapshot()}'
			assert app.screen.cells[(y + 1) * app.width + original_x + dx].glyph == if ascii { '+' } else { '╯' }
		}
		target := pages.kids[1].tab_x + pages.kids[1].tab_w / 2
		app.dispatch(Event{ kind: .mouse, x: target, y: y, button: .left, pressed: true, motion: true })
		app.redraw()
		assert pages.value == 1 && pages.kids[1] == page
		assert same_ctl(app.drag, page) && page.visible()
		assert app.screen.cells[y * app.width + target - 3].glyph == if ascii { '+' } else { '╭' }
		app.dispatch(Event{ kind: .mouse, x: target, y: y, button: .left })
		app.redraw()
		assert app.drag == none
		assert app.screen.cells[y * app.width + page.tab_x].glyph == if ascii { '+' } else { '╭' }
		// A release without a button identity also ends the capture.
		app.dispatch(Event{ kind: .mouse, x: page.tab_x + 2, y: y, button: .left, pressed: true })
		assert same_ctl(app.drag, page)
		app.dispatch(Event{ kind: .mouse, x: page.tab_x + 2, y: y })
		assert app.drag == none
	}
}

fn tabs_destroy_on_reorder(mut c Ctl, _ int, _ int, mut app App) {
	app.destroy_ctl(mut c)
}

fn test_tab_drag_at_clipped_edges_reaches_tabs_beyond_a_narrow_strip() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 24, 9)
	mut pages := tabs()
	pages.reorderable = true
	for title in ['First long tab 界', 'Second long tab 界', 'Third long tab 界'] {
		mut content := label(title)
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	app.redraw()
	first := pages.kids[0]
	view := pages.tab_viewport()
	x, y := first.tab_x + 2, pages.y
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left, pressed: true })
	for expected in [1, 2] {
		app.dispatch(Event{ kind: .mouse, x: view.x + view.w - 2, y: y, button: .left, pressed: true, motion: true })
		app.dispatch(Event{ kind: .mouse, x: view.x + view.w - 1, y: y, button: .left, pressed: true, motion: true })
		app.redraw()
		assert pages.value == expected && pages.kids[expected] == first
	}
	for expected in [1, 0] {
		app.dispatch(Event{ kind: .mouse, x: view.x + 1, y: y, button: .left, pressed: true, motion: true })
		app.dispatch(Event{ kind: .mouse, x: view.x, y: y, button: .left, pressed: true, motion: true })
		app.redraw()
		assert pages.value == expected && pages.kids[expected] == first
	}
	app.dispatch(Event{ kind: .mouse, x: x, y: y, button: .left })
	assert pages.value == 0 && app.drag == none
}

fn test_reorder_callback_can_destroy_the_tab_control_during_a_drag() {
	mut app := new_app()
	app.desktop = false
	mut w := app.window('Tabs', 60, 12)
	mut pages := tabs()
	pages.reorderable = true
	pages.reordered = tabs_destroy_on_reorder
	for title in ['One', 'Two'] {
		mut content := label(title)
		pages.add_tab(title, mut content)
	}
	w.add(mut pages)
	app.redraw()
	tabs_drag(mut app, pages, 0, 1, 0)
	assert pages.destroyed && app.drag == none
}

fn test_bottom_tab_strip_with_add_action_preserves_page_selection() {
	mut app := new_app()
	app.desktop = false
	defer { app.fini() }
	mut window := app.window('Workspace', 40, 10)
	mut pages := tabs()
	pages.set_tab_style(.button)
	pages.set_tab_placement(.bottom)
	pages.set_tab_add(fn (mut tabs Ctl, mut _ App) {
		mut content := label('Added page')
		tabs.add_tab('Added', mut content)
		tabs.set_value(tabs.children().len - 1)
	})
	mut content := label('Initial page')
	pages.add_tab('Initial', mut content)
	window.add(mut pages)
	app.redraw()
	strip := pages.tab_strip_rect()
	assert strip.y == pages.rect().y + pages.rect().h - 1
	assert pages.children()[0].rect().y < strip.y
	add := pages.tab_add_rect()
	assert app.snapshot().contains('[+]')
	app.dispatch(Event{kind: .mouse, button: .left, pressed: true, x: add.x + 1, y: add.y})
	assert pages.children().len == 2 && pages.get_value() == 1
	app.set_focus(pages)
	app.dispatch(Event{key: `+`})
	assert pages.children().len == 3 && pages.get_value() == 2
}

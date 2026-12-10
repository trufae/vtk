module vtk

fn test_tiles_keep_slots_through_minimize_fullscreen_and_terminal_resize() {
	mut app := new_app()
	mut first := app.window('First', 28, 8)
	mut second := app.window('Second', 30, 8)
	first_floating := first.rect()
	second_floating := second.rect()
	app.set_tiling(true)
	assert first.rect() == Rect{0, 0, 40, 23}
	assert second.rect() == Rect{40, 0, 40, 23}
	app.minimize(mut second)
	assert first.rect() == app.work_area()
	app.restore(mut second)
	assert second.rect() == Rect{40, 0, 40, 23}
	assert app.set_fullscreen(mut second, true)
	app.dispatch(Event{kind: .resize, width: 100, height: 25})
	assert second.rect() == Rect{0, 0, 100, 25}
	assert app.set_fullscreen(mut second, false)
	assert second.rect() == Rect{50, 0, 50, 24}
	app.dispatch(Event{kind: .resize, width: 24, height: 12})
	assert !app.paints_window(first) && app.paints_window(second)
	assert second.rect() == app.work_area()
	app.dispatch(Event{key: int(Key.f7)})
	assert app.paints_window(first) && !app.paints_window(second)
	app.dispatch(Event{kind: .resize, width: 80, height: 24})
	assert first.rect() == Rect{0, 0, 40, 23}
	assert second.rect() == Rect{40, 0, 40, 23}
	app.set_tiling(false)
	assert first.rect() == first_floating && second.rect() == second_floating
}

fn test_tiling_keyboard_split_swap_and_divider_rollback() {
	mut app := new_app()
	mut first := app.window('First', 28, 8)
	mut input := Input{}
	for e in input.feed('\x07tt') { app.dispatch(e) }
	second := app.window('Second', 30, 8, floating: true)
	app.raise(mut first)
	for e in input.feed('sl\r') { app.dispatch(e) }
	assert first.x == 0 && second.x == 40
	for e in input.feed('xh') { app.dispatch(e) }
	assert second.x == 0 && first.x == 40
	for e in input.feed('rlll') { app.dispatch(e) }
	assert second.w == 42 && first.x == 42
	app.dispatch(Event{key: int(Key.escape)})
	assert second.w == 40 && first.x == 40
	for e in input.feed('rlll\r') { app.dispatch(e) }
	assert second.w == 42 && first.x == 42
	for e in input.feed('u') { app.dispatch(e) }
	assert second.tile_restore == none && first.rect() == app.work_area()
}

fn test_tiling_divider_mouse_drag_and_desktop_isolation() {
	mut app := new_app()
	app.set_desktop_count(2)
	app.set_tiling(true)
	mut first := app.window('First', 28, 8)
	mut second := app.window('Second', 30, 8)
	app.redraw()
	app.dispatch(Event{kind: .mouse, button: .left, pressed: true, x: 39, y: 7})
	app.dispatch(Event{kind: .mouse, button: .left, pressed: true, motion: true, x: 43, y: 7})
	app.dispatch(Event{kind: .mouse, button: .left, x: 43, y: 7})
	assert first.w == 44 && second.x == 44
	assert app.switch_desktop(2)
	assert !app.tiling_enabled()
	third := app.window('Third', 28, 8)
	assert third.tile_restore == none
	assert app.switch_desktop(1)
	assert app.close(mut first)
	assert second.rect() == app.work_area()
	assert third.tile_restore == none
}

fn test_borderless_tile_corner_drags_the_available_divider() {
	for side in [TileSide.right, .bottom] {
		mut app := new_app()
		app.window_border = .none
		app.set_tiling(true)
		first := app.window('First', 28, 8)
		mut second := app.window('Second', 30, 8, floating: true)
		assert app.split_tile(mut second, first, side)
		app.redraw()
		before := first.rect()
		x, y := before.x + before.w - 1, before.y + before.h - 1
		app.dispatch(Event{kind: .mouse, button: .left, pressed: true, x: x, y: y})
		app.dispatch(Event{kind: .mouse, button: .left, pressed: true, motion: true, x: x + 4, y: y + 2})
		app.dispatch(Event{kind: .mouse, button: .left, x: x + 4, y: y + 2})
		if side == .right {
			assert first.w == before.w + 4 && second.x == first.x + first.w
		} else {
			assert first.h == before.h + 2 && second.y == first.y + first.h
		}
		assert app.drag == none
	}
}

fn test_tiling_rejects_an_infeasible_split_and_leaves_dialogs_floating() {
	mut app := new_app()
	app.set_tiling(true)
	mut first := app.window('First', 28, 8)
	assert app.set_size_limits(mut first, 76, 21, 0, 0)
	mut second := app.window('Second', 30, 8, floating: true)
	assert !app.split_tile(mut second, first, .right)
	assert !app.split_tile(mut second, first, .bottom)
	assert first.rect() == app.work_area() && second.tile_restore == none
	mut body := label('Hello')
	mut dialog := app.dialog('Dialog', mut body)
	assert dialog.tile_restore == none
	assert app.begin_modal(mut dialog, first, .window)
	app.dispatch(Event{key: int(Key.f7)})
	assert !same_ctl(app.input_window(), first)
}

fn test_tiling_can_reorient_a_split_using_an_existing_tile() {
	mut app := new_app()
	app.set_tiling(true)
	first := app.window('First', 28, 8)
	mut second := app.window('Second', 30, 8)
	assert app.split_tile(mut second, first, .top)
	assert second.rect() == Rect{0, 0, 80, 12}
	assert first.rect() == Rect{0, 12, 80, 11}
}

fn test_new_windows_join_a_layout_with_only_minimized_tiles() {
	mut app := new_app()
	app.set_tiling(true)
	mut first := app.window('First', 28, 8)
	app.minimize(mut first)
	second := app.window('Second', 30, 8)
	assert second.tile_restore != none
	assert second.rect() == app.work_area()
	app.restore(mut first)
	assert first.rect().intersection(second.rect()).w == 0
	assert first.w + second.w == app.work_area().w
}

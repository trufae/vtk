module minesweeper

import vtk

fn test_first_reveal_places_mines_outside_the_opening() {
	// Cover corners, edges, and the middle of the board.
	for first in [0, 4, 8, 36, 40, 44, 72, 76, 80] {
		mut board := Board{}
		board.toggle_flag(first)
		board.reveal(first)
		assert board.phase == .ready
		board.toggle_flag(first)
		board.reveal(first)
		assert board.tiles[first].state == .open
		assert board.tiles[first].adjacent == 0
		mut mines := 0
		for i, tile in board.tiles {
			if !tile.mine { continue }
			mines++
			assert i != first && i !in neighbors(first)
		}
		assert mines == mine_count
	}
}

fn board_with_mines_along_top() Board {
	mut board := Board{ phase: .playing }
	for i in 0 .. mine_count {
		board.add_mine(i)
	}
	return board
}

fn test_empty_area_respects_flags_and_revealing_last_safe_tile_wins() {
	mut board := board_with_mines_along_top()
	board.toggle_flag(cell_count - 1)
	board.reveal(cell_count - 2)
	assert board.tiles[10].state == .open
	assert board.tiles[10].adjacent == 4
	assert board.tiles[17].adjacent == 2
	assert board.tiles[cell_count - 1].state == .flagged
	assert board.safe_left == 1 && board.phase == .playing
	board.toggle_flag(cell_count - 1)
	board.reveal(cell_count - 1)
	assert board.safe_left == 0 && board.phase == .won
	board.reveal(0)
	assert board.tiles[0].state == .covered
}

fn test_revealing_a_mine_ends_play() {
	mut board := board_with_mines_along_top()
	board.reveal(0)
	assert board.tiles[0].state == .open && board.phase == .lost
	board.toggle_flag(40)
	board.reveal(40)
	assert board.tiles[40].state == .covered
}

fn test_mouse_keyboard_and_restart_use_the_same_board() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{ kind: .resize, width: 80, height: 24 })
	launch(mut app)
	app.redraw()
	assert app.snapshot().contains('Mines left 10')
	field := app.focused_ctl() or { panic('missing minefield') }
	area := board_rect(field.rect())
	app.dispatch(vtk.Event{ kind: .mouse, button: .right, pressed: true, x: area.x + tile_stride, y: area.y })
	app.redraw()
	assert app.snapshot().contains('Mines left 9')
	assert app.snapshot().contains('[F]')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	app.redraw()
	assert app.snapshot().contains('Pick a tile')
	app.dispatch(vtk.Event{ key: `f` })
	app.dispatch(vtk.Event{ key: int(vtk.Key.down) })
	game := field.context[Game]() or { panic('missing game state') }
	assert game.selected == board_side + 1
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	app.redraw()
	assert app.snapshot().contains('[ ]')
	assert !app.snapshot().contains('Pick a tile')
	app.dispatch(vtk.Event{ key: `n`, ctrl: true })
	app.redraw()
	assert app.snapshot().contains('Mines left 10')
	assert app.snapshot().contains('Pick a tile')
}

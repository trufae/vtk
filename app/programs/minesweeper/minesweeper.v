module minesweeper

import math { max }
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Minesweeper'
	icon:        '*'
	icon_art:    '  ___   \n |___>  \n |      \n_|______'
	description: 'Clear a minefield using the numbers on revealed tiles'
	category:    'games'
}

const tile_width = 3
const tile_stride = tile_width + 1
const board_width = tile_stride * board_side - 1
const canvas_width = 41
const canvas_height = board_side + 5
const window_width = canvas_width + 2
const window_height = canvas_height + 3

@[heap]
struct Game {
	theme vtk.Theme
mut:
	board    Board
	selected int
}

fn board_rect(bounds vtk.Rect) vtk.Rect {
	return vtk.Rect{bounds.x + max(0, (bounds.w - board_width) / 2), bounds.y + max(0,
		(bounds.h - canvas_height) / 2) + 2, board_width, board_side}
}

fn draw_tile(mut screen vtk.Screen, game &Game, x int, y int, index int, focused bool) {
	tile := game.board.tiles[index]
	theme := game.theme
	mut fg, mut bg := theme.menu_fg, theme.menu_bg
	mut glyph := if screen.ascii { `#` } else { `▪` }
	if game.board.phase == .lost && tile.mine {
		glyph = match tile.state {
			.open { `!` }
			.flagged { `F` }
			.covered { `*` }
		}
		fg, bg = vtk.bright_white, vtk.red
	} else if tile.state == .flagged || (game.board.phase == .won && tile.mine) {
		glyph = if game.board.phase == .lost { `x` } else { `F` }
		fg, bg = theme.sel_fg, theme.sel_bg
	} else if tile.state == .open {
		glyph = if tile.adjacent == 0 { ` ` } else { rune(`0` + tile.adjacent) }
		fg, bg = theme.field_fg, theme.field_bg
	}
	selected := focused && index == game.selected
	if selected && game.board.phase in [.ready, .playing] {
		fg, bg = theme.focus_fg, theme.focus_bg
	}
	screen.put(x, y, if selected { `[` } else { ` ` }, fg, bg, 0)
	screen.put(x + 1, y, glyph, fg, bg, vtk.bold)
	screen.put(x + 2, y, if selected { `]` } else { ` ` }, fg, bg, 0)
}

fn paint(mut c vtk.Ctl, mut screen vtk.Screen) {
	game := c.context[Game]() or { return }
	area := board_rect(c.rect())
	theme := game.theme
	screen.fill(c.rect(), ` `, theme.fg, theme.bg)
	screen.fill(vtk.Rect{area.x, area.y - 2, area.w, 1}, ` `, theme.tool_fg, theme.tool_bg)
	mines_left := if game.board.phase == .won { 0 } else { mine_count - game.board.flags }
	status := match game.board.phase {
		.ready { 'Pick a tile' }
		.playing { 'Clear the field' }
		.won { 'Board cleared!' }
		.lost { 'Mine hit!' }
	}
	screen.text(area.x + 1, area.y - 2, 'Mines left ${mines_left}', theme.tool_fg, theme.tool_bg, vtk.bold)
	screen.text(area.x + area.w - status.len - 1, area.y - 2, status, theme.tool_fg, theme.tool_bg, 0)
	focused := c.has_focus()
	for index in 0 .. cell_count {
		draw_tile(mut screen, game, area.x + index % board_side * tile_stride,
			area.y + index / board_side, index, focused)
	}
	screen.text(area.x - 2, area.y + area.h + 1, 'Click/Enter Reveal   Right-click/F Flag', theme.fg, theme.bg, 0)
	screen.text(area.x - 2, area.y + area.h + 2, 'Arrows Move          Ctrl-N New game', theme.fg, theme.bg, 0)
}

fn mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	if !e.pressed || e.motion || e.button !in [.left, .right] { return false }
	tile := tile_at(c, e) or { return false }
	mut game := c.context[Game]() or { return false }
	game.selected = tile
	if e.button == .right {
		game.board.toggle_flag(game.selected)
	} else {
		game.board.reveal(game.selected)
	}
	app.set_focus(c)
	return true
}

fn tile_at(c &vtk.Ctl, e vtk.Event) ?int {
	area := board_rect(c.rect())
	if !area.contains(e.x, e.y) || (e.x - area.x) % tile_stride >= tile_width { return none }
	return (e.y - area.y) * board_side + (e.x - area.x) / tile_stride
}

fn board_context_menu(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut game := c.context[Game]() or { return false }
	tile := tile_at(c, e) or { -1 }
	// Right-click flags a tile immediately. Ctrl+click offers both actions.
	if tile >= 0 && e.button == .right { return false }
	mut menu := vtk.context_menu()
	if tile >= 0 {
		game.selected = tile
		menu.menu_item('Reveal', fn [mut game, tile] (mut _ vtk.Ctl, mut app vtk.App) {
			game.board.reveal(tile)
			app.invalidate()
		}, shortcut: 'Enter')
		menu.menu_item('Toggle flag', fn [mut game, tile] (mut _ vtk.Ctl, mut app vtk.App) {
			game.board.toggle_flag(tile)
			app.invalidate()
		}, shortcut: 'F')
		menu.menu_separator()
	}
	mut restart := menu.menu_item('New game', new_game, shortcut: 'Ctrl-N')
	restart.set_context(game)
	c.set_menu(mut menu)
	return true
}

fn new_game(mut c vtk.Ctl, mut app vtk.App) {
	mut game := c.context[Game]() or { return }
	game.board = Board{}
	game.selected = 0
	app.invalidate()
}

fn close_game(mut c vtk.Ctl, mut app vtk.App) {
	if mut window := c.owner_window() { app.close(mut window) }
}

fn key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	if e.alt { return false }
	if e.ctrl {
		match e.key_id() {
			`n` {
				if e.key_action == .press { new_game(mut c, mut app) }
			}
			`q` {
				if e.key_action == .press { close_game(mut c, mut app) }
			}
			else { return false }
		}
		return true
	}
	mut game := c.context[Game]() or { return false }
	mut col, mut row := game.selected % board_side, game.selected / board_side
	match e.key {
		int(vtk.Key.left) { col-- }
		int(vtk.Key.right) { col++ }
		int(vtk.Key.up) { row-- }
		int(vtk.Key.down) { row++ }
		int(vtk.Key.enter), int(vtk.Key.space) { game.board.reveal(game.selected) }
		`f`, `F` {
			if e.key_action == .press { game.board.toggle_flag(game.selected) }
		}
		else { return false }
	}
	game.selected = vtk.clamp(row, 0, board_side - 1) * board_side + vtk.clamp(col, 0, board_side - 1)
	app.invalidate()
	return true
}

pub fn launch(mut app vtk.App) {
	game := &Game{ theme: app.theme }
	mut window := app.window(app_info.name, window_width, window_height,
		application_id: 'vtk.minesweeper'
	)
	app.set_size_limits(mut window, window_width, window_height, 0, 0)
	window.set_context(game)
	window.keyfn = key
	mut menu := window.add_menu('Game')
	mut restart := menu.menu_item('New game', new_game, shortcut: 'Ctrl-N')
	restart.set_context(game)
	menu.menu_separator()
	menu.menu_item('Quit', close_game, shortcut: 'Ctrl-Q')
	mut help := window.add_menu('Help')
	help.menu_item('About', fn (mut c vtk.Ctl, mut app vtk.App) {
		app.about_app_for(c.owner_window(), app_info)
	})
	mut field := vtk.canvas(canvas_width, canvas_height, paint)
	field.focusable = true
	field.mousefn = mouse
	field.prepare_context_menu = board_context_menu
	field.set_context(game)
	window.add(mut field)
	app.set_focus(field)
}

pub fn run_args(_ []string) {
	if common.forward_launch('minesweeper', []) { return }
	mut app := vtk.new_app()
	common.run(mut app, launch)
}

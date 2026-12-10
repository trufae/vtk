module vtk

import math { max }

enum TileCommand {
	none
	split
	swap
	divider
}

fn tile_direction(key int) ?TileSide {
	return match direction_key(key) {
		int(Key.left) { TileSide.left }
		int(Key.right) { TileSide.right }
		int(Key.up) { TileSide.top }
		int(Key.down) { TileSide.bottom }
		else { none }
	}
}

struct TileNeighbor {
mut:
	window ?&Ctl
	score  i64 = max_i64
}

fn (app &App) find_tile_neighbor(tile &Tile, area Rect, side TileSide, mut best TileNeighbor) {
	if tile.min_w == 0 { return }
	if w := tile.window {
		if !app.accepts_window_input(w) { return }
		r := tile.area
		distance := match side {
			.left { area.x - r.x - r.w }
			.right { r.x - area.x - area.w }
			.top { area.y - r.y - r.h }
			.bottom { r.y - area.y - area.h }
		}
		if distance < 0 { return }
		cross := if side in [.left, .right] {
			max(r.y - area.y - area.h + 1, area.y - r.y - r.h + 1)
		} else {
			max(r.x - area.x - area.w + 1, area.x - r.x - r.w + 1)
		}
		score := i64(distance) + max(0, cross)
		if score < best.score {
			best.window, best.score = w, score
		}
		return
	}
	if a := tile.first { app.find_tile_neighbor(a, area, side, mut best) }
	if b := tile.second { app.find_tile_neighbor(b, area, side, mut best) }
}

fn (tile &Tile) divider_at(x int, y int, side TileSide) ?&Tile {
	a := tile.first or { return none }
	b := tile.second or { return none }
	in_first := a.min_w > 0 && a.area.contains(x, y)
	child := if in_first { a } else { b }
	if divider := child.divider_at(x, y, side) { return divider }
	if a.min_w > 0 && b.min_w > 0 && tile.vertical == (side in [.top, .bottom])
		&& in_first == (side in [.right, .bottom]) { return tile }
	return none
}

fn (app &App) tile_divider(w &Ctl, side TileSide) ?&Tile {
	tiles := &app.tiles[w.desktop_id - 1]
	if tiles.fallback { return none }
	root := tiles.root or { return none }
	leaf := root.find(w) or { return none }
	return root.divider_at(leaf.area.x, leaf.area.y, side)
}

fn (mut app App) begin_tile_edit(divider &Tile) {
	app.tile_edit = divider
	app.tile_start_share = divider.share
	app.dirty = true
}

fn (mut app App) end_tile_edit(commit bool) {
	mut divider := app.tile_edit or { return }
	app.tile_edit = none
	if !commit {
		if app.drag != none && app.drag.tile_restore != none { app.drag = none }
		divider.share = app.tile_start_share
		app.reflow_tiles(app.active_desktop)
	}
	app.dirty = true
}

fn (mut app App) adjust_tile_divider(dx int, dy int) {
	mut divider := app.tile_edit or { return }
	a := divider.first or { return }
	b := divider.second or { return }
	if a.min_w == 0 || b.min_w == 0 { return }
	delta := if divider.vertical { dy } else { dx }
	if delta == 0 { return }
	span, current, low, other := if divider.vertical {
		divider.area.h, a.area.h, a.min_h, b.min_h
	} else {
		divider.area.w, a.area.w, a.min_w, b.min_w
	}
	next := clamp(current + delta, low, span - other)
	if next == current || span <= 0 { return }
	divider.share = int((i64(next) * tile_scale + span / 2) / span)
	app.reflow_tiles(app.active_desktop)
	app.dirty = true
}

fn (mut app App) tile_key(e Event) {
	if app.tile_edit != none {
		if e.key == int(Key.enter) || e.key == int(Key.escape) {
			app.end_tile_edit(e.key == int(Key.enter))
		} else {
			dx, dy := direction_step(e.key)
			app.adjust_tile_divider(dx, dy)
		}
		return
	}
	if app.tile_command != .none && e.key == int(Key.escape) {
		app.tile_command = .none
		app.dirty = true
		return
	}
	if side := tile_direction(e.key) {
		app.tile_direction_command(side)
	} else if e.key_action != .repeat {
		match e.key {
			`n`, `p` { app.cycle_window(e.key == `p`) }
			`f` { app.toggle_window_fullscreen() }
			`t` { app.set_tiling(!app.tiling_enabled()) }
			`u` {
				if mut w := app.input_window() { app.remove_tile(mut w, true) }
			}
			`s`, `x`, `r` {
				app.tile_command = match e.key {
					`s` { TileCommand.split }
					`x` { TileCommand.swap }
					else { TileCommand.divider }
				}
				app.dirty = true
			}
			int(Key.enter), `?` { app.show_tile_menu() }
			else {}
		}
	}
}

fn (mut app App) tile_direction_command(side TileSide) {
	command := app.tile_command
	app.tile_command = .none
	app.dirty = true
	tiles := &app.tiles[app.active_desktop - 1]
	w := app.input_window() or { return }
	if command == .split && tiles.enabled {
		if tiles.root == none || w.tile_restore != none {
			app.tile_window_picker(w, side)
		} else {
			app.notify('Focus a tile to split it', 1800)
		}
		return
	}
	if tiles.fallback { return }
	root := tiles.root or { return }
	mut leaf := root.find(w) or { return }
	if command == .divider {
		if divider := app.tile_divider(w, side) { app.begin_tile_edit(divider) }
		return
	}
	mut best := TileNeighbor{}
	app.find_tile_neighbor(root, leaf.area, side, mut best)
	mut neighbor := best.window or { return }
	if command == .swap {
		mut other := root.find(neighbor) or { return }
		leaf.window, other.window = other.window, leaf.window
		root.measure_tiles()
		area := app.work_area()
		if root.min_w > area.w || root.min_h > area.h {
			leaf.window, other.window = other.window, leaf.window
			root.measure_tiles()
			app.notify('Those tiles cannot swap at this size', 1800)
			return
		}
		app.reflow_tiles(app.active_desktop)
	} else {
		app.activate_window(mut neighbor)
	}
}

fn (mut app App) tile_window_picker(anchor &Ctl, side TileSide) {
	mut windows := app.windows.filter(app.tile_candidate(it, app.active_desktop) && !same_ctl(it, anchor))
	windows.sort(a.window_order < b.window_order)
	mut menu := context_menu()
	for w in windows {
		mut item := menu.menu_item(w.caption, fn [anchor, side] (mut item Ctl, mut app App) {
			if mut window := item.link {
				if app.split_tile(mut window, if anchor.tile_restore == none { none } else { ?&Ctl(anchor) }, side) {
					app.activate_window(mut window)
				} else {
					app.notify('There is no room for that split', 1800)
				}
			}
		})
		item.link = w
	}
	if windows.len == 0 {
		app.notify('Open another window to split this tile', 1800)
		return
	}
	app.show_menu(menu, 0, app.work_area().y, none)
}

fn (mut app App) show_tile_menu() {
	mut menu := context_menu()
	for key, label in {int(`t`): if app.tiling_enabled() { 'Disable tiling' } else { 'Enable tiling' },
		int(`s`): 'Split tile', int(`x`): 'Swap with neighbor', int(`r`): 'Resize divider', int(`u`): 'Float window'} {
		menu.menu_item(label, fn [key] (mut _ Ctl, mut app App) {
			app.tile_key(Event{key: key})
		}, shortcut: rune(key).str())
	}
	app.show_menu(menu, 0, app.work_area().y, none)
}

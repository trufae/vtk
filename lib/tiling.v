module vtk

import math { max, min }

const tile_scale = 1000000

struct DesktopTiles {
mut:
	enabled  bool
	root     ?&Tile
	front    ?&Ctl
	fallback bool
}

@[heap]
struct Tile {
mut:
	window ?&Ctl
	first  ?&Tile
	second ?&Tile
	vertical bool
	share  int = tile_scale / 2
	min_w  int
	min_h  int
	area   Rect
}

fn (tile &Tile) find(w &Ctl) ?&Tile {
	if same_ctl(tile.window, w) { return tile }
	if first := tile.first {
		if found := first.find(w) { return found }
	}
	if second := tile.second { return second.find(w) }
	return none
}

// Copy only the ancestors of the replaced leaf. A proposed split can then
// be rejected without changing membership or discarding the original ratio.
fn (tile &Tile) replacing(target &Tile, replacement ?&Tile) ?&Tile {
	if tile == target { return replacement }
	first := tile.first or { return tile }
	second := tile.second or { return tile }
	left := first.replacing(target, replacement)
	right := second.replacing(target, replacement)
	a := left or { return right }
	b := right or { return left }
	if a == first && b == second { return tile }
	return &Tile{first: a, second: b, vertical: tile.vertical, share: tile.share}
}

fn (mut tile Tile) measure_tiles() {
	if w := tile.window {
		visible := !w.closed && !w.minimized && !w.hidden
		tile.min_w = if visible { w.min_w } else { 0 }
		tile.min_h = if visible { w.min_h } else { 0 }
		return
	}
	mut first := tile.first or { return }
	mut second := tile.second or { return }
	first.measure_tiles()
	second.measure_tiles()
	tile.min_w = if tile.vertical { max(first.min_w, second.min_w) } else { first.min_w + second.min_w }
	tile.min_h = if tile.vertical { first.min_h + second.min_h } else { max(first.min_h, second.min_h) }
}

fn (tile &Tile) largest_leaf() ?&Tile {
	if tile.window != none { return tile }
	first := tile.first or { return none }
	second := tile.second or { return none }
	a := first.largest_leaf() or { return second.largest_leaf() }
	b := second.largest_leaf() or { return a }
	if a.min_w == 0 { return b }
	if b.min_w == 0 { return a }
	return if a.area.w * a.area.h >= b.area.w * b.area.h { a } else { b }
}

fn (mut tile Tile) arrange_tiles(area Rect, front ?&Ctl, fallback bool) {
	tile.area = area
	if mut w := tile.window {
		if tile.min_w == 0 || w.is_fullscreen() || w.maximized || (fallback && !same_ctl(w, front)) { return }
		w.layout_bounds(Rect{area.x, area.y, if w.max_w > 0 { min(area.w, w.max_w) } else { area.w },
			if w.max_h > 0 { min(area.h, w.max_h) } else { area.h }})
		return
	}
	mut a := tile.first or { return }
	mut b := tile.second or { return }
	if a.min_w == 0 || b.min_w == 0 {
		if a.min_w > 0 { a.arrange_tiles(area, front, fallback) }
		if b.min_w > 0 { b.arrange_tiles(area, front, fallback) }
		return
	}
	if fallback {
		a.arrange_tiles(area, front, true)
		b.arrange_tiles(area, front, true)
	} else if tile.vertical {
		at := clamp(tile.division(area.h), a.min_h, area.h - b.min_h)
		a.arrange_tiles(Rect{area.x, area.y, area.w, at}, front, false)
		b.arrange_tiles(Rect{area.x, area.y + at, area.w, area.h - at}, front, false)
	} else {
		at := clamp(tile.division(area.w), a.min_w, area.w - b.min_w)
		a.arrange_tiles(Rect{area.x, area.y, at, area.h}, front, false)
		b.arrange_tiles(Rect{area.x + at, area.y, area.w - at, area.h}, front, false)
	}
}

fn (tile &Tile) division(span int) int {
	return int((i64(span) * tile.share + tile_scale / 2) / tile_scale)
}

// set_tiling enables or disables the split layout on the current desktop.
pub fn (mut app App) set_tiling(enabled bool) {
	id := app.active_desktop
	if app.tiles[id - 1].enabled == enabled { return }
	if enabled {
		app.tiles[id - 1].enabled = true
		mut windows := app.windows.filter(app.tile_candidate(it, id))
		windows.sort(a.window_order < b.window_order)
		for mut w in windows { app.auto_tile(mut w, none) }
		if active := app.input_window() {
			if active.tile_restore != none { app.tiles[id - 1].front = active }
		}
		app.reflow_tiles(id)
	} else {
		app.clear_tiles(id)
	}
	app.dirty = true
}

pub fn (app &App) tiling_enabled() bool {
	return app.tiles[app.active_desktop - 1].enabled
}

fn (app &App) tile_candidate(w &Ctl, desktop_id int) bool {
	return w.desktop_id == desktop_id && !w.closed && !w.hidden && !w.disabled && !w.minimized
		&& !w.dismissable && !w.is_modal() && !w.always_on_top && app.blocker(w) == none
}

fn (mut app App) clear_tiles(id int) {
	app.end_tile_edit(false)
	for mut w in app.windows {
		if w.desktop_id == id { app.restore_floating_rect(mut w) }
	}
	app.tiles[id - 1] = DesktopTiles{}
}

fn (mut app App) restore_floating_rect(mut w Ctl) {
	rect := w.tile_restore or { return }
	w.tile_restore = none
	w.leave_fullscreen()
	w.maximized = false
	w.layout_bounds(rect)
	app.keep_window_reachable(mut w, app.work_area())
}

fn (mut app App) remove_tile(mut w Ctl, restore bool) {
	if w.tile_restore == none { return }
	app.end_tile_edit(false)
	id := w.desktop_id
	mut tiles := &app.tiles[id - 1]
	if root := tiles.root {
		if leaf := root.find(w) { tiles.root = root.replacing(leaf, none) }
	}
	if same_ctl(tiles.front, &w) { tiles.front = none }
	if restore { app.restore_floating_rect(mut w) } else { w.tile_restore = none }
	app.reflow_tiles(id)
	app.dirty = true
}

fn (mut app App) reflow_tiles(id int) {
	mut tiles := &app.tiles[id - 1]
	mut root := tiles.root or {
		tiles.fallback = false
		return
	}
	root.measure_tiles()
	area := app.work_area()
	tiles.fallback = root.min_w > area.w || root.min_h > area.h
	if tiles.fallback {
		if front := tiles.front {
			if front.closed || front.hidden || front.minimized { tiles.front = none }
		}
		if tiles.front == none {
			if leaf := root.largest_leaf() { tiles.front = leaf.window }
		}
	}
	root.arrange_tiles(area, tiles.front, tiles.fallback)
}

fn (mut app App) auto_tile(mut w Ctl, preferred ?&Ctl) {
	id := w.desktop_id
	if !app.tiles[id - 1].enabled || !app.tile_candidate(&w, id) { return }
	root := app.tiles[id - 1].root or {
		app.split_tile(mut w, none, .right)
		return
	}
	target := if active := preferred {
		root.find(active) or { root.largest_leaf() or { return } }
	} else {
		root.largest_leaf() or { return }
	}
	side := if target.area.w >= target.area.h * 2 { TileSide.right } else { TileSide.bottom }
	if !app.split_tile(mut w, target.window, side) {
		app.split_tile(mut w, target.window, if side == .right { .bottom } else { .right })
	}
}

fn (mut app App) split_tile(mut w Ctl, target ?&Ctl, side TileSide) bool {
	id := w.desktop_id
	if !app.tiles[id - 1].enabled || !app.tile_candidate(&w, id) || same_ctl(&w, target) { return false }
	app.end_tile_edit(false)
	mut leaf := &Tile{window: &w}
	mut next := leaf
	if mut root := app.tiles[id - 1].root {
		anchor := target or { return false }
		at := root.find(anchor) or { return false }
		mut remaining := root
		if old := root.find(w) { remaining = root.replacing(old, none) or { return false } }
		leading := side in [.left, .top]
		branch := &Tile{first: if leading { leaf } else { at }, second: if leading { at } else { leaf },
			vertical: side in [.top, .bottom]}
		next = remaining.replacing(at, branch) or { return false }
	}
	next.measure_tiles()
	area := app.work_area()
	if next.min_w > area.w || next.min_h > area.h { return false }
	if w.tile_restore == none {
		w.leave_fullscreen()
		w.tile_restore = if w.maximized { w.saved } else { w.rect() }
		w.maximized = false
	}
	app.tiles[id - 1].root = next
	app.reflow_tiles(id)
	app.dirty = true
	return true
}

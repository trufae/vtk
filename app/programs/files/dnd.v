module files

import math
import os
import vtk

// Drag carries the payload between Files windows and the desktop while held.
const desktop_drag_origin = -1

struct Drag {
mut:
	active     bool
	origin     int = -1
	paths      []string
	x          int
	y          int
	copy       bool
	link       bool
	target     int = -1
	target_dir string
	target_col int = -1
	target_row int = -1
	valid      bool
}

// ---------------------------------------------------------------------------
// Overlay: the floating drag ghost
// ---------------------------------------------------------------------------

fn drag_label(drag Drag, ascii bool) string {
	noun := if drag.paths.len == 1 { '1 item' } else { '${drag.paths.len} items' }
	arrow := if ascii { '>' } else { '→' }
	if drag.target_dir == '' {
		return '${noun} · drop on a folder'
	}
	if !drag.valid {
		return '${noun} · cannot drop here'
	}
	verb := if drag.link { 'Link' } else if drag.copy { 'Copy' } else { 'Move' }
	return '${verb} ${noun} ${arrow} ${os.base(drag.target_dir)}'
}

fn (d &Drag) ghost_top(height int) int {
	return vtk.clamp(d.y - 1, 1, math.max(1, height - 5))
}

fn (d &Drag) invalidate_ghost(mut app vtk.App) {
	_, height := app.size()
	app.invalidate_area(vtk.Rect{0, d.ghost_top(height) - 1, 1, 5})
}

fn active_drag(app &vtk.App) ?Drag {
	c := app.mouse_capture_ctl() or { return none }
	p := pane_from(c) or { return none }
	drag := p.shared.drag
	if drag.active && c == p.canvas && drag.origin == p.id { return drag }
	return none
}

fn draw_overlay(mut app vtk.App, mut s vtk.Screen) {
	drag := active_drag(app) or { return }
	draw_drag_overlay(mut app, mut s, drag)
}

fn draw_drag_overlay(mut app vtk.App, mut s vtk.Screen, drag Drag) {
	t := app.theme
	width, height := app.size()
	label := drag_label(drag, s.ascii)
	w := math.min(math.max(14, vtk.text_width(label) + 8), math.max(8, width - 4))
	x := vtk.clamp(drag.x + 2, 0, math.max(0, width - math.max(11, w) - 1))
	card := vtk.Rect{x, drag.ghost_top(height), w, 3}
	back := vtk.Rect{card.x + 1, card.y - 1, card.w, card.h}
	frame := if drag.target_dir != '' && drag.valid { t.accent } else { vtk.red }
	s.fill(vtk.Rect{card.x + 2, card.y + 1, card.w, card.h}, ` `, vtk.black, vtk.black)
	s.fill(back, ` `, t.menu_fg, t.menu_bg)
	s.frame(back, false, t.dim, t.menu_bg)
	s.fill(card, ` `, t.menu_fg, t.menu_bg)
	s.frame(card, true, frame, t.menu_bg)
	s.text(card.x + 2, card.y + 1, if drag.copy {
		'+'
	} else if s.ascii {
		'>'
	} else {
		'▸'
	},
		frame, t.menu_bg, vtk.bold)
	s.text(card.x + 4, card.y + 1, clip_text(label, card.w - 5, ellipsis(&s)), t.menu_fg,
		t.menu_bg, vtk.bold)
}

// ---------------------------------------------------------------------------
// Drag and drop
// ---------------------------------------------------------------------------

fn pane_under(app &vtk.App, x int, y int) ?&Pane {
	w := app.window_at(x, y) or { return none }
	p := pane_from(w) or { return none }
	if p.canvas.canvas_viewport().intersection(w.content_rect()).contains(x, y) { return p }
	return none
}

fn hit_entry(p &Pane, x int, y int) (int, int) {
	grid := p.entry_grid()
	if p.issue != '' || !grid.area.contains(x, y) { return -1, -1 }
	row := (y - grid.area.y) / grid.cell_h
	if p.view == .columns {
		if p.cols.len == 0 { return -1, -1 }
		first, width := p.column_layout()
		last := p.cols.len - 1
		column := math.min(last, first + (x - grid.area.x) / width)
		area := column_area(grid.area, column - first, width, column == last)
		if area.w < 4 || !area.contains(x, y) { return -1, -1 }
		index := p.column_top(column, grid.rows) + row
		if index >= p.column_entries(column).len { return -1, -1 }
		return column, index
	}
	index := (p.canvas.top + row) * grid.cols + (x - grid.area.x) / grid.cell_w
	if index >= p.entries.len { return -1, -1 }
	return -1, index
}

fn entry_at(p &Pane, column int, row int) ?Entry {
	if column >= p.cols.len { return none }
	entries := if column < 0 { p.entries } else { p.column_entries(column) }
	if row < 0 || row >= entries.len { return none }
	return entries[row]
}

fn update_drag(mut app vtk.App, mut sh Shared, e vtk.Event) {
	old := sh.drag
	old.invalidate_ghost(mut app)
	sh.drag.x = e.x
	sh.drag.y = e.y
	sh.drag.copy = e.ctrl
	mut pane_id := -1
	mut dir := ''
	mut column := -1
	mut row := -1
	if over := pane_under(app, e.x, e.y) {
		pane_id = over.id
		col, index := hit_entry(over, e.x, e.y)
		dir = if col >= 0 { over.cols[col].path } else { over.path }
		if found := entry_at(over, col, index) {
			if found.dir {
				dir, column, row = if found.link { os.real_path(found.path) } else { found.path }, col, index
			}
		}
	} else if old.origin != desktop_drag_origin && app.window_at(e.x, e.y) == none {
		if area := app.desktop_area() {
			if area.contains(e.x, e.y) { dir = app.desktop_surface.directory }
		}
	}
	sh.drag.target = pane_id
	sh.drag.target_dir = dir
	sh.drag.target_col = column
	sh.drag.target_row = row
	if dir != old.target_dir || e.ctrl != old.copy {
		sh.drag.valid = drop_allowed(sh.drag.paths, dir, e.ctrl)
		sh.drag.link = dir != '' && dir == app.desktop_surface.directory && sh.drag.paths.all(is_program(it))
	}
	if pane_id != old.target || column != old.target_col || row != old.target_row {
		for other in sh.panes {
			if other.id == old.target || other.id == pane_id { other.canvas.invalidate_paint() }
		}
	}
	sh.drag.invalidate_ghost(mut app)
}

fn begin_drag(mut app vtk.App, mut p Pane, e vtk.Event) {
	if p.selected.len == 0 { return }
	paths := p.chosen_paths()
	if paths.len == 0 { return }
	p.pressing = false
	p.shared.drag = Drag{
		active: true
		origin: p.id
		paths:  paths
		x:      e.x
		y:      e.y
	}
	update_drag(mut app, mut p.shared, e)
	p.canvas.invalidate_paint()
}

fn cancel_drag(mut app vtk.App, mut sh Shared) {
	if !sh.drag.active { return }
	old := sh.drag
	sh.drag = Drag{}
	for other in sh.panes {
		if other.id == old.origin || other.id == old.target { other.canvas.invalidate_paint() }
	}
	old.invalidate_ghost(mut app)
}

fn finish_drag(mut app vtk.App, mut sh Shared, e vtk.Event) {
	update_drag(mut app, mut sh, e)
	drag := sh.drag
	cancel_drag(mut app, mut sh)
	if drag.valid {
		transfer(mut app, sh, drag.paths, drag.target_dir, drag.copy)
	}
}

fn transfer(mut app vtk.App, sh &Shared, paths []string, dest string, copy bool) {
	if paths.len == 0 { return }
	desktop := app.desktop_surface.directory
	mut moved := 0
	mut linked := 0
	mut failures := []string{}
	for path in paths {
		target := unique_target(path, dest)
		if dest == desktop && is_program(path) {
			os.symlink(os.real_path(path), target) or {
				failures << '${os.base(path)}: ${err.msg()}'
				continue
			}
			linked++
			continue
		} else if copy {
			os.cp_all(path, target, false) or {
				failures << '${os.base(path)}: ${err.msg()}'
				continue
			}
		} else {
			os.mv(path, target, overwrite: false) or {
				failures << '${os.base(path)}: ${err.msg()}'
				continue
			}
		}
		moved++
	}
	for other in sh.panes {
		if other.path == dest || paths.any(os.dir(it) == other.path) { other.refresh() }
	}
	if dest == desktop || paths.any(os.dir(it) == desktop) {
		if refresh := app.desktop_surface.refresh { refresh(mut app) }
	}
	if failures.len > 0 {
		app.notify(failures[0], 4000)
	}
	if moved > 0 {
		verb := if copy { 'Copied' } else { 'Moved' }
		noun := if moved == 1 { '1 item' } else { '${moved} items' }
		app.notify('${verb} ${noun} to ${os.base(dest)}', 2500)
	}
	if linked > 0 { app.notify('Created ${linked} program link(s)', 2500) }
}

fn drag_distance_reached(e vtk.Event, x int, y int) bool {
	dx, dy := e.x - x, e.y - y
	return dx * dx + dy * dy >= 4
}

fn (mut p Pane) drag_motion(e vtk.Event, mut app vtk.App) {
	if !drag_distance_reached(e, p.press_x, p.press_y) && p.marquee == none { return }
	if p.press_empty {
		p.marquee_select(e.x, e.y)
	} else {
		begin_drag(mut app, mut p, e)
	}
}

fn (mut p Pane) marquee_select(x int, y int) {
	band := vtk.Rect{math.min(p.press_x, x), math.min(p.press_y, y), math.abs(p.press_x - x) + 1,
		math.abs(p.press_y - y) + 1}.intersection(p.canvas.canvas_viewport())
	p.marquee = band
	p.selected = map[string]i64{}
	grid := p.entry_grid()
	over := band.intersection(grid.area)
	if p.view != .columns && over.w > 0 && over.h > 0 {
		left, right := (over.x - grid.area.x) / grid.cell_w, (over.x + over.w - 1 - grid.area.x) / grid.cell_w
		first, last := (over.y - grid.area.y) / grid.cell_h, (over.y + over.h - 1 - grid.area.y) / grid.cell_h
		for row in first .. last + 1 {
			start := (p.canvas.top + row) * grid.cols
			for index in start + left .. math.min(start + right + 1, p.entries.len) {
				entry := p.entries[index]
				p.selected[entry.path] = entry.size
			}
		}
	}
	p.update_status()
	p.canvas.invalidate_paint()
}

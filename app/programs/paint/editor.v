module paint

import math
import strings
import vtk

enum Interaction {
	brush
	select
	insert
	normal
}

fn (drawing &Drawing) selection() vtk.Rect {
	anchor := drawing.anchor or { return vtk.Rect{} }
	return vtk.Rect{
		math.min(anchor.x, drawing.caret.x),
		math.min(anchor.y, drawing.caret.y),
		math.abs(drawing.caret.x - anchor.x) + 1,
		math.abs(drawing.caret.y - anchor.y) + 1,
	}.intersection(drawing.page.drawable())
}

fn (mut drawing Drawing) move_caret(point Point, extend bool) {
	area := drawing.page.drawable()
	if extend {
		if drawing.anchor == none { drawing.anchor = drawing.caret }
	} else {
		drawing.anchor = none
	}
	drawing.caret = Point{vtk.clamp(point.x, area.x, area.x + area.w - 1), vtk.clamp(point.y, area.y, area.y + area.h - 1)}
	view := drawing.view(drawing.canvas.rect())
	drawing.origin = Point{
		vtk.clamp(view.x, drawing.caret.x - math.max(0, view.w - 1), drawing.caret.x),
		vtk.clamp(view.y, drawing.caret.y - math.max(0, view.h - 1), drawing.caret.y),
	}
}

fn (mut drawing Drawing) toggle_interaction(mode Interaction) {
	drawing.stop_drawing()
	drawing.interaction = if drawing.interaction == mode { .brush } else { mode }
	if drawing.interaction != .brush {
		drawing.move_caret(drawing.caret, drawing.anchor != none)
	}
}

fn (mut drawing Drawing) add_patch(area vtk.Rect, cells []ArtCell) {
	drawing.commit_patch(CellPatch{area: area, cells: cells})
}

fn (mut drawing Drawing) commit_patch(patch CellPatch) {
	drawing.stop_drawing()
	drawing.strokes << Stroke{layer: drawing.active_layer, patch: patch}
	drawing.undone = []
}

fn (mut drawing Drawing) copy_selection(cut bool, mut app vtk.App) {
	area := drawing.selection()
	if area.w == 0 || area.h == 0 { return }
	mut raster := Raster{}
	raster.render_layer(area, drawing.strokes, drawing.active_layer)
	mut text := strings.new_builder((area.w + 1) * area.h)
	for y in 0 .. area.h {
		at := y * area.w
		export_row(mut text, raster.cells[at .. at + area.w], ExportOptions{})
		if y + 1 < area.h { text.write_u8(`\n`) }
	}
	app.clipboard_set_with(text.str(), &CellPatch{area: area, cells: raster.cells})
	if cut {
		drawing.add_patch(area, [])
		drawing.move_caret(Point{area.x, area.y}, false)
	}
}

fn (drawing &Drawing) paste_area(width int, height int) vtk.Rect {
	selection := drawing.selection()
	start := if selection.w > 0 && selection.h > 0 { Point{selection.x, selection.y} } else { drawing.caret }
	area := drawing.page.drawable()
	x := vtk.clamp(start.x, area.x, area.x + area.w - 1)
	y := vtk.clamp(start.y, area.y, area.y + area.h - 1)
	return vtk.Rect{x, y, math.min(width, area.x + area.w - x), math.min(height, area.y + area.h - y)}
}

fn (mut drawing Drawing) paste_cells(patch &CellPatch) {
	area := drawing.paste_area(patch.area.w, patch.area.h)
	mut cells := []ArtCell{cap: area.w * area.h}
	for y in 0 .. area.h {
		at := y * patch.area.w
		cells << patch.cells[at .. at + area.w]
	}
	drawing.add_patch(area, cells)
	drawing.move_caret(Point{area.x, area.y}, false)
}

fn (mut drawing Drawing) paste_text(text string) {
	if text == '' { return }
	lines := read_art_rows(text, drawing.ink) or { return }
	mut width := 0
	for line in lines { width = math.max(width, line.len) }
	if width == 0 { return }
	area := drawing.paste_area(width, lines.len)
	mut cells := []ArtCell{len: area.w * area.h, init: ArtCell{coverage: .transparent}}
	for y in 0 .. area.h {
		for x, cell in lines[y] {
			if x >= area.w { break }
			cells[y * area.w + x] = cell
		}
	}
	drawing.add_patch(area, cells)
	drawing.move_caret(Point{area.x, area.y}, false)
}

fn (mut drawing Drawing) recolor_selection(rgb int) {
	area := drawing.selection()
	if area.w == 0 || area.h == 0 { return }
	mut cell := ArtCell{coverage: .transparent}
	cell.recolor(rgb, drawing.edit_bg)
	drawing.commit_patch(CellPatch{area: area, fill: cell})
}

fn (mut drawing Drawing) paste_clipboard(app &vtk.App) {
	if patch := app.clipboard_data[CellPatch]() {
		drawing.paste_cells(patch)
	} else {
		drawing.paste_text(app.clipboard_text())
	}
}

fn (mut drawing Drawing) erase_cells() {
	selection := drawing.selection()
	if selection.w > 0 && selection.h > 0 {
		drawing.add_patch(selection, [])
		drawing.move_caret(Point{selection.x, selection.y}, false)
	} else {
		drawing.move_caret(drawing.caret, false)
		drawing.add_patch(vtk.Rect{drawing.caret.x, drawing.caret.y, 1, 1}, [])
	}
}

fn (mut drawing Drawing) type_glyph(glyph rune) {
	width := vtk.rune_width(glyph)
	if width < 1 { return }
	drawing.move_caret(drawing.caret, false)
	x, y := drawing.caret.x, drawing.caret.y
	area := drawing.page.drawable()
	if x + width > area.x + area.w { return }
	mut cells := [ArtCell{...drawing.ink, glyph: glyph, cluster: ''}]
	if width == 2 { cells << ArtCell{...cells[0], glyph: 0} }
	drawing.add_patch(vtk.Rect{x, y, width, 1}, cells)
	if x + width < area.x + area.w {
		drawing.move_caret(Point{x + width, y}, false)
	} else if y + 1 < area.y + area.h {
		drawing.move_caret(Point{area.x, y + 1}, false)
	}
}

fn (mut drawing Drawing) editor_key(e vtk.Event, mut app vtk.App) bool {
	if e.ctrl || e.alt { return false }
	area := drawing.page.drawable()
	x, y := drawing.caret.x, drawing.caret.y
	normal := drawing.interaction in [.normal, .select]
	code := if normal {
		match e.key {
			int(`h`) { int(vtk.Key.left) }
			int(`j`) { int(vtk.Key.down) }
			int(`k`) { int(vtk.Key.up) }
			int(`l`) { int(vtk.Key.right) }
			int(`0`) { int(vtk.Key.home) }
			int(`$`) { int(vtk.Key.end) }
			else { e.key }
		}
	} else {
		e.key
	}
	extend := if drawing.interaction == .select { drawing.anchor != none || e.shift } else { e.shift }
	match code {
		int(vtk.Key.escape) {
			drawing.anchor = none
			drawing.interaction = if drawing.interaction == .insert || (drawing.interaction == .select && app.vim_mode) { .normal } else { .brush }
		}
		int(vtk.Key.left) { drawing.move_caret(Point{x - 1, y}, extend) }
		int(vtk.Key.right) { drawing.move_caret(Point{x + 1, y}, extend) }
		int(vtk.Key.up) { drawing.move_caret(Point{x, y - 1}, extend) }
		int(vtk.Key.down) { drawing.move_caret(Point{x, y + 1}, extend) }
		int(vtk.Key.home) { drawing.move_caret(Point{area.x, y}, extend) }
		int(vtk.Key.end) { drawing.move_caret(Point{area.x + area.w - 1, y}, extend) }
		int(vtk.Key.delete) { drawing.erase_cells() }
		else {
			if drawing.interaction == .insert {
				match code {
					int(vtk.Key.enter) { drawing.move_caret(Point{area.x, y + 1}, false) }
					int(vtk.Key.backspace) {
						if drawing.anchor == none {
							if x > area.x {
								drawing.move_caret(Point{x - 1, y}, false)
							} else if y > area.y {
								drawing.move_caret(Point{area.x + area.w - 1, y - 1}, false)
							} else {
								return true
							}
						}
						drawing.erase_cells()
					}
					else {
						if code < 32 || code > 0x10ffff || code in 0x7f .. 0xa0 || code in 0xd800 .. 0xe000 { return false }
						drawing.type_glyph(rune(code))
					}
				}
			} else if normal {
				match code {
					int(`v`) {
						if drawing.interaction == .select {
							drawing.anchor = none
							drawing.interaction = .normal
						} else {
							drawing.interaction = .select
							drawing.anchor = drawing.caret
						}
					}
					int(`y`) { drawing.copy_selection(false, mut app) }
					int(`d`) { drawing.copy_selection(true, mut app) }
					int(`p`) { drawing.paste_clipboard(app) }
					int(`x`) { drawing.erase_cells() }
					int(`u`) { drawing_action(mut drawing, .undo, mut app) }
					else { return false }
				}
			} else {
				return false
			}
		}
	}
	update(mut drawing)
	app.invalidate()
	return true
}

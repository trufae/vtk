module slides

import math
import vtk

struct CubeFaces {
	width  int
	height int
	ascii  bool
	left   []vtk.Cell
	right  []vtk.Cell
}

struct CubeEdge {
	x     int
	scale f64
}

fn (mut deck Deck) draw_cube(mut screen vtk.Screen, area vtk.Rect, progress f64) {
	if area.w < 2 || area.h < 2 { return }
	if progress == 0 || progress == 1 {
		index := if progress == 0 { deck.transition_from } else { deck.transition_to }
		deck.draw_presentation_slide(mut screen, area, index)
		return
	}
	// Keep the earlier slide on the left. Going back reverses the same turn.
	if deck.cube_faces.width != area.w || deck.cube_faces.height != area.h
		|| deck.cube_faces.ascii != screen.ascii {
		mut face := vtk.Screen{ ascii: screen.ascii }
		face.resize(area.w, area.h)
		bounds := vtk.Rect{0, 0, area.w, area.h}
		deck.draw_presentation_slide(mut face, bounds, math.min(deck.transition_from, deck.transition_to))
		left := face.cell_snapshot()
		deck.draw_presentation_slide(mut face, bounds, math.max(deck.transition_from, deck.transition_to))
		deck.cube_faces = CubeFaces{area.w, area.h, screen.ascii, left, face.cell_snapshot()}
	}

	turn := if deck.transition_to > deck.transition_from { progress } else { 1 - progress }
	sine, cosine := math.sincos(turn * math.pi / 2)
	// Look straight at the shared edge. The two outer edges recede by the
	// sine and cosine of the turn, in units of one slide width.
	left_scale := 1 / (1 + 0.75 * sine)
	right_scale := 1 / (1 + 0.75 * cosine)
	left_width := int(math.round(area.w * cosine * left_scale))
	right_width := int(math.round(area.w * sine * right_scale))
	left := CubeEdge{area.x + (area.w - left_width - right_width) / 2, left_scale}
	seam := CubeEdge{left.x + left_width, 1}
	right := CubeEdge{seam.x + right_width, right_scale}
	// Light from the left keeps the fold visible even on identical backgrounds.
	draw_cube_face(mut screen, area, deck.cube_faces.left, left, seam, 0xffffff, int(12 * sine * sine))
	draw_cube_face(mut screen, area, deck.cube_faces.right, seam, right, 0, int(50 * cosine * cosine))
}

fn draw_cube_face(mut screen vtk.Screen, area vtk.Rect, cells []vtk.Cell, left CubeEdge, right CubeEdge, tint int, shade int) {
	mut prev_x, mut prev_inset := -1, -1
	for x in left.x .. right.x {
		// Interpolate inverse depth at each cell center, then undo the
		// perspective division to sample the original full-size slide.
		t := (x - left.x + 0.5) / (right.x - left.x)
		scale := (1 - t) * left.scale + t * right.scale
		sx := int(area.w * t * right.scale / scale)
		inset := int(math.round(area.h * (1 - scale) / 2))
		rows := area.h - 2 * inset
		for y in 0 .. rows {
			sy := (2 * y + 1) * area.h / (2 * rows)
			at := sy * area.w + sx
			cell := cells[at]
			fg := blend_rgb(vtk.color_as_rgb(cell.fg), tint, shade, 100)
			bg := blend_rgb(vtk.color_as_rgb(cell.bg), tint, shade, 100)
			dy := area.y + inset + y
			// Only draw a wide glyph when both halves survive the projection.
			if cell.continuation && prev_x + 1 == sx && prev_inset == inset {
				screen.text(x - 1, dy, cells[at - 1].glyph, fg, bg, cell.attr)
			} else if cell.continuation || (sx + 1 < area.w && cells[at + 1].continuation) {
				screen.put(x, dy, ` `, fg, bg, 0)
			} else {
				screen.text(x, dy, cell.glyph, fg, bg, cell.attr)
			}
		}
		prev_x, prev_inset = sx, inset
	}
}

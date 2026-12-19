module pics

import math { max, min }
import os
import vtk

const tile_height = 5

fn sidebar_rows(c &vtk.Ctl) (int, int) {
	return c.row_count, max(1, c.content_rect().h / tile_height)
}

fn (mut viewer Viewer) setup_sidebar(mut app vtk.App) {
	viewer.sidebar.scrollbar = true
	viewer.sidebar.canvas_rows = sidebar_rows
	viewer.sidebar.paint = fn [mut viewer, mut app] (mut c vtk.Ctl, mut screen vtk.Screen) {
		viewer.paint_sidebar(mut c, mut screen, mut app)
	}
	viewer.sidebar.mousefn = fn [mut viewer] (mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		if e.button != .left || !e.pressed || e.motion { return false }
		_, rows := sidebar_rows(c)
		row := (e.y - c.content_rect().y) / tile_height
		index := c.top + row
		if row < rows && index < c.row_count && index != viewer.gallery.index {
			viewer.gallery.select(index)
			viewer.update()
		}
		app.set_focus(viewer.canvas)
		return true
	}
	viewer.window.destroy = fn [viewer] (mut _ vtk.Ctl, mut app vtk.App) {
		app.cancel_hook(viewer.preview_hook)
	}
}

// One outstanding decode per window. The worker never touches UI state and
// can finish even if the window closes while it is reading the file.
fn read_preview(path string, ready chan Preview) {
	photo := load_photo(path, preview_size) or {
		ready <- Preview{}
		return
	}
	ready <- Preview{photo}
}

fn (mut viewer Viewer) request_preview(index int, mut app vtk.App) {
	if viewer.preview_hook != 0 { return }
	g := &viewer.gallery
	revision := g.revision
	ready := chan Preview{cap: 1}
	spawn read_preview(os.join_path(g.directory, g.names[index]), ready)
	viewer.preview_hook = app.every(15, fn [mut viewer, ready, index, revision] (mut app vtk.App) {
		select {
			result := <-ready {
				app.cancel_hook(viewer.preview_hook)
				viewer.preview_hook = 0
				if viewer.gallery.revision == revision && index !in viewer.gallery.previews {
					viewer.gallery.previews[index] = result
				}
				viewer.sidebar.invalidate_paint()
			}
			else {}
		}
	})
}

fn (mut viewer Viewer) paint_sidebar(mut c vtk.Ctl, mut screen vtk.Screen, mut app vtk.App) {
	mut g := &viewer.gallery
	area := c.canvas_viewport()
	_, rows := sidebar_rows(c)
	if viewer.shown_index != g.index || viewer.shown_rows != rows {
		c.top = vtk.clamp(c.top, max(0, g.index - rows + 1), g.index)
		viewer.shown_index, viewer.shown_rows = g.index, rows
	}
	end := min(c.top + rows, g.names.len)
	for i, _ in g.previews {
		if i < c.top || i >= end { g.previews.delete(i) }
	}
	bg := vtk.color_rgb(34, 39, 48)
	screen.fill(area, ` `, vtk.white, bg)
	for i in c.top .. end {
		y := area.y + (i - c.top) * tile_height
		tile := vtk.Rect{area.x, y, area.w, min(tile_height, area.h)}
		selected := i == g.index
		color := if selected { vtk.color_rgb(30, 95, 155) } else { bg }
		if selected { screen.fill(tile, ` `, vtk.bright_white, color) }
		bounds := tile.inset(left: 1, right: 1, bottom: 1)
		if preview := g.previews[i] {
			if photo := preview.photo {
				screen.draw_image(bounds, &photo.raster, mode: .mosaic, bg: color)
			} else {
				screen.text(tile.x + tile.w / 2, y + bounds.h / 2, '!', vtk.red, color, vtk.bold)
			}
		} else {
			screen.text(tile.x + tile.w / 2 - 1, y + bounds.h / 2, '...', vtk.gray, color, 0)
			viewer.request_preview(i, mut app)
		}
		if selected { screen.put(tile.x, y + tile.h - 1, `>`, vtk.bright_white, color, vtk.bold) }
		screen.text(tile.x + 1, y + tile.h - 1, g.names[i], vtk.bright_white, color, 0)
	}
}

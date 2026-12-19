module pics

import math { max, min }
import os
import vtk

// Zoom and resize can outgrow the first preview. Doubling the resolution
// avoids decoding again for every small step of the wheel.
fn (mut viewer Viewer) ensure_detail(mut photo Photo, bounds vtk.Rect, mut app vtk.App) {
	w, h := viewer.mode.cell_size()
	needed := min(max(bounds.w * w, bounds.h * h), max(photo.width, photo.height))
	current := max(photo.pixels.rect.dx(), photo.pixels.rect.dy())
	if needed > current && !photo.detail_failed {
		mut limit := current
		for limit < needed { limit *= 2 }
		viewer.request_preview(viewer.gallery.index, limit, mut app)
	} else if needed <= preview_size && current > preview_size {
		if preview := viewer.gallery.previews[viewer.gallery.index].photo {
			photo.use_pixels(preview) or { return }
		}
	}
}

fn (mut p Photo) use_pixels(source &Photo) ! {
	if !p.matches(source.stat) { return error('The picture changed on disk. Reload it first.') }
	p.set_pixels(oriented(source.pixels, p.turns, p.flip_x, p.flip_y))!
}

// One outstanding decode per window. The worker never touches UI state and
// can finish even if the window closes while it is reading the file.
fn read_preview(path string, limit int, ready chan Preview) {
	photo := load_photo(path, limit) or {
		ready <- Preview{}
		return
	}
	ready <- Preview{photo}
}

fn (mut viewer Viewer) request_preview(index int, limit int, mut app vtk.App) {
	if viewer.preview_hook != 0 { return }
	g := &viewer.gallery
	revision := g.revision
	ready := chan Preview{cap: 1}
	spawn read_preview(os.join_path(g.directory, g.names[index]), limit, ready)
	viewer.preview_hook = app.every(15, fn [mut viewer, ready, index, revision, limit] (mut app vtk.App) {
		select {
			result := <-ready {
				app.cancel_hook(viewer.preview_hook)
				viewer.preview_hook = 0
				viewer.canvas.invalidate_paint()
				viewer.sidebar.invalidate_paint()
				mut gallery := &viewer.gallery
				if gallery.revision != revision { return }
				if limit == preview_size {
					if index !in gallery.previews { gallery.previews[index] = result }
				} else if index == gallery.index {
					mut photo := gallery.photo or { return }
					photo.detail_failed = true
					detail := result.photo or {
						app.notify('Could not load more detail. Reload to try again.', 3500)
						return
					}
					photo.use_pixels(detail) or {
						app.notify(err.msg(), 3500)
						return
					}
					photo.detail_failed = false
				}
			}
			else {}
		}
	})
}

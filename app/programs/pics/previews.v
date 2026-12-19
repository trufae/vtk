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
	photo := load_photo(path, max_dimension: limit, low_memory: true) or {
		ready <- Preview{}
		return
	}
	ready <- Preview{photo}
}

@[heap]
struct PreviewLoader {
mut:
	hook int
}

fn (mut loader PreviewLoader) cancel(mut app vtk.App) {
	if loader.hook != 0 { app.cancel_hook(loader.hook) }
	loader.hook = 0
}

fn (mut loader PreviewLoader) load(path string, limit int, mut app vtk.App, complete fn (Preview, mut vtk.App)) {
	if loader.hook != 0 { return }
	ready := chan Preview{cap: 1}
	spawn read_preview(path, limit, ready)
	loader.hook = app.every(15, fn [mut loader, ready, complete] (mut app vtk.App) {
		select {
			result := <-ready {
				loader.cancel(mut app)
				complete(result, mut app)
			}
			else {}
		}
	})
}

fn (mut viewer Viewer) request_preview(index int, limit int, mut app vtk.App) {
	if viewer.loader.hook != 0 { return }
	g := &viewer.gallery
	revision := g.revision
	path := os.join_path(g.directory, g.names[index])
	viewer.loader.load(path, limit, mut app, fn [mut viewer, index, revision, limit] (result Preview, mut app vtk.App) {
		viewer.canvas.invalidate_paint()
		viewer.sidebar.invalidate_paint()
		mut gallery := &viewer.gallery
		if gallery.revision != revision { return }
		if limit == preview_size {
			if index !in gallery.previews { gallery.previews[index] = result }
		} else if index == gallery.index {
			mut photo := gallery.photo or { return }
			detail := result.photo or {
				photo.detail_failed = true
				app.notify('Could not load more detail. Reload to try again.', 3500)
				return
			}
			photo.use_pixels(detail) or {
				photo.detail_failed = true
				app.notify(err.msg(), 3500)
			}
		}
	})
}

// Thumbnails belongs to a single directory view. Cache failures too, so a
// broken picture does not start another decode on every repaint.
@[heap]
pub struct Thumbnails {
mut:
	loader PreviewLoader
	entries map[string]Preview
}

pub fn (mut thumbnails Thumbnails) clear(mut app vtk.App) {
	thumbnails.loader.cancel(mut app)
	thumbnails.entries = map[string]Preview{}
}

pub fn (mut thumbnails Thumbnails) picture(path string, mut app vtk.App) ?vtk.RasterImage {
	if preview := thumbnails.entries[path] {
		photo := preview.photo or { return none }
		return photo.raster
	}
	if thumbnails.loader.hook == 0 {
		thumbnails.loader.load(path, vtk.icon_width * 2, mut app, fn [mut thumbnails, path] (result Preview, mut app vtk.App) {
			thumbnails.entries[path] = result
			app.invalidate()
		})
	}
	return none
}

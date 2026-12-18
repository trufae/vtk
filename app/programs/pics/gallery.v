module pics

import image
import math { max, min }
import os
import vtk

const extensions = ['png', 'jpg', 'jpeg']

pub fn supports_file(path string) bool {
	return os.file_ext(path).to_lower().trim_left('.') in extensions
}

struct Gallery {
mut:
	directory string
	names     []string
	index     int = -1
	photo     ?&Photo
	issue     string
}

fn (g &Gallery) path() string {
	name := g.names[g.index] or { return '' }
	return os.join_path(g.directory, name)
}

// A broken picture keeps its slot so browsing can continue in either direction.
fn (mut g Gallery) select(index int) {
	g.index = index
	g.photo = none
	g.issue = ''
	if index < 0 { return }
	g.photo = load_photo(g.path()) or {
		g.issue = err.msg()
		return
	}
}

fn (mut g Gallery) open(path string) ! {
	full := os.abs_path(path)
	folder := os.is_dir(full)
	directory := os.real_path(if folder { full } else { os.norm_path(os.join_path(full, '..')) })
	name := if folder { '' } else { os.base(full) }
	if !folder && !supports_file(name) { return error('Choose a JPEG or PNG file') }
	mut names := []string{}
	for item in os.ls(directory)! {
		if !supports_file(item) || (item.starts_with('.') && item != name) { continue }
		if !os.is_dir(os.join_path(directory, item)) { names << item }
	}
	names.sort()
	index := if folder { 0 } else { names.index(name) }
	if index < 0 { return error('Picture not found: ${name}') }
	g.directory = directory
	g.names = names
	g.select(if names.len > 0 { index } else { -1 })
}

fn (mut g Gallery) step(delta int) {
	if g.names.len > 1 { g.select((g.index + g.names.len + delta) % g.names.len) }
}

fn (mut g Gallery) advance_after_removal() {
	g.names.delete(g.index)
	g.select(min(g.index, g.names.len - 1))
}

// Check again after a modal dialog. A different file could now occupy this path.
fn (g &Gallery) checked_path() !string {
	photo := g.photo or { return error('Open a picture first') }
	path := g.path()
	current := os.stat(path)!
	if current.get_filetype() != .regular || current.dev != photo.stat.dev
		|| current.inode != photo.stat.inode || current.size != photo.stat.size
		|| current.mtime != photo.stat.mtime {
		return error('The picture changed on disk. Reload it first.')
	}
	return path
}

fn (mut g Gallery) delete_current() ! {
	os.rm(g.checked_path()!)!
	g.advance_after_removal()
}

fn (mut g Gallery) relocate(directory string, name string) ! {
	source := g.checked_path()!
	if name.contains_any('/\\\x00') || os.is_abs_path(name) || !supports_file(name)
		|| (os.file_ext(name).to_lower() == '.png') != (os.file_ext(source).to_lower() == '.png') {
		return error('Enter a filename with the original picture format')
	}
	if !os.is_dir(directory) { return error('Choose an existing folder') }
	target := os.join_path(directory, name)
	if target == source { return }
	if os.exists(target) || os.is_link(target) { return error('${name} already exists') }
	os.mv(source, target, overwrite: false)!
	if directory == g.directory {
		g.names[g.index] = name
		g.names.sort()
		g.index = g.names.index(name)
	} else {
		g.advance_after_removal()
	}
}

struct Photo {
	stat os.Stat
mut:
	pixels image.NRGBA
	raster vtk.RasterImage
	turns  int
	zoom   int = 100
	pan_x  int
	pan_y  int
}

fn load_photo(path string) !&Photo {
	stat := os.stat(path)!
	if stat.get_filetype() != .regular { return error('Not a regular file') }
	mut photo := &Photo{stat: stat}
	photo.set_pixels(vtk.load_nrgba(path)!)!
	return photo
}

fn (mut p Photo) set_pixels(pixels image.NRGBA) ! {
	p.raster = vtk.raster_image(pixels.pix, pixels.rect.dx(), pixels.rect.dy(), .rgba8)!
	p.pixels = pixels
}

fn (mut p Photo) rotate(clockwise bool) ! {
	w, h := p.pixels.rect.dx(), p.pixels.rect.dy()
	mut dst := image.new_nrgba(image.rect(0, 0, h, w))
	for y in 0 .. h {
		for x in 0 .. w {
			color := p.pixels.nrgba_at(x, y)
			if clockwise {
				dst.set_nrgba(h - 1 - y, x, color)
			} else {
				dst.set_nrgba(y, w - 1 - x, color)
			}
		}
	}
	p.set_pixels(dst)!
	p.turns = (p.turns + if clockwise { 1 } else { 3 }) % 4
	p.pan_x, p.pan_y = 0, 0
}

// Zoom is relative to the aspect-fitted image. Only the visible part of this
// rectangle is sampled by Screen.draw_image, even at the highest zoom.
fn (p &Photo) bounds(area vtk.Rect) vtk.Rect {
	fit := p.raster.fit_bounds(area)
	w := max(1, (fit.w * p.zoom + 50) / 100)
	h := max(1, (fit.h * p.zoom + 50) / 100)
	x := (area.w - w) / 2
	y := (area.h - h) / 2
	return vtk.Rect{
		area.x + if w > area.w { vtk.clamp(x + p.pan_x, area.w - w, 0) } else { x },
		area.y + if h > area.h { vtk.clamp(y + p.pan_y, area.h - h, 0) } else { y },
		w, h,
	}
}

fn (mut p Photo) pan(area vtk.Rect, dx int, dy int) {
	r := p.bounds(area)
	p.pan_x = r.x - area.x - (area.w - r.w) / 2 + dx
	p.pan_y = r.y - area.y - (area.h - r.h) / 2 + dy
}

fn (mut p Photo) zoom_at(area vtk.Rect, x int, y int, closer bool) {
	before := p.bounds(area)
	p.zoom = vtk.clamp(if closer { (p.zoom * 5 + 2) / 4 } else { (p.zoom * 4 + 2) / 5 }, 10, 6400)
	p.pan_x, p.pan_y = 0, 0
	after := p.bounds(area)
	p.pan_x = x - after.x - int(i64(x - before.x) * after.w / before.w)
	p.pan_y = y - after.y - int(i64(y - before.y) * after.h / before.h)
}

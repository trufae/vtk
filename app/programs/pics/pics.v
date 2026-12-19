module pics

import os
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Pictures'
	icon:        '#'
	icon_art:    ' ______ \n| o    |\n| /\\/\\ |\n|______|'
	description: 'Browse, rotate and organize JPEG and PNG pictures'
	category:    'graphics'
	author:      'pancake'
}

pub type FolderChange = fn (mut vtk.App, string, string)

@[heap]
struct Viewer {
	changed ?FolderChange
mut:
	window  &vtk.Ctl @[required]
	canvas  &vtk.Ctl @[required]
	sidebar &vtk.Ctl @[required]
	status  &vtk.Ctl @[required]
	gallery Gallery
	mode    vtk.ImageMode
	mode_items []&vtk.Ctl
	hide_thumbnails bool
	shown_index int = -1
	shown_rows int
	loader PreviewLoader
	drag_x  int
	drag_y  int
}

pub fn run_args(args []string) {
	if common.forward_launch('pics', args) { return }
	mut app := vtk.new_app()
	common.run(mut app, fn [args] (mut app vtk.App) {
		open_file(mut app, common.LaunchRequest{args: args}.first_path() or { '' }, none)
	})
}

pub fn open_file(mut app vtk.App, path string, changed ?FolderChange) {
	mut viewer := &Viewer{
		window: app.window(app_info.name, 84, 26, application_id: 'vtk.pics')
		canvas: vtk.canvas(1, 1, none)
		sidebar: vtk.canvas(15, 1, none)
		status: vtk.statusbar('')
		gallery: Gallery{directory: os.getwd()}
		changed: changed
	}
	viewer.window.set_context(viewer)
	app.set_size_limits(mut viewer.window, 36, 8, 0, 0)
	viewer.window.keyfn = key
	viewer.canvas.set_context(viewer)
	viewer.canvas.paint = fn [mut viewer, mut app] (mut c vtk.Ctl, mut screen vtk.Screen) {
		viewer.paint(c.content_rect(), mut screen, mut app)
	}
	viewer.canvas.expand = true
	viewer.canvas.focusable = true
	viewer.canvas.mousefn = mouse
	viewer.canvas.mouse_capture = true
	viewer.setup_sidebar(mut app)
	mut body := vtk.box(true)
	mut toolbar := vtk.toolbar()
	viewer.build_commands(mut toolbar)
	body.add(mut toolbar)
	mut panes := vtk.box(false)
	panes.expand = true
	panes.add(mut viewer.sidebar)
	panes.add(mut viewer.canvas)
	body.add(mut panes)
	body.add(mut viewer.status)
	viewer.window.add(mut body)
	if path != '' { viewer.open(path, mut app) }
	viewer.update()
	app.set_focus(viewer.canvas)
}

fn (mut viewer Viewer) open(path string, mut app vtk.App) {
	viewer.gallery.open(path) or {
		app.notify(err.msg(), 3500)
		return
	}
	if viewer.gallery.photo != none {
		app.remember_recent_file('pics', viewer.gallery.path())
	}
}

fn (mut viewer Viewer) update() {
	g := &viewer.gallery
	hidden := viewer.hide_thumbnails || g.names.len < 2
	if hidden != viewer.sidebar.hidden {
		viewer.sidebar.hidden = hidden
		viewer.sidebar.invalidate()
	}
	if hidden {
		viewer.shown_index = -1
		viewer.gallery.keep_previews(0, 0)
	}
	viewer.sidebar.row_count = g.names.len
	viewer.sidebar.invalidate_paint()
	if photo := g.photo {
		w, h := photo.size()
		size := '${w}x${h}'
		angle := if photo.turns == 0 { '' } else { '  ${photo.turns * 90}°' }
		flip := if photo.flip_x && photo.flip_y { '  Flip XY' } else if photo.flip_x {
			'  Flip X'
		} else if photo.flip_y { '  Flip Y' } else { '' }
		mode := mode_name(viewer.mode)
		viewer.status.set_text('${g.index + 1}/${g.names.len}  ${size}  ${photo.zoom}%${angle}${flip}  ${mode}  |  ${g.names[g.index]}')
	} else if g.index >= 0 {
		viewer.status.set_text('${g.index + 1}/${g.names.len}  |  ${g.names[g.index]}')
	} else {
		viewer.status.set_text('Ctrl+O Open    Left/Right Browse    +/- Zoom    R Rotate')
	}
	viewer.canvas.invalidate_paint()
}

fn (mut viewer Viewer) paint(area vtk.Rect, mut screen vtk.Screen, mut app vtk.App) {
	bg := vtk.color_rgb(22, 25, 30)
	screen.fill(area, ` `, vtk.white, bg)
	clip := screen.set_clip(area)
	defer { screen.restore_clip(clip) }
	if mut photo := viewer.gallery.photo {
		bounds := photo.bounds(area)
		viewer.ensure_detail(mut photo, bounds, mut app)
		screen.draw_image(bounds, &photo.raster, mode: viewer.mode, fit: .stretch, bg: bg)
		return
	}
	mid := area.y + area.h / 2
	if viewer.gallery.issue != '' {
		title := 'Could not open this picture'
		screen.text(area.x + (area.w - title.len) / 2, mid - 1, title, vtk.bright_white, bg, vtk.bold)
		screen.text(area.x + 1, mid + 1, viewer.gallery.issue, vtk.white, bg, 0)
		return
	}
	if area.h >= 8 {
		for i, line in app_info.icon_art.split('\n') {
			screen.text(area.x + (area.w - vtk.icon_width) / 2, mid - 3 + i, line, vtk.cyan, bg, vtk.bold)
		}
	}
	hint := 'Ctrl+O   Open a JPEG or PNG'
	screen.text(area.x + (area.w - hint.len) / 2, mid + if area.h >= 8 { 2 } else { 0 }, hint,
		vtk.bright_white, bg, 0)
}

fn mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut viewer := c.context[Viewer]() or { return false }
	mut photo := viewer.gallery.photo or { return false }
	if !e.pressed { return false }
	if e.button in [.wheel_up, .wheel_down] {
		photo.zoom_at(c.content_rect(), e.x, e.y, e.button == .wheel_up)
		viewer.update()
		return true
	}
	if e.button != .left { return false }
	if e.motion {
		photo.pan(c.content_rect(), e.x - viewer.drag_x, e.y - viewer.drag_y)
	} else {
		app.set_focus(c)
	}
	viewer.drag_x, viewer.drag_y = e.x, e.y
	return true
}

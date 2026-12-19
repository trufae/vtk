module pics

import os
import vtk

const modes = [vtk.ImageMode.blocks, .blocks_gray, .mosaic, .braille, .braille_foreground,
	.braille_mono, .ascii, .ascii_color, .ascii_background]

fn mode_name(mode vtk.ImageMode) string {
	return match mode {
		.blocks { 'Blocks' }
		.blocks_gray { 'Blocks grayscale' }
		.mosaic { 'Mosaic' }
		.braille { 'Braille' }
		.braille_foreground { 'Braille foreground' }
		.braille_mono { 'Braille mono' }
		.ascii { 'ASCII' }
		.ascii_color { 'ASCII color' }
		.ascii_background { 'ASCII background' }
	}
}

enum Action {
	open
	reload
	rename
	move
	delete
	close
	previous
	next
	zoom_in
	zoom_out
	fit
	clockwise
	counterclockwise
	flip_horizontal
	flip_vertical
	mode
	thumbnails
	fullscreen
	about
}

fn (mut viewer Viewer) command(action Action) vtk.Callback {
	return fn [mut viewer, action] (mut _ vtk.Ctl, mut app vtk.App) {
		viewer.perform(action, mut app)
	}
}

fn (mut viewer Viewer) build_commands(mut toolbar vtk.Ctl) {
	mut file := viewer.window.add_menu('File')
	file.menu_item('Open...', viewer.command(.open), shortcut: 'Ctrl+O')
	file.add_recent_files('pics', fn (mut window vtk.Ctl, path string, mut app vtk.App) {
		mut viewer := window.context[Viewer]() or { return }
		viewer.open(path, mut app)
		viewer.update()
	})
	file.menu_item('Reload', viewer.command(.reload), shortcut: 'F5')
	file.menu_separator()
	file.menu_item('Rename...', viewer.command(.rename), shortcut: 'F2')
	file.menu_item('Move to folder...', viewer.command(.move), shortcut: 'M')
	file.menu_item('Delete...', viewer.command(.delete), shortcut: 'Del')
	file.menu_separator()
	file.menu_item('Close', viewer.command(.close), shortcut: 'Ctrl+Q')
	mut view := viewer.window.add_menu('View')
	view.menu_item('Previous picture', viewer.command(.previous), shortcut: 'Left / H')
	view.menu_item('Next picture', viewer.command(.next), shortcut: 'Right / L')
	view.menu_separator()
	view.menu_item('Zoom in', viewer.command(.zoom_in), shortcut: '+')
	view.menu_item('Zoom out', viewer.command(.zoom_out), shortcut: '-')
	view.menu_item('Fit to window', viewer.command(.fit), shortcut: '0')
	view.menu_item('Rotate clockwise', viewer.command(.clockwise), shortcut: '] / R')
	view.menu_item('Rotate counterclockwise', viewer.command(.counterclockwise), shortcut: '[')
	view.menu_item('Flip horizontally', viewer.command(.flip_horizontal), shortcut: 'X')
	view.menu_item('Flip vertically', viewer.command(.flip_vertical), shortcut: 'Y')
	view.menu_separator()
	view.menu_item('Thumbnails', viewer.command(.thumbnails), shortcut: 'F9')
	view.menu_item('Full screen', viewer.command(.fullscreen))
	mut render := viewer.window.add_menu('Render')
	for mode in modes {
		item := render.menu_item(mode_name(mode), fn [mut viewer, mode] (mut _ vtk.Ctl, mut app vtk.App) {
			viewer.set_mode(mode)
			viewer.update()
			app.set_focus(viewer.canvas)
		})
		viewer.mode_items << item
	}
	render.menu_separator()
	render.menu_item('Next mode', viewer.command(.mode), shortcut: 'B')
	viewer.set_mode(.blocks)
	mut help := viewer.window.add_menu('Help')
	help.menu_item('About Pictures', viewer.command(.about))
	for tool in [
		Tool{'Open', 'Open a picture (Ctrl+O)', .open},
		Tool{'Prev', 'Previous picture (Left or H)', .previous},
		Tool{'Next', 'Next picture (Right or L)', .next},
		Tool{'-', 'Zoom out', .zoom_out},
		Tool{'+', 'Zoom in, then drag or use Shift+arrows to pan', .zoom_in},
		Tool{'Fit', 'Fit to window (0)', .fit},
		Tool{'Rotate', 'Rotate right (] or R) or left ([) without changing the file', .clockwise},
		Tool{'Move', 'Move to folder (M)', .move},
		Tool{'Rename', 'Rename (F2)', .rename},
		Tool{'Delete', 'Delete picture (Del)', .delete},
	] {
		mut button := vtk.toolbutton(tool.label)
		button.set_tooltip(tool.hint)
		button.changed = viewer.command(tool.action)
		toolbar.add(mut button)
	}
}

fn (mut viewer Viewer) set_mode(mode vtk.ImageMode) {
	viewer.mode = mode
	for i, mut item in viewer.mode_items {
		mark := if modes[i] == mode { '* ' } else { '  ' }
		item.set_text(mark + mode_name(modes[i]))
	}
}

struct Tool {
	label string
	hint string
	action Action
}

fn key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut viewer := c.context[Viewer]() or { return false }
	if e.kind != .key || e.alt { return false }
	if e.ctrl {
		match e.key {
			`o` { viewer.perform(.open, mut app) }
			`q` { viewer.perform(.close, mut app) }
			else { return false }
		}
		return true
	}
	if e.shift && e.key !in [`+`, `=`] {
		mut photo := viewer.gallery.photo or { return false }
		area := viewer.canvas.content_rect()
		match e.key {
			int(vtk.Key.left) { photo.pan(area, 4, 0) }
			int(vtk.Key.right) { photo.pan(area, -4, 0) }
			int(vtk.Key.up) { photo.pan(area, 0, 2) }
			int(vtk.Key.down) { photo.pan(area, 0, -2) }
			else { return false }
		}
		viewer.canvas.invalidate_paint()
		return true
	}
	action := match e.key {
		int(vtk.Key.left), int(vtk.Key.page_up), `h` { Action.previous }
		int(vtk.Key.right), int(vtk.Key.page_down), int(vtk.Key.space), `l` { Action.next }
		`+`, `=` { Action.zoom_in }
		`-` { Action.zoom_out }
		`0` { Action.fit }
		`r`, `]` { Action.clockwise }
		`[` { Action.counterclockwise }
		`x` { Action.flip_horizontal }
		`y` { Action.flip_vertical }
		`b` { Action.mode }
		`m` { Action.move }
		int(vtk.Key.f2) { Action.rename }
		int(vtk.Key.f5) { Action.reload }
		int(vtk.Key.f9) { Action.thumbnails }
		int(vtk.Key.delete) { Action.delete }
		else { return false }
	}
	if e.key_action != .repeat || action !in [.delete, .rename, .move] {
		viewer.perform(action, mut app)
	}
	return true
}

fn (mut viewer Viewer) perform(action Action, mut app vtk.App) {
	mut g := &viewer.gallery
	match action {
		.open {
			path := app.file_pick_for(viewer.window, g.directory,
				filters: [vtk.FileFilter{label: 'JPEG and PNG pictures', extensions: extensions}]
			) or { return }
			viewer.open(path, mut app)
		}
		.close {
			app.close(mut viewer.window)
			return
		}
		.about {
			app.about_app_for(viewer.window, app_info)
			return
		}
		.fullscreen { app.set_fullscreen(mut viewer.window, !viewer.window.is_fullscreen()) }
		.reload {
			path := g.path()
			viewer.open(if os.exists(path) { path } else { g.directory }, mut app)
		}
		.previous, .next { g.step(if action == .previous { -1 } else { 1 }) }
		.mode { viewer.set_mode(modes[(modes.index(viewer.mode) + 1) % modes.len]) }
		.thumbnails { viewer.hide_thumbnails = !viewer.hide_thumbnails }
		.rename, .move, .delete {
			if g.photo == none { return }
			viewer.change_file(action, mut app) or {
				app.msgbox_for(viewer.window, 'Pictures', err.msg())
				return
			}
		}
		.clockwise, .counterclockwise, .flip_horizontal, .flip_vertical {
			mut photo := g.photo or { return }
			photo.transform(action) or { app.notify(err.msg(), 3500) }
		}
		.zoom_in, .zoom_out, .fit {
			mut photo := g.photo or { return }
			if action == .fit {
				photo.zoom = 100
				photo.pan_x, photo.pan_y = 0, 0
			} else {
				area := viewer.canvas.content_rect()
				photo.zoom_at(area, area.x + area.w / 2, area.y + area.h / 2, action == .zoom_in)
			}
		}
	}
	viewer.update()
	app.set_focus(viewer.canvas)
}

fn (mut viewer Viewer) change_file(action Action, mut app vtk.App) ! {
	mut g := &viewer.gallery
	name := g.names[g.index]
	mut destination := g.directory
	match action {
		.rename {
			mut new_name := app.prompt_for(viewer.window, 'Rename picture', 'New filename', name) or { return }
			if new_name.trim_space() == '' { return error('Enter a filename') }
			if os.file_ext(new_name) == '' { new_name += os.file_ext(name) }
			if new_name == name { return }
			g.relocate(destination, new_name)!
			app.remember_recent_file('pics', g.path())
		}
		.move {
			dest := app.file_pick_for(viewer.window, g.directory, folders_only: true) or { return }
			destination = os.real_path(dest)
			if destination == g.directory { return }
			g.relocate(destination, name)!
			app.notify('Moved ${name} to ${destination}', 2500)
		}
		.delete {
			if !app.confirm_for(viewer.window, 'Delete picture', 'Permanently delete ${name}?') { return }
			g.delete_current()!
		}
		else { return }
	}
	if changed := viewer.changed { changed(mut app, g.directory, destination) }
}

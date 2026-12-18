module pics

import image
import image.color
import image.jpeg
import image.png
import io.util
import os
import vtk

fn sample() image.NRGBA {
	mut img := image.new_nrgba(image.rect(0, 0, 3, 2))
	img.set_nrgba(0, 0, color.NRGBA{255, 0, 0, 255})
	img.set_nrgba(2, 1, color.NRGBA{0, 0, 255, 128})
	return img
}

fn test_browse_decode_rotate_and_skip_unreadable_pictures() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-pics-')!)
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'a.png')
	data := png.encode_to_bytes(sample())!
	os.write_file_array(path, data)!
	os.write_file(os.join_path(root, 'bad.jpg'), 'broken')!
	os.write_file_array(os.join_path(root, 'c.JPEG'), jpeg.encode_to_bytes(sample())!)!
	os.mkdir(os.join_path(root, 'folder.jpg'))!
	os.write_file(os.join_path(root, 'notes'), '')!
	mut g := Gallery{}
	g.open(root)!
	assert g.names == ['a.png', 'bad.jpg', 'c.JPEG']
	assert g.path() == path
	mut photo := g.photo or { return error(g.issue) }
	photo.rotate(true)!
	assert photo.pixels.rect == image.rect(0, 0, 2, 3)
	assert photo.pixels.nrgba_at(1, 0) == sample().nrgba_at(0, 0)
	assert photo.pixels.nrgba_at(0, 2) == sample().nrgba_at(2, 1)
	photo.rotate(false)!
	assert photo.pixels.pix == sample().pix
	assert os.read_bytes(path)! == data
	g.step(-1)
	assert g.index == 2 && g.photo != none
	g.step(-1)
	assert g.index == 1 && g.photo == none && g.issue != ''
	g.step(1)
	g.step(1)
	assert g.path() == path && g.issue == ''
}

fn test_file_changes_keep_selection_and_protect_other_files() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-pics-')!)
	defer { os.rmdir_all(root) or {} }
	dest := os.join_path(root, 'dest')
	os.mkdir(dest)!
	data := png.encode_to_bytes(sample())!
	for name in ['a.png', 'b.png'] {
		os.write_file_array(os.join_path(root, name), data)!
	}
	mut g := Gallery{}
	g.open(root)!
	for name in ['../bad.png', 'b.png', 'bad.txt', 'wrong-format.jpeg'] {
		if _ := g.relocate(root, name) { return error('Unexpected rename to ${name}') }
	}
	assert g.index == 0
	g.relocate(root, 'z.png')!
	assert g.index == 1 && g.names == ['b.png', 'z.png']
	g.relocate(dest, 'z.png')!
	assert os.read_bytes(os.join_path(dest, 'z.png'))! == data
	assert g.index == 0 && g.names == ['b.png']
	path := g.path()
	os.write_file(path, 'replacement')!
	if _ := g.delete_current() { return error('Deleted a changed file') }
	assert os.read_file(path)! == 'replacement'
}

fn test_window_commands_zoom_pan_and_delete_confirmation() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-pics-')!)
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'picture.png')
	os.write_file_array(path, png.encode_to_bytes(sample())!)!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.settings_file(os.join_path(root, 'vtk.ini'))
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 32})
	open_file(mut app, path, none)
	app.redraw()
	window := app.top_window() or { return error('Missing window') }
	assert window.text() == 'Pictures'
	viewer := window.context[Viewer]() or { return error('Missing viewer') }
	assert app.snapshot().contains('picture.png')
	app.dispatch(vtk.Event{key: `+`, shift: true})
	assert viewer.status.text().contains('125%')
	photo := viewer.gallery.photo or { return error(viewer.gallery.issue) }
	area := viewer.canvas.content_rect()
	press := vtk.Event{kind: .mouse, x: area.x + area.w / 2, y: area.y + area.h / 2, button: .left, pressed: true}
	app.dispatch(vtk.Event{...press, button: .wheel_up})
	assert photo.zoom > 125
	before := photo.bounds(area)
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, y: press.y + 2, motion: true})
	app.dispatch(vtk.Event{...press, pressed: false})
	assert photo.bounds(area).y == before.y + 2
	app.dispatch(vtk.Event{key: int(vtk.Key.down), shift: true})
	assert photo.bounds(area) == before
	app.dispatch(vtk.Event{key: `-`})
	assert photo.zoom == 125
	app.dispatch(vtk.Event{key: `0`})
	assert photo.zoom == 100 && photo.pan_y == 0
	mut rotate := window.children().last().children()[0].children().filter(it.text() == 'Rotate')[0]
	rotate.fire()
	assert viewer.status.text().contains('90°')
	app.dispatch(vtk.Event{key: `l`})
	assert photo.turns == 0
	for mode in ['Braille', 'ASCII', 'Blocks'] {
		app.dispatch(vtk.Event{key: `b`})
		assert viewer.status.text().contains(mode)
	}
	for accept in [false, true] {
		app.after(0, fn [accept] (mut app vtk.App) {
			if accept { app.dispatch(vtk.Event{key: int(vtk.Key.tab)}) }
			app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
		})
		app.dispatch(vtk.Event{key: int(vtk.Key.delete)})
		assert os.exists(path) == !accept
	}
	assert viewer.gallery.photo == none && viewer.gallery.names.len == 0
}

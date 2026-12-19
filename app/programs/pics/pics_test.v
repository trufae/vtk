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
	photo.transform(.clockwise)!
	assert photo.pixels.rect == image.rect(0, 0, 2, 3)
	assert photo.pixels.nrgba_at(1, 0) == sample().nrgba_at(0, 0)
	assert photo.pixels.nrgba_at(0, 2) == sample().nrgba_at(2, 1)
	photo.transform(.counterclockwise)!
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
	app.dispatch(vtk.Event{key: `[`})
	assert photo.turns == 0
	app.dispatch(vtk.Event{key: `x`})
	assert photo.pixels.nrgba_at(2, 0) == sample().nrgba_at(0, 0)
	assert viewer.status.text().contains('Flip X')
	app.dispatch(vtk.Event{key: `]`})
	assert photo.pixels.nrgba_at(1, 2) == sample().nrgba_at(0, 0)
	assert viewer.status.text().contains('Flip Y')
	app.dispatch(vtk.Event{key: `y`})
	assert photo.pixels.nrgba_at(1, 0) == sample().nrgba_at(0, 0)
	assert !viewer.status.text().contains('Flip')
	app.dispatch(vtk.Event{key: `r`})
	assert photo.turns == 2
	for mode in ['Blocks grayscale', 'Mosaic', 'Braille', 'Braille foreground', 'Braille mono',
		'ASCII', 'ASCII color', 'ASCII background', 'Blocks'] {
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

fn test_thumbnail_navigation_and_render_menu() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-pics-')!)
	defer { os.rmdir_all(root) or {} }
	data := png.encode_to_bytes(sample())!
	for i in 0 .. 9 {
		os.write_file_array(os.join_path(root, 'photo${i}.png'), data)!
	}
	mut app := vtk.new_app()
	defer { app.fini() }
	app.settings_file(os.join_path(root, 'vtk.ini'))
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 32})
	open_file(mut app, root, none)
	app.redraw()
	window := app.top_window() or { return error('Missing window') }
	viewer := window.context[Viewer]() or { return error('Missing viewer') }
	side := viewer.sidebar
	assert side.visible() && side.rect().x < viewer.canvas.rect().x
	assert app.snapshot().contains('>photo0.png')
	assert app.snapshot().contains('photo1.png')
	_, rows := sidebar_rows(side)
	for _ in 0 .. 100 {
		if viewer.gallery.previews.len == rows { break }
		app.step(20)
	}
	assert viewer.gallery.previews.len == rows
	second := viewer.gallery.previews[1].photo or { return error('Missing thumbnail') }
	assert second.pixels.pix == sample().pix
	press := vtk.Event{kind: .mouse, x: side.rect().x + 2, y: side.rect().y + tile_height + 1, button: .left, pressed: true}
	app.dispatch(press)
	assert viewer.gallery.index == 1
	app.dispatch(vtk.Event{key: `h`})
	assert viewer.gallery.index == 0
	app.dispatch(vtk.Event{key: `h`})
	app.redraw()
	assert viewer.gallery.index == 8 && app.snapshot().contains('>photo8.png')
	app.dispatch(vtk.Event{key: `l`})
	app.redraw()
	assert viewer.gallery.index == 0 && side.top == 0
	app.dispatch(vtk.Event{...press, button: .wheel_down})
	app.redraw()
	assert side.top > 0 && viewer.gallery.index == 0
	app.dispatch(press)
	assert viewer.gallery.index == side.top + 1
	app.dispatch(vtk.Event{key: int(vtk.Key.f9)})
	app.redraw()
	assert !side.visible()
	assert viewer.canvas.rect().x == side.rect().x
	app.dispatch(vtk.Event{key: int(vtk.Key.f9)})
	app.redraw()
	assert side.visible()
	render := window.children().filter(it.text() == 'Render')[0]
	mut mosaic := render.children().filter(it.text().trim_space() == 'Mosaic')[0]
	mosaic.fire()
	assert viewer.mode == .mosaic && mosaic.text() == '* Mosaic'
	assert viewer.status.text().contains('Mosaic')
	app.dispatch(vtk.Event{key: `b`})
	assert viewer.mode == .braille && mosaic.text() == '  Mosaic'
}

fn test_zoom_fetches_detail_without_changing_orientation_or_fit() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-pics-')!)
	defer { os.rmdir_all(root) or {} }
	path := os.join_path(root, 'wide.png')
	mut source := image.new_nrgba(image.rect(0, 0, 511, 260))
	source.set_nrgba(510, 259, color.NRGBA{250, 12, 72, 128})
	os.write_file_array(path, png.encode_to_bytes(source)!)!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.settings_file(os.join_path(root, 'vtk.ini'))
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 32})
	open_file(mut app, root, none)
	app.redraw()
	window := app.top_window() or { return error('Missing window') }
	viewer := window.context[Viewer]() or { return error('Missing viewer') }
	photo := viewer.gallery.photo or { return error(viewer.gallery.issue) }
	assert photo.pixels.rect.dx() == preview_size
	assert viewer.status.text().contains('511x260')
	assert !viewer.sidebar.visible()
	app.dispatch(vtk.Event{key: `]`})
	app.dispatch(vtk.Event{key: `x`})
	assert viewer.status.text().contains('260x511')
	for _ in 0 .. 10 { app.dispatch(vtk.Event{key: `+`}) }
	area := viewer.canvas.content_rect()
	before := photo.bounds(area)
	app.redraw()
	for _ in 0 .. 100 {
		if viewer.preview_hook == 0 { break }
		app.step(20)
	}
	assert photo.pixels.rect == image.rect(0, 0, 260, 511)
	assert photo.pixels.nrgba_at(259, 510) == source.nrgba_at(510, 259)
	assert photo.bounds(area) == before
	app.dispatch(vtk.Event{key: `0`})
	app.redraw()
	assert photo.pixels.rect.dy() == preview_size
	assert photo.turns == 1 && photo.flip_x
}

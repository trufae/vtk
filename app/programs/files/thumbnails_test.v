module files

import image
import image.color
import image.png
import io.util
import os
import vtk

fn test_file_and_desktop_thumbnails_precede_extensions_and_refresh() ! {
	root := os.real_path(util.temp_dir(pattern: 'vtk-thumbnails-')!)
	defer { os.rmdir_all(root) or {} }
	directory := os.join_path(root, 'desktop')
	os.mkdir(directory)!
	path := os.join_path(directory, 'pattern.PNG')
	mut pattern := image.new_nrgba(image.rect(0, 0, 16, 16))
	for y in 0 .. 16 {
		for x in 0 .. 16 {
			pattern.set_nrgba(x, y, if y % 4 < 2 { color.NRGBA{255, 0, 0, 255} } else { color.NRGBA{0, 0, 255, 255} })
		}
	}
	os.write_file_array(path, png.encode_to_bytes(pattern)!)!
	os.write_file(os.join_path(directory, 'broken.jpg'), 'broken')!
	os.write_file(os.join_path(directory, 'data.xyz'), '')!
	settings := os.join_path(root, 'vtk.ini')
	os.write_file(settings, '[vtk]\nicon_extensions = 1\n')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.settings_file(settings)
	app.settings_load()!
	app.dispatch(vtk.Event{kind: .resize, width: 160, height: 40})
	mount_desktop(mut app, directory)!
	mut pane := new_files_window(mut app, shared_for(mut app), directory)
	set_view(mut pane, .icons)
	app.move(mut pane.win, 55, 7)
	app.redraw()
	assert app.snapshot().count('| PNG  |') == 2
	app.picture_thumbnails = true
	app.redraw()
	for _ in 0 .. 100 {
		if app.snapshot().count('▀▀▀▀▀▀▀▀') >= 8 { break }
		app.step(20)
	}
	snapshot := app.snapshot()
	assert snapshot.count('▀▀▀▀▀▀▀▀') == 8
	assert !snapshot.contains('| PNG  |')
	assert snapshot.count('| JPG  |') == 2
	assert snapshot.count('| XYZ  |') == 2
	app.picture_thumbnails = false
	app.redraw()
	assert app.snapshot().count('| PNG  |') == 2
	os.write_file(path, 'invalid')!
	app.picture_thumbnails = true
	refresh_folders(mut app, directory, directory)
	app.redraw()
	assert !app.snapshot().contains('▀▀▀▀▀▀▀▀')
	assert app.snapshot().count('| PNG  |') == 2
}

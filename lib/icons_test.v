module vtk

import io.util
import os

fn test_ascii_icon_preserves_geometry_and_rejects_non_ascii() ! {
	assert parse_ascii_icon('@\n')!.text() == '@'
	assert parse_ascii_icon(' ___\r\n|   \\___\r\n|      |\r\n|______|\r\n')!.text() == outline_file_icons[0]
	for art in outline_file_icons {
		icon := parse_ascii_icon(art)!
		assert icon.wide() && icon.text() == art
	}
	for invalid in ['é', 'ab', '\t', '\x1b', '123456789\na\nb\nc', 'a\nb\nc\nd\ne'] {
		if _ := parse_ascii_icon(invalid) {
			assert false, invalid
		}
	}
}

fn test_app_metadata_round_trips_art_alongside_its_compact_icon() ! {
	info := AppInfo{ name: 'Files', icon: 'F', icon_art: outline_file_icons[0] }
	encoded := info.encode()
	assert encoded.contains('\nicon8x4=')
	assert parse_app_info(encoded)! == info
	assert parse_app_info('format=1\nname=Files\nicon=F\nicon8x4=bad!\n')!.icon_art == ''
}

fn test_icon_background_preference_preserves_cells_and_round_trips() ! {
	dir := util.temp_dir(pattern: 'vtk-icon-background-')!
	defer { os.rmdir_all(dir) or {} }
	mut app := new_app()
	defer { app.fini() }
	path := os.join_path(dir, 'vtk.ini')
	app.settings_file(path)
	mut screen := Screen{}
	screen.resize(icon_width, icon_height)
	area := Rect{0, 0, icon_width, icon_height}
	screen.fill(area, `.`, white, blue)
	app.file_icon(.folder, true).draw(mut screen, 0, 0, white, red, 0)
	assert screen.cells[0].bg == red && screen.cells[0].glyph == ' '
	assert screen.cells[1].bg == red && screen.cells[1].glyph == '_'
	assert app.file_icon(.open_folder, false).text() != app.file_icon(.folder, false).text()

	app.settings_dialog()
	settings := (app.top_window() or { panic('missing Settings') }).context[Settings]() or {
		panic('missing icon settings')
	}
	assert settings.icon_background.get_value() == 1
	mut fill_background := settings.icon_background
	fill_background.set_value(0)
	screen.fill(area, `.`, white, blue)
	app.file_icon(.folder, true).draw(mut screen, 0, 0, white, red, 0)
	assert screen.cells[0].bg == blue && screen.cells[0].glyph == '.'
	assert screen.cells[1].bg == blue && screen.cells[1].glyph == '_'
	app.settings_save()!
	mut restored := new_app()
	defer { restored.fini() }
	restored.settings_file(path)
	restored.settings_load()!
	assert !restored.icon_background
	restored.settings_reset()!
	assert restored.icon_background
	os.write_file(path, '[vtk]\nicon_style = compact\n')!
	app.settings_load()!
	assert app.icon_background
}

fn test_settings_switches_and_persists_editable_icon_packs() ! {
	dir := util.temp_dir(pattern: 'vtk-icons-')!
	defer { os.rmdir_all(dir) or {} }
	mut app := new_app()
	defer { app.fini() }
	app.settings_file(os.join_path(dir, 'vtk.ini'))
	root := os.join_path(app.icon_packs_dir(), 'custom')
	os.mkdir_all(root)!
	file := os.join_path(root, 'folder.8x4.vtkicon')
	os.write_file(file, open_folder_icon)!
	os.write_file(os.join_path(root, 'app-calc.1x1.vtkicon'), '@\n')!
	os.write_file(os.join_path(root, 'app-calc.8x4.vtkicon'), open_folder_icon)!
	os.write_file(os.join_path(root, 'text.8x4.vtkicon'), 'x')!
	assert app.file_icon(.folder, true).text() == outline_file_icons[0]
	app.settings_dialog()
	settings := (app.top_window() or { panic('missing Settings') }).context[Settings]() or {
		panic('missing icon settings')
	}
	mut tabs := settings.tabs
	tabs.set_value(tabs.children().len - 1)
	app.redraw()
	assert app.snapshot().contains('Icon style:') && app.snapshot().contains('|______|')
	mut picker := settings.icons
	picker.set_value(settings.icon_styles.index('compact'))
	assert !app.large_icons()
	assert 'open' !in settings.icon_styles
	assert !picker.children().any(it.text().starts_with('Open folders'))
	picker.set_value(settings.icon_styles.index('outline'))
	assert app.large_icons() && app.file_icon(.folder, true).text() != open_folder_icon
	assert app.file_icon(.open_folder, true).text() == open_folder_icon
	picker.set_value(settings.icon_styles.index('pack:custom'))
	assert app.file_icon(.folder, true).text() == open_folder_icon
	assert app.file_icon(.text, true).text() == outline_file_icons[int(FileIcon.text)]
	launcher := Launcher{ name: 'Calc', start: fn (mut _ App) {}, options: LauncherOptions{ icon: '=', icon_id: 'calc' } }
	assert launcher.label(app) == '@ Calc'
	assert app.app_icon('calc', 'Calc', '=', '', true).text() == open_folder_icon
	app.settings_save()!
	mut restored := new_app()
	defer { restored.fini() }
	restored.settings_file(os.join_path(dir, 'vtk.ini'))
	restored.settings_load()!
	assert launcher.label(restored) == '@ Calc'
	os.write_file(file, outline_file_icons[0])!
	restored.reload_icon_pack()
	assert restored.file_icon(.folder, true).text() == outline_file_icons[0]
	restored.settings_reset()!
	assert launcher.label(restored) == '= Calc'
}

fn test_picture_and_extension_settings_apply_save_and_reset() ! {
	dir := util.temp_dir(pattern: 'vtk-icon-options-')!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'vtk.ini')
	mut app := new_app()
	defer { app.fini() }
	app.settings_file(path)
	app.settings_dialog()
	s := (app.top_window() or { panic('missing Settings') }).context[Settings]() or {
		panic('missing icon settings')
	}
	mut tabs := s.tabs
	tabs.set_value(tabs.children().len - 1)
	assert !app.picture_thumbnails && !app.icon_extensions
	mut thumbnails := s.picture_thumbnails
	mut extensions := s.icon_extensions
	thumbnails.set_value(1)
	extensions.set_value(1)
	app.redraw()
	assert app.snapshot().contains('Show picture thumbnails')
	assert app.snapshot().contains('Show extensions in file icons')
	assert app.snapshot().contains('| PNG  |')
	assert app.picture_thumbnails
	assert app.file_icon(.file, true, extension: '.XyZ').text().contains('| XYZ  |')
	assert app.file_icon(.image, false, extension: '.png').text() == '#'
	assert app.file_icon(.folder, true, extension: '.png').text() == outline_file_icons[0]
	for ext in ['', '.', '.toolong', '.é', '.bad\n'] {
		assert app.file_icon(.file, true, extension: ext).text() == outline_file_icons[1]
	}
	app.settings_save()!
	mut loaded := new_app()
	defer { loaded.fini() }
	loaded.settings_file(path)
	loaded.settings_load()!
	assert loaded.picture_thumbnails && loaded.icon_extensions
	loaded.settings_reset()!
	assert !loaded.picture_thumbnails && !loaded.icon_extensions
}

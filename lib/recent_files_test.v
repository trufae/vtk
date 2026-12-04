module vtk

import io.util
import os

fn test_recent_files_keep_five_and_survive_saving_and_resetting_settings() ! {
	directory := util.temp_dir(pattern: 'vtk-recent-')!
	defer { os.rmdir_all(directory) or {} }
	settings := os.join_path(directory, 'vtk.ini')
	os.write_file(settings, '[custom]\nvalue = keep\n')!
	mut app := new_app()
	app.settings_file(settings)
	paths := []string{len: 6, init: os.join_path(directory, 'file${index}.vtkdraw')}
	for path in paths { app.remember_recent_file('paint', path) }
	app.remember_recent_file('paint', paths[3])
	assert app.recent_files('paint')! == [paths[3], paths[5], paths[4], paths[2], paths[1]]

	reopened := os.join_path(directory, 'notes = draft.md ')
	app.remember_recent_file('word', reopened)
	app.settings_save()!
	assert app.settings_saved()
	assert app.recent_files('word')! == [reopened]
	assert app.recent_files('files')!.first() == reopened
	app.settings_reset()!
	assert !app.settings_saved()
	assert app.recent_files('paint')!.len == 5
	assert (os.read_file(settings)!).contains('[custom]\nvalue = keep')
}

fn test_open_recent_submenu_refreshes_and_clears_its_scope() ! {
	directory := util.temp_dir(pattern: 'vtk-recent-menu-')!
	defer { os.rmdir_all(directory) or {} }
	settings := os.join_path(directory, 'vtk.ini')
	mut app := new_app()
	defer { app.fini() }
	app.settings_file(settings)
	mut other := new_app()
	defer { other.fini() }
	other.settings_file(settings)
	mut window := app.window('Document', 50, 12)
	mut file := window.add_menu('File')
	file.add_recent_files('word', fn (mut window Ctl, path string, mut app App) {
		assert window.text() == 'Document'
		app.clipboard_set(path)
	})
	app.redraw()

	path := os.join_path(directory, 'New notes.md')
	other.remember_recent_file('word', path)
	other.remember_recent_file('paint', os.join_path(directory, 'Drawing.vtkdraw'))
	app.open_menu(file, 2, 2)
	app.choose_popup()
	assert app.popups.len == 2
	owner := app.popups.last().popup_owner or { panic('Missing recent menu') }
	assert owner.kids.first().text() == 'New notes.md'
	app.choose_popup()
	assert app.clipboard_text() == path

	app.open_menu(file, 2, 2)
	app.choose_popup()
	mut popup := app.popups.last()
	popup.value = owner.kids.len - 1
	app.choose_popup()
	assert other.recent_files('word')!.len == 0
	assert other.recent_files('paint')!.len == 1
	app.open_menu(file, 2, 2)
	app.choose_popup()
	assert owner.kids.first().text() == 'No recent files'
	assert owner.kids.last().disabled
}

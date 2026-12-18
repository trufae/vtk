module vtk

import os
import io.util
import v.vmod

fn file_pick_click(mut app App, list &Ctl, row int) {
	app.dispatch(Event{ kind: .mouse, x: list.x, y: list.y + row, button: .left, pressed: true })
}

fn test_list_choice_filters_words_and_returns_the_original_index() {
	mut app := new_app()
	defer { app.fini() }
	app.after(0, fn (mut app App) {
		assert (app.focused_ctl() or { panic('expected the item list') }).kind == .tree
		app.dispatch(Event{key: `/`})
		field := app.focused_ctl() or { panic('expected the filter field') }
		assert field.kind == .entry
		app.dispatch(Event{key: `z`})
		app.redraw()
		assert !app.snapshot().contains('Blue ocean')
		app.dispatch(Event{key: int(Key.enter)})
		dialog := field.owner_window() or { panic('expected the selector dialog') }
		assert !dialog.is_closed()
		app.dispatch(Event{key: int(Key.backspace)})
		for letter in 'bLuE cloud'.runes() { app.dispatch(Event{key: int(letter)}) }
		app.redraw()
		assert !app.snapshot().contains('Blue ocean') && !app.snapshot().contains('Cloud red')
		assert app.snapshot().contains('Blue cloud') && app.snapshot().contains('Cloud blue')
		app.dispatch(Event{key: int(Key.down)})
		app.dispatch(Event{key: int(Key.enter)})
	})
	assert app.list_choice_for(none, 'Select', ['Blue ocean', 'Blue cloud', 'Cloud red',
		'Cloud blue'], 0) == 3
}

fn test_about_box_reports_versions_without_an_author() ! {
	manifest := vmod.decode(@VMOD_FILE)!
	mut app := new_app()
	app.desktop = false
	mut window := app.window('About test', 40, 10)
	app.after(0, fn [manifest] (mut app App) {
		app.redraw()
		text := app.snapshot()
		assert text.contains('About VtkDemo')
		assert text.contains('VtkDemo version 1.2.3')
		assert text.contains('VTK version ${manifest.version}')
		assert !text.contains('Author:')
		mut dialog := app.top_window() or { panic('expected a window') }
		app.close(mut dialog)
	})
	app.about_app_for(window, AppInfo{ name: 'VtkDemo', version: '1.2.3' })
	assert app.windows.len == 1
	app.destroy_ctl(mut window)
}

fn test_about_app_box_reports_declared_credits_and_licenses() {
	mut app := new_app()
	defer { app.fini() }
	app.after(0, fn (mut app App) {
		app.redraw()
		text := app.snapshot()
		assert text.contains('Author: Ana Example')
		assert text.contains('Copyright: © 2026 Example')
		assert text.contains('Licenses: MIT OR Apache-2.0')
		mut dialog := app.top_window() or { panic('expected a window') }
		app.close(mut dialog)
	})
	app.about_app_for(none, AppInfo{
		name:      'Notes'
		version:   '1.2.3'
		author:    'Ana Example'
		copyright: '© 2026 Example'
		licenses:  'MIT OR Apache-2.0'
	})
}

fn test_confirmation_focuses_no_and_keeps_yes_as_the_default_button() {
	mut app := new_app()
	defer { app.fini() }
	owner := app.window('Owner', 40, 10)
	for accept in [false, true] {
		app.after(0, fn [accept] (mut app App) {
			dialog := app.top_window() or { panic('expected the confirmation dialog') }
			assert (dialog.get_default_button() or { panic('expected a default button') }).text() == ' Yes '
			assert (app.focused_ctl() or { panic('expected a focused button') }).text() == ' No '
			if accept { app.dispatch(Event{key: int(Key.tab)}) }
			app.dispatch(Event{key: int(Key.enter)})
		})
		assert app.confirm_for(owner, 'Confirm', 'Continue?') == accept
		assert app.window_list() == [owner]
	}
}

fn test_folder_picker_browses_directories_and_rejects_files() ! {
	root := os.abs_path(util.temp_dir(pattern: 'vtk-pick-folder-')!)
	defer { os.rmdir_all(root) or {} }
	subdir := os.join_path(root, 'photos')
	file := os.join_path(root, 'photo.jpg')
	os.mkdir(subdir)!
	os.write_file(file, '')!
	mut app := new_app()
	defer { app.fini() }
	mut pick := app.new_file_picker('Choose folder', root, '', false, [], folders_only: true)
	app.redraw()
	assert pick.list.children().map(it.text()) == ['..', 'photos']
	pick.field.set_text(file)
	file_accept(mut pick.field, mut app)
	assert pick.result == '' && !pick.window.is_closed()
	file_pick_click(mut app, pick.list, 1)
	assert pick.field.text() == subdir
	file_pick_click(mut app, pick.list, 1)
	assert pick.directory == subdir && pick.result == ''
	mut choose := pick.window.children()[0].children().last().children()[0]
	choose.fire()
	assert pick.result == subdir
}

fn test_file_picker_opens_row_that_is_already_selected() {
	directory := os.join_path(os.temp_dir(), 'vtk-file-picker-${os.getpid()}')
	os.mkdir_all(os.join_path(directory, 'sub')) or { panic(err) }
	os.write_file(os.join_path(directory, 'file.txt'), '') or { panic(err) }
	defer {
		os.rmdir_all(directory) or {}
	}
	mut app := new_app()
	app.desktop = false
	mut body := box(true)
	mut pick := &FilePicker{
		window: app.window('Open', 60, 18)
		field:  entry(directory, 0)
		list:   tree()
	}
	pick.field.set_context(pick)
	pick.field.submit = file_accept
	pick.list.set_context(pick)
	pick.list.changed = file_select
	pick.list.submit = file_accept
	pick.list.mousefn = file_list_click
	body.add(mut pick.field)
	body.add(mut pick.list)
	pick.window.add(mut body)
	pick.fill(directory) or { panic(err) }
	app.redraw()
	rows := pick.list.tree_rows()
	assert rows.len == 3 && rows[1].node.text() == 'file.txt' && rows[2].node.text() == 'sub'
	// The first click selects, the second one enters the folder.
	file_pick_click(mut app, pick.list, 2)
	assert (pick.list.selected_node or { panic('expected selected node') }).text() == 'sub'
	assert pick.directory == os.abs_path(directory)
	file_pick_click(mut app, pick.list, 2)
	assert pick.directory == os.join_path(os.abs_path(directory), 'sub')
	// Back to the parent, then accept a file.
	file_pick_click(mut app, pick.list, 0)
	assert pick.directory == os.abs_path(directory)
	file_pick_click(mut app, pick.list, 1)
	assert (pick.list.selected_node or { panic('expected selected node') }).text() == 'file.txt'
	assert pick.result == '' && !pick.window.closed
	file_pick_click(mut app, pick.list, 1)
	assert pick.result == os.join_path(os.abs_path(directory), 'file.txt')
	assert pick.window.closed
}

fn test_file_favorites_config_defaults_order_and_empty_section() ! {
	root := util.temp_dir(pattern: 'vtk-favorites-config-')!
	defer { os.rmdir_all(root) or {} }
	config := os.join_path(root, '.vtk-files.ini')
	assert load_file_favorites(config)!.map(it.name) == ['Home', 'Root', 'Desktop', 'Documents',
		'Downloads', 'Pictures']
	os.write_file(config, '[preferences]\nview = list\n\n[favorites]\n# My folders\nWork = ~/Work\nHome = ~\n\n[other]\na = b\n')!
	favorites := load_file_favorites(config)!
	assert favorites.map(it.name) == ['Work', 'Home']
	assert favorites[0].expanded_path() == os.join_path(os.home_dir(), 'Work')
	custom := [FileFavorite{'Archive', os.join_path(root, 'café = projects ')}]
	save_file_favorites(config, custom)!
	assert load_file_favorites(config)! == custom
	text := os.read_file(config)!
	assert text.contains('[preferences]\nview = list\n')
	assert text.contains('# My folders\n')
	assert text.contains('[other]\na = b\n')
	save_file_favorites(config, [])!
	assert load_file_favorites(config)!.len == 0
}

fn test_open_picker_filters_extensions_and_keeps_folders_visible() ! {
	root := os.abs_path(util.temp_dir(pattern: 'vtk-file-types-')!)
	defer { os.rmdir_all(root) or {} }
	subdir := os.join_path(root, 'subfolder')
	os.mkdir(subdir)!
	for name in ['notes.TXT', 'backup.tar.GZ', 'music.MP3', 'notes.txt.old'] {
		os.write_file(os.join_path(root, name), '')!
	}
	os.write_file(os.join_path(subdir, 'other.txt'), '')!
	os.write_file(os.join_path(subdir, 'other.mp3'), '')!

	mut app := new_app()
	defer { app.fini() }
	app.dispatch(Event{kind: .resize, width: 42, height: 18})
	mut pick := app.new_file_picker('Open file', root, '', false, [], filters: [
		FileFilter{label: 'Documents', extensions: ['txt', '.tar.gz']},
		FileFilter{label: 'Audio', extensions: ['*.mp3']},
	])
	app.redraw()
	assert app.snapshot().contains('Documents')
	assert pick.list.children().map(it.text()) == ['..', 'backup.tar.GZ', 'notes.TXT', 'subfolder']
	file_pick_click(mut app, pick.list, 2)
	assert pick.field.text() == os.join_path(root, 'notes.TXT')

	mut types := pick.window.children()[0].children()[2].children()[1]
	app.set_focus(types)
	app.dispatch(Event{key: int(Key.enter)})
	app.dispatch(Event{key: int(Key.down)})
	app.dispatch(Event{key: int(Key.enter)})
	assert types.get_value() == 1
	assert pick.field.text() == root
	assert pick.list.children().map(it.text()) == ['..', 'music.MP3', 'subfolder']

	app.redraw()
	file_pick_click(mut app, pick.list, 2)
	file_pick_click(mut app, pick.list, 2)
	assert pick.directory == subdir
	assert pick.list.children().map(it.text()) == ['..', 'other.mp3']
	app.redraw()
	file_pick_click(mut app, pick.list, 1)
	types.set_value(2)
	assert pick.list.children().map(it.text()) == ['..', 'other.mp3', 'other.txt']
	assert (pick.list.tree_selection() or { panic('missing selected file') }).text() == 'other.mp3'
	assert pick.field.text() == os.join_path(subdir, 'other.mp3')

	typed := os.join_path(subdir, 'other.txt')
	pick.field.set_text(typed)
	types.set_value(1)
	assert pick.field.text() == typed
	app.set_focus(pick.field)
	app.dispatch(Event{key: int(Key.enter)})
	assert pick.result == typed
}

fn test_open_and_save_picker_navigate_favorites() ! {
	root := os.abs_path(util.temp_dir(pattern: 'vtk-favorites-picker-')!)
	defer { os.rmdir_all(root) or {} }
	destination := os.join_path(root, 'Favorite folder')
	os.mkdir(destination)!
	file := os.join_path(destination, 'existing.txt')
	os.write_file(file, '')!
	config := os.join_path(root, '.vtk-files.ini')
	save_file_favorites(config, [FileFavorite{'Project', destination}])!
	favorites := load_file_favorites(config)!

	mut app := new_app()
	defer { app.fini() }
	app.dispatch(Event{kind: .resize, width: 42, height: 18})
	mut open := app.new_file_picker('Open file', root, '', false, favorites)
	app.redraw()
	assert app.snapshot().contains('Favorites')
	assert app.snapshot().contains('Project')
	assert !app.snapshot().contains('File type')
	mut sidebar := open.window.kids[0].kids[1].kids[0].kids[0]
	assert sidebar.rect().x < open.list.rect().x
	app.set_focus(sidebar)
	app.dispatch(Event{kind: .key, key: int(Key.enter)})
	assert open.directory == destination
	assert !open.window.closed
	file_pick_click(mut app, open.list, 1)
	file_pick_click(mut app, open.list, 1)
	assert open.result == file

	mut save := app.new_file_picker('Save file', root, os.join_path(root, 'draft.txt '), true,
		favorites)
	app.redraw()
	sidebar = save.window.kids[0].kids[1].kids[0].kids[0]
	file_pick_click(mut app, sidebar, 0)
	assert save.directory == destination
	path := os.join_path(destination, 'draft.txt ')
	assert save.field.text() == path
	app.set_focus(save.field)
	app.dispatch(Event{kind: .key, key: int(Key.enter)})
	assert save.result == path
	assert save.window.closed
	assert !os.exists(path)
}

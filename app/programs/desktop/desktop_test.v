module desktop

import io.util
import os
import vtk
import vtk.app.programs.common
import vtk.app.programs.start

fn contains_terminal(control &vtk.Ctl) bool {
	if control.kind == .terminal { return true }
	return control.children().any(contains_terminal(it))
}

fn configure_bundled_test_programs(mut app vtk.App) ! {
	directory := util.temp_dir(pattern: 'vtk-bundled-')!
	defer { os.rmdir_all(directory) or {} }
	catalog := start.load(os.join_path(directory, 'desktop.ini'), os.join_path(directory, 'menu.ini'), '')
	configure_programs(mut app, catalog, none)
}

fn test_spreadsheet_launched_from_desktop_dispatches_grid_and_menu_actions() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
	configure_bundled_test_programs(mut app)!
	app.app_menu(0, 39)
	for _ in 0 .. 2 { app.dispatch(vtk.Event{key: int(vtk.Key.right)}) }
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	sheets := app.top_window() or { panic('missing Sheets window') }
	mut grid := app.focused_ctl() or { panic('missing sheet grid') }
	assert grid.kind == .table && grid.table_select(1, 1, 1, 1)
	app.dispatch(vtk.Event{kind: .paste, text: '2\n1'})
	data_menu := sheets.children().filter(it.kind == .menu && it.text() == 'Data')[0]
	mut sort := data_menu.children().filter(it.text() == 'Sort ascending')[0]
	sort.fire()
	assert grid.table_row_at(0) == 0 && grid.table_row_at(1) == 2
}

fn test_slides_launched_from_desktop_dispatches_toolbar_and_menu_actions() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
	configure_bundled_test_programs(mut app)!
	app.app_menu(0, 39)
	for _ in 0 .. 2 { app.dispatch(vtk.Event{key: int(vtk.Key.right)}) }
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	slides := app.top_window() or { panic('missing Slides window') }
	preview := app.focused_ctl() or { panic('missing slide preview') }
	assert preview.kind == .canvas
	app.redraw()
	slides_body := slides.children().filter(it.kind == .box)[0]
	source := slides_body.children()[0].children().filter(it.text() == 'Source')[0].rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: source.x, y: source.y})
	editor := app.focused_ctl() or { panic('missing slide editor') }
	assert editor.kind == .markdown && editor.markdown_mode() == .source
	notes := slides_body.children()[1].children()[1].children().filter(it.kind == .multiline)[0]
	notes_hidden := notes.hidden
	notes_button := slides_body.children()[0].children().filter(it.text() == 'Notes')[0].rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: notes_button.x, y: notes_button.y})
	assert notes.hidden != notes_hidden
	file_menu := slides.children().filter(it.kind == .menu && it.text() == 'File')[0]
	mut present := file_menu.children().filter(it.text() == 'Present')[0]
	present.fire()
	assert app.window_list().len == 2
}

fn test_program_windows_open_and_quit_on_shared_desktop() ! {
	mut app := vtk.new_app()
	app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
	app.start_programs = true
	configure_bundled_test_programs(mut app)!
	mut keeper := app.window('Other window', 20, 8)
	for category, titles in [
		['VTK Slides', 'VTK Sheets', 'VTK Word'],
		['Paint', 'Pictures'],
		['VTK Calc', 'VTK Clock', 'Files'],
		[]string{}, // Network apps have their own launch test.
		['Minesweeper'],
		['VTK Music'],
	] {
		for index, title in titles {
			app.app_menu(0, 39)
			app.dispatch(vtk.Event{key: int(vtk.Key.right)})
			for _ in 0 .. category { app.dispatch(vtk.Event{key: int(vtk.Key.down)}) }
			app.dispatch(vtk.Event{key: int(vtk.Key.right)})
			for _ in 0 .. index { app.dispatch(vtk.Event{key: int(vtk.Key.down)}) }
			app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
			mut window := app.window_list().last()
			assert window != keeper
			assert window.text().contains(title)
			assert !contains_terminal(window)
			app.redraw()
			app.dispatch(vtk.Event{key: int(`q`), ctrl: true})
			assert window.is_closed()
			assert !keeper.is_closed()
		}
	}
	app.fini()
}

fn test_network_programs_open_gemini_and_irc() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
	configure_bundled_test_programs(mut app)!
	for index, title in ['Gemini', 'IRC'] {
		app.app_menu(0, 39)
		app.dispatch(vtk.Event{key: int(vtk.Key.right)})
		for _ in 0 .. 3 { app.dispatch(vtk.Event{key: int(vtk.Key.down)}) }
		app.dispatch(vtk.Event{key: int(vtk.Key.right)})
		app.redraw()
		assert app.snapshot().contains('Network')
		assert app.snapshot().contains('Gemini')
		assert app.snapshot().contains('IRC')
		for _ in 0 .. index { app.dispatch(vtk.Event{key: int(vtk.Key.down)}) }
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
		mut window := app.top_window() or { panic('missing ${title} window') }
		assert window.text() == title
		assert !contains_terminal(window)
		if title == 'IRC' {
			app.after(0, fn [window] (mut app vtk.App) {
				dialog := app.top_window() or { panic('missing IRC close dialog') }
				assert dialog.get_modal_owner() == ?&vtk.Ctl(window)
				assert dialog.children()[0].children()[0].text() == 'Close the IRC window?'
				mut yes := dialog.get_default_button() or { panic('missing confirmation button') }
				yes.fire()
			})
		}
		assert app.close(mut window)
	}
}

fn test_clock_reuses_existing_window_even_when_renamed() {
	mut app := vtk.new_app()
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	other := app.window('VTK Clock', 20, 8)
	click := vtk.Event{kind: .mouse, button: .left}
	clock_clicked(click, mut app)
	mut clock_window := app.window_list().last()
	assert clock_window != other
	clock_window.set_text('Renamed clock')
	mut cover := app.window('Cover', 20, 8)
	clock_clicked(click, mut app)
	assert app.window_list().len == 3
	assert app.window_list().last() == clock_window
	assert app.close(mut clock_window)
	clock_clicked(click, mut app)
	assert app.window_list().len == 4
	new_clock := app.window_list().last()
	assert new_clock != other && new_clock != cover && new_clock != clock_window
	assert !new_clock.is_closed()
	app.fini()
}

fn test_launch_request_opens_relative_file_on_the_existing_desktop() ! {
	directory := util.temp_dir(pattern: 'vtk-launch-')!
	defer { os.rmdir_all(directory) or {} }
	os.write_file(os.join_path(directory, 'client file.md'), 'Opened from another directory')!
	mut app := vtk.new_app()
	defer { app.fini() }
	keeper := app.window('Already open', 20, 8)
	launch_request(mut app, common.LaunchRequest{
		program: 'word'
		args: ['client file.md']
		directory: directory
	})
	window := app.top_window() or { panic('missing Word window') }
	assert app.window_list().len == 2
	assert window.text().contains('client file.md')
	assert !keeper.is_closed()
	app.redraw()
	assert app.snapshot().contains('Opened from another directory')
}

fn test_run_opens_bundled_word_in_the_desktop() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	configure_bundled_test_programs(mut app)!
	run := app.run_command or { panic('missing Run callback') }
	assert run(['vtk-word'], mut app)
	window := app.top_window() or { panic('missing Word window') }
	assert window.text().contains('VTK Word')
	assert !contains_terminal(window)
}

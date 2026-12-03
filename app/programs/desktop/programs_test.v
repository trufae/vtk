module desktop

import io.util
import os
import vtk
import vtk.app.programs.start

fn test_desktop_ini_replaces_default_program_entries() ! {
	directory := util.temp_dir(pattern: 'vtk-programs-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, '.vtk-desktop.ini')
	os.write_file(path, '[programs]\nPocket Calculator = vtk-calc')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	configure_programs(mut app, start.load(path, os.join_path(directory, '.vtk-menu.ini'), ''), none)
	app.app_menu(0, 31)
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	app.redraw()
	assert app.snapshot().contains('Pocket Calculator')
	assert !app.snapshot().contains('Slides')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert (app.top_window() or { panic('missing calculator') }).text == 'VTK Calc'
}

fn test_configured_plugin_receives_path_arguments_and_directory() ! {
	directory := util.temp_dir(pattern: 'vtk-programs-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, '.vtk-desktop.ini')
	os.write_file(path, '[programs]\nExternal = @plugin "editor plugin" "my file"')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	before := app.window_list().len
	launcher := fn [mut app] (library string, args []string, cwd string) ! {
		assert library == 'editor plugin'
		assert args == ['my file']
		assert cwd == os.getwd()
		app.window('External editor', 24, 8)
	}
	configure_programs(mut app, start.load(path, os.join_path(directory, '.vtk-menu.ini'), ''), launcher)
	app.app_menu(0, 31)
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert app.window_list().len == before + 1
	assert (app.top_window() or { panic('missing plugin window') }).text == 'External editor'
}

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
	assert (app.top_window() or { panic('missing calculator') }).text() == 'VTK Calc'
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
	assert (app.top_window() or { panic('missing plugin window') }).text() == 'External editor'
}

fn test_discovered_executable_opens_its_plugin_in_the_desktop() ! {
	directory := util.temp_dir(pattern: 'vtk-plugin-')!
	defer { os.rmdir_all(directory) or {} }
	executable := os.join_path(directory, if os.user_os() == 'windows' { 'vtk-canvas.exe' } else { 'vtk-canvas' })
	library := executable + start.plugin_suffix
	os.write_file(executable, '')!
	os.write_file(library, '')!
	$if !windows {
		os.chmod(executable, 0o700)!
		os.chmod(library, 0o700)!
	}
	catalog := start.load(os.join_path(directory, 'desktop.ini'), os.join_path(directory, 'menu.ini'),
		directory)
	external := catalog.programs.filter(it.bundled == '')
	assert external.len == 1
	assert external[0].command == [executable]

	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	launcher := fn [mut app, library] (path string, args []string, cwd string) ! {
		assert path == library
		assert cwd == os.getwd()
		app.window(if args.len == 0 { 'Canvas editor' } else { args[0] }, 24, 8)
	}
	configure_programs(mut app, catalog, launcher)
	app.app_menu(0, 31)
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	for _ in 0 .. 6 { app.dispatch(vtk.Event{ key: int(vtk.Key.down) }) }
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert (app.top_window() or { panic('missing native window') }).text() == 'Canvas editor'

	run := app.run_command or { panic('missing Run callback') }
	assert run([executable, 'File with spaces'], mut app)
	assert (app.top_window() or { panic('missing native window') }).text() == 'File with spaces'
	assert !run([executable + '.missing'], mut app)
	assert !open_plugin(mut app, none, [executable])
}

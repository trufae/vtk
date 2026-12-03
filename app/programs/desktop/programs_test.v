module desktop

import io.util
import os
import vtk

fn test_programs_section_preserves_order_and_literal_arguments() {
	assert parse_programs('[other]\nWord = vtk-word') == none
	assert (parse_programs('[programs]\n# Empty') or { panic('missing section') }).len == 0
	programs := parse_programs('[programs]\nMy Word = vtk-word "notes and plans.md"\nBroken = "unterminated\nFiles = vtk-files --icons\n[other]\nClock = vtk-clock') or {
		panic('missing section')
	}
	assert programs.len == 2
	assert programs[0] == DesktopProgram{'My Word', ['vtk-word', 'notes and plans.md']}
	assert programs[1] == DesktopProgram{'Files', ['vtk-files', '--icons']}
}

fn test_desktop_ini_replaces_default_program_entries() ! {
	directory := util.temp_dir(pattern: 'vtk-programs-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, '.vtk-desktop.ini')
	os.write_file(path, '[programs]\nPocket Calculator = vtk-calc')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.start_programs = true
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	configure_programs(mut app, path, none)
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
	configure_programs(mut app, path, launcher)
	app.app_menu(0, 31)
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert app.window_list().len == before + 1
	assert (app.top_window() or { panic('missing plugin window') }).text == 'External editor'
}

fn test_discovered_programs_use_path_order_without_duplicates() ! {
	directory := util.temp_dir(pattern: 'vtk-path-')!
	defer { os.rmdir_all(directory) or {} }
	first := os.join_path(directory, 'first')
	second := os.join_path(directory, 'second')
	os.mkdir(first)!
	os.mkdir(second)!
	extension := if os.user_os() == 'windows' { '.exe' } else { '' }
	for executable in ['vtk3d', 'vtk-example-tool', 'vtk-zed', 'vtk-desktop', 'vtkdesktop', 'vtk-word', 'vtkword', 'vtk', 'vtk-', 'vtk--', 'other'] {
		path := os.join_path(first, executable + extension)
		os.write_file(path, '')!
		$if !windows {
			os.chmod(path, 0o700)!
		}
	}
	duplicate := os.join_path(second, 'vtk-example-tool' + extension)
	os.write_file(duplicate, '')!
	$if !windows {
		os.chmod(duplicate, 0o700)!
		os.write_file(os.join_path(first, 'vtk-not-executable'), '')!
	}
	alternate := os.join_path(second, 'vtk-3d' + extension)
	os.write_file(alternate, '')!
	$if !windows {
		os.chmod(alternate, 0o700)!
	}
	os.mkdir(os.join_path(first, 'vtk-directory' + extension))!
	programs := discover_programs([first, second].join(os.path_delimiter))
	assert programs.len == 3
	assert programs[0] == DesktopProgram{'3d', [os.join_path(first, 'vtk3d' + extension)]}
	assert programs[1] == DesktopProgram{'Example Tool', [os.join_path(first,
		'vtk-example-tool' + extension)]}
	assert programs[2].title == 'Zed'
}

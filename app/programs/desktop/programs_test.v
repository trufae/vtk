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
	configure_programs(mut app, path)
	app.app_menu(0, 31)
	app.dispatch(vtk.Event{ key: int(vtk.Key.right) })
	app.redraw()
	assert app.snapshot().contains('Pocket Calculator')
	assert !app.snapshot().contains('Slides')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert (app.top_window() or { panic('missing calculator') }).text == 'VTK Calc'
}

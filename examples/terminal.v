module main

import os
import vtk

fn main() {
	vtk.run_program(os.args[1..], vtk.terminal_info, run_terminal)
}

fn run_terminal(command []string) {
	fullscreen := command.len > 0 && command[0] == '--fullscreen'
	args := command[int(fullscreen)..]
	mut app := vtk.new_app()
	app.init() or {
		eprintln(err)
		return
	}
	defer { app.fini() }
	mut window := app.terminal_window(
		directory: if args.len > 0 { args[0] } else { '' }
		title: if args.len > 1 { args[1] } else { vtk.terminal_info.name }
	) or {
		eprintln(err)
		return
	}
	if fullscreen { app.set_fullscreen(mut window, true) }
	app.run() or { eprintln(err) }
}

module main

import os
import vtk

fn main() {
	fullscreen := os.args.len > 1 && os.args[1] == '--fullscreen'
	args := os.args[1 + int(fullscreen)..]
	mut app := vtk.new_app()
	app.init() or {
		eprintln(err)
		return
	}
	defer { app.fini() }
	mut window := app.terminal_window(
		directory: if args.len > 0 { args[0] } else { '' }
		title: if args.len > 1 { args[1] } else { 'Terminal' }
	) or {
		eprintln(err)
		return
	}
	if fullscreen { app.set_fullscreen(mut window, true) }
	app.run() or { eprintln(err) }
}

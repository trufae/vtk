// VTK Desktop: a small Start menu shell for the bundled applications.
module main

import os
import vtk
import vtk.app.programs.desktop

fn main() {
	vtk.run_program(os.args[1..], desktop.app_info, fn (_ []string) {
		mut app := vtk.new_app()
		desktop.run(mut app)
	})
}

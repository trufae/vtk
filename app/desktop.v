// VTK Desktop: a small Start menu shell for the bundled applications.
module main

import os
import vtk
import vtk.app.programs.desktop
import vtk.app.programs.start

fn main() {
	vtk.run_program(os.args[1..], start.desktop_info, fn (_ []string) {
		mut app := vtk.new_app()
		desktop.run(mut app)
	})
}

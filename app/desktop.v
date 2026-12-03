// VTK Desktop: a small Start menu shell for the bundled applications.
module main

import vtk
import vtk.app.programs.desktop

fn main() {
	mut app := vtk.new_app()
	desktop.run(mut app)
}

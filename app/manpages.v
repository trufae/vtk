module main

import os
import vtk
import vtk.app.programs.manpages

fn main() {
	vtk.run_program(os.args[1..], manpages.app_info, manpages.run_args)
}

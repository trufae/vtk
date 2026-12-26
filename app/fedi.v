module main

import os
import vtk
import vtk.app.fedi

fn main() {
	vtk.run_program(os.args[1..], fedi.app_info, fedi.run_args)
}

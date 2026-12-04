module main

import os
import vtk
import vtk.app.programs.calc

fn main() {
	vtk.run_program(os.args[1..], calc.app_info, calc.run_args)
}

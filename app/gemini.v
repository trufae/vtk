module main

import os
import vtk
import vtk.app.programs.gemini

fn main() {
	vtk.run_program(os.args[1..], gemini.app_info, gemini.run_args)
}

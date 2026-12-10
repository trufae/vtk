module main

import os
import vtk
import vtk.app.programs.minesweeper

fn main() {
	vtk.run_program(os.args[1..], minesweeper.app_info, minesweeper.run_args)
}

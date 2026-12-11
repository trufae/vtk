module main

import os
import vtk
import vtk.app.programs.music

fn main() {
	vtk.run_program(os.args[1..], music.app_info, music.run_args)
}

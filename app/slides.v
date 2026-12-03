module main

import os
import vtk
import vtk.app.programs.slides

fn main() { vtk.run_program(os.args[1..], slides.app_info, slides.run_args) }

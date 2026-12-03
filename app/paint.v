module main

import os
import vtk
import vtk.app.programs.paint

fn main() { vtk.run_program(os.args[1..], paint.app_info, paint.run_args) }

module main

import os
import vtk
import vtk.app.programs.pics

fn main() { vtk.run_program(os.args[1..], pics.app_info, pics.run_args) }

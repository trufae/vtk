module main

import os
import vtk
import vtk.app.programs.files

fn main() { vtk.run_program(os.args[1..], files.app_info, files.run_args) }

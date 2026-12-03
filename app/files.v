module main

import os
import vtk
import vtk.app.programs.files
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['files'], files.run_args) }

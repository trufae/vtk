module main

import os
import vtk
import vtk.app.programs.word

fn main() { vtk.run_program(os.args[1..], word.app_info, word.run_args) }

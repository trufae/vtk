module main

import os
import vtk
import vtk.app.spread

fn main() { vtk.run_program(os.args[1..], spread.app_info, spread.run_args) }

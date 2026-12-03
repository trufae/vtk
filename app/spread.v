module main

import os
import vtk
import vtk.app.spread
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['spreadsheet'], spread.run_args) }

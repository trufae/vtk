module main

import os
import vtk
import vtk.app.programs.clock
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['clock'], clock.run_args) }

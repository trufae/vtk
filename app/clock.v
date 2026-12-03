module main

import os
import vtk
import vtk.app.programs.clock

fn main() { vtk.run_program(os.args[1..], clock.app_info, clock.run_args) }

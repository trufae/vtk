module main

import os
import vtk
import vtk.app.programs.calc
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['calc'], calc.run_args) }

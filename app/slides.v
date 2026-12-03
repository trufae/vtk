module main

import os
import vtk
import vtk.app.programs.slides
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['slides'], slides.run_args) }

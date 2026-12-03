module main

import os
import vtk
import vtk.app.programs.word
import vtk.app.programs.start

fn main() { vtk.run_program(os.args[1..], start.apps['word'], word.run_args) }

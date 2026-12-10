module main

import os
import vtk
import vtk.app.irc

fn main() {
	vtk.run_program(os.args[1..], irc.app_info, irc.run_args)
}

module main

import os
import vtk
import vtk.app.programs.start

const app_info = vtk.AppInfo{
	name:        'VTK Menu'
	version:     vtk.version
	icon:        '≡'
	description: 'List the applications in the VTK Start menu'
}

fn main() {
	vtk.run_program(os.args[1..], app_info, fn (_ []string) {
		catalog := start.load_home()
		mut section := ''
		for program in catalog.programs {
			label := if catalog.custom { 'Programs' } else { program.info.category_label() }
			if label != section {
				section = label
				println('[${section}]')
			}
			println(program.info.name)
		}
	})
}

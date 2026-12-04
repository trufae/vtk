module main

import vtk

fn main() {
	mut control := vtk.markdown('Document')
	control.caption = 'Caption'
	control.value = 10
	control.md_mode = .read
}

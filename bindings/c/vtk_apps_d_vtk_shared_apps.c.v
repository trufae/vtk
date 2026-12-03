module vtk_c

import vtk
import vtk.app.programs.calc
import vtk.app.programs.clock
import vtk.app.programs.desktop
import vtk.app.programs.files
import vtk.app.programs.paint
import vtk.app.programs.slides
import vtk.app.programs.start
import vtk.app.programs.word
import vtk.app.spread

$if windows {
	type ProgramArgument = u16
} $else {
	type ProgramArgument = char
}

@[export: 'vtk_program_main']
fn program_main(program &char, argc i32, argv &&ProgramArgument) i32 {
	mut args := []string{cap: int(argc)}
	for i in 0 .. argc {
		arg := unsafe { argv[i] }
		$if windows {
			args << unsafe { string_from_wide(&u16(arg)) }
		} $else {
			args << copy_c_string(&char(arg))
		}
	}
	id := copy_c_string(program)
	info := if id == 'desktop' { start.desktop_info } else { start.apps[id] or { return 1 } }
	vtk.run_program(args, info, fn [id] (args []string) {
		launch_program(id, args)
	})
	return 0
}

fn launch_program(id string, args []string) {
	match id {
		'calc' { calc.run_args(args) }
		'clock' { clock.run_args(args) }
		'desktop' {
			mut handle := &CApp{ app: vtk.new_app(), borrowed: true }
			c_apps[uint(handle)] = handle
			defer { c_apps.delete(uint(handle)) }
			desktop.run(mut handle.app, plugin: fn [handle] (path string, args []string, directory string) ! {
				launch_plugin(handle, path, args, directory)!
			})
		}
		'files' { files.run_args(args) }
		'paint' { paint.run_args(args) }
		'slides' { slides.run_args(args) }
		'spreadsheet' { spread.run_args(args) }
		'word' { word.run_args(args) }
		else {}
	}
}

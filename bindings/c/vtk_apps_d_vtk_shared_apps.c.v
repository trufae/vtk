module vtk_c

import vtk.app.programs.calc
import vtk.app.programs.clock
import vtk.app.programs.desktop
import vtk.app.programs.files
import vtk.app.programs.paint
import vtk.app.programs.slides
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
	match copy_c_string(program) {
		'calc' { calc.run() }
		'clock' { clock.run() }
		'desktop' { desktop.run() }
		'files' { files.run_args(args) }
		'paint' { paint.run_args(args) }
		'slides' { slides.run_args(args) }
		'spreadsheet' { spread.run_args(args) }
		'word' { word.run_args(args) }
		else { return 1 }
	}
	return 0
}

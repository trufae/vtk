module vtk_c

import vtk
import vtk.app.programs.desktop

$if windows {
	type ProgramArgument = u16
} $else {
	type ProgramArgument = char
}

@[export: 'vtk_desktop_main']
fn desktop_main(argc i32, argv &&ProgramArgument) i32 {
	mut args := []string{cap: int(argc)}
	for i in 0 .. argc {
		arg := unsafe { argv[i] }
		$if windows {
			args << unsafe { string_from_wide(&u16(arg)) }
		} $else {
			args << copy_c_string(&char(arg))
		}
	}
	vtk.run_program(args, desktop.app_info, fn (_ []string) {
		mut handle := &CApp{ app: vtk.new_app(), borrowed: true }
		c_apps[uint(handle)] = handle
		defer { c_apps.delete(uint(handle)) }
		desktop.run(mut handle.app, plugin: fn [handle] (path string, args []string, directory string) ! {
			launch_plugin(handle, path, args, directory)!
		})
	})
	return 0
}

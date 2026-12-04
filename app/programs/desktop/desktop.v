module desktop

import vtk
import vtk.app.programs.calc
import vtk.app.programs.clock
import vtk.app.programs.common
import vtk.app.programs.files
import vtk.app.programs.paint
import vtk.app.programs.slides
import vtk.app.programs.start
import vtk.app.programs.word
import vtk.app.spread

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'VTK Desktop'
	icon:        '▣'
	description: 'Start the VTK desktop'
	author:      'pancake'
}

fn clock_clicked(event vtk.Event, mut app vtk.App) {
	if event.button == .left {
		clock.open_or_raise(mut app)
	}
}

pub type PluginLauncher = fn (string, []string, string) !

@[params]
pub struct RunOptions {
pub:
	plugin ?PluginLauncher
}

pub fn run(mut app vtk.App, options RunOptions) {
	if common.forward_launch('desktop', []) { return }
	mut session := common.start_desktop_session() or {
		eprintln(err)
		return
	}
	defer { session.close() }
	app.start_programs = true
	app.desktop_info = app_info
	app.keep_running_without_windows = true
	app.ctrl_c = .copy
	app.native_clipboard = true
	common.run(mut app, fn [session, options] (mut app vtk.App) {
		configure_programs(mut app, start.load_home(), options.plugin)
		app.notify('Click Start or press Ctrl+0 to begin', 5000)
		app.every(100, fn [session] (mut app vtk.App) {
			for request in session.requests() {
				launch_request(mut app, request)
			}
		})
	})
}

fn launch_request(mut app vtk.App, request common.LaunchRequest) {
	match request.program {
		'calc' { calc.launch(mut app) }
		'clock' { clock.open_or_raise(mut app) }
		'files' { files.launch_request(mut app, request) }
		'paint' {
			if request.args.len > 0 {
				paint.open_file(mut app, request.resolve(request.args[0]))
			} else {
				paint.launch(mut app)
			}
		}
		'slides' { slides.open_file(mut app, request.first_path() or { '' }) }
		'spreadsheet' { spread.launch_request(mut app, request) }
		'word' { word.open_file(mut app, request.resolve(request.args[0] or { '' })) }
		'desktop' {}
		else { app.notify('Unknown VTK program: ${request.program}', 3000) }
	}
}

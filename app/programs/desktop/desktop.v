module desktop

import vtk
import vtk.app.programs.calc
import vtk.app.programs.clock
import vtk.app.programs.common
import vtk.app.programs.files
import vtk.app.programs.paint
import vtk.app.programs.slides
import vtk.app.programs.word
import vtk.app.spread

fn clock_clicked(event vtk.Event, mut app vtk.App) {
	if event.button == .left {
		clock.open_or_raise(mut app)
	}
}

pub fn register(mut app vtk.App) {
	app.clock_clicked = clock_clicked
	app.register('Word', word.launch)
	app.register('Slides', slides.launch)
	app.register('Spread', spread.launch)
	app.register('Paint', paint.launch)
	app.register('Calc', calc.launch)
	app.register('Clock', clock.open_or_raise)
	app.register('Files', files.launch)
}

pub fn run() {
	if common.forward_launch('desktop', []) { return }
	mut session := common.start_desktop_session() or {
		eprintln(err)
		return
	}
	defer { session.close() }
	mut app := vtk.new_app()
	app.start_programs = true
	app.ctrl_c = .copy
	app.native_clipboard = true
	common.run(mut app, fn [session] (mut app vtk.App) {
		register(mut app)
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

module desktop

import vtk
import vtk.app.fedi
import vtk.app.irc
import vtk.app.programs.calc
import vtk.app.programs.clock
import vtk.app.programs.common
import vtk.app.programs.files
import vtk.app.programs.gemini
import vtk.app.programs.manpages
import vtk.app.programs.minesweeper
import vtk.app.programs.music
import vtk.app.programs.paint
import vtk.app.programs.pics
import vtk.app.programs.slides
import vtk.app.programs.word
import vtk.app.spread

pub fn launch_request(mut app vtk.App, request common.LaunchRequest) {
	match request.program {
		'calc' { calc.launch(mut app) }
		'clock' { clock.open_or_raise(mut app) }
		'fedi' { fedi.launch(mut app, request.args) }
		'files' { files.launch_request(mut app, request) }
		'gemini' { gemini.launch(mut app, request.args) }
		'irc' { irc.launch(mut app, request.args) }
		'manpages' { manpages.launch(mut app, request.args) }
		'minesweeper' { minesweeper.launch(mut app) }
		'music' { music.launch_request(mut app, request) }
		'paint' {
			if request.args.len > 0 {
				paint.open_file(mut app, request.resolve(request.args[0]))
			} else {
				paint.launch(mut app)
			}
		}
		'pics' { pics.open_file(mut app, request.first_path() or { '' }, files.refresh_folders) }
		'slides' { slides.open_file(mut app, request.first_path() or { '' }) }
		'spreadsheet' { spread.launch_request(mut app, request) }
		'word' { word.open_file(mut app, request.resolve(request.args[0] or { '' })) }
		'desktop' {}
		else { app.notify('Unknown VTK program: ${request.program}', 3000) }
	}
}

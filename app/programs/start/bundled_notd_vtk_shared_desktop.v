module start

import os
import vtk.app.fedi
import vtk.app.irc
import vtk.app.programs.calc
import vtk.app.programs.clock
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

pub const apps = {
	'calc':        calc.app_info
	'clock':       clock.app_info
	'fedi':        fedi.app_info
	'files':       files.app_info
	'gemini':      gemini.app_info
	'irc':         irc.app_info
	'manpages':    manpages.app_info
	'minesweeper': minesweeper.app_info
	'music':       music.app_info
	'paint':       paint.app_info
	'pics':        pics.app_info
	'slides':      slides.app_info
	'spreadsheet': spread.app_info
	'word':        word.app_info
}

pub fn bundled_id(command string) string {
	filename := os.file_name(command)
	if filename != command && os.real_path(os.dir(command)) != os.real_path(os.dir(os.executable())) {
		return ''
	}
	id := program_id(filename)
	return if id in apps { id } else { '' }
}

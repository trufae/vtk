module desktop

import os
import vtk
import vtk.app.programs.common

struct DesktopProgram {
	title   string
	command []string
}

const bundled_programs = [
	DesktopProgram{'Word', ['vtk-word']},
	DesktopProgram{'Slides', ['vtk-slides']},
	DesktopProgram{'Spread', ['vtk-spreadsheet']},
	DesktopProgram{'Paint', ['vtk-paint']},
	DesktopProgram{'Calc', ['vtk-calc']},
	DesktopProgram{'Clock', ['vtk-clock']},
	DesktopProgram{'Files', ['vtk-files']},
]

fn parse_programs(text string) ?[]DesktopProgram {
	mut found := false
	mut programs := []DesktopProgram{}
	for line in text.split_into_lines() {
		entry := line.trim_space()
		if entry.starts_with('[') && entry.ends_with(']') {
			if found {
				break
			}
			found = entry == '[programs]'
			continue
		}
		if !found || entry.starts_with('#') || entry.starts_with(';') {
			continue
		}
		parts := entry.split_nth('=', 2)
		if parts.len != 2 || parts[0].trim_space() == '' {
			continue
		}
		command := os.split_args(parts[1]) or { continue }
		if command.len > 0 && command[0] != '' {
			programs << DesktopProgram{parts[0].trim_space(), command}
		}
	}
	return if found { programs } else { none }
}

fn configured_programs(path string) ?[]DesktopProgram {
	text := os.read_file(path) or { return none }
	return parse_programs(text)
}

fn configure_programs(mut app vtk.App, path string, plugin ?PluginLauncher) {
	if programs := configured_programs(path) {
		app.clock_clicked = clock_clicked
		for program in programs {
			register_program(mut app, program, plugin: plugin)
		}
	} else {
		register(mut app)
		for program in discover_programs(os.getenv('PATH')) {
			register_program(mut app, program)
		}
	}
}

fn discover_programs(path_list string) []DesktopProgram {
	if path_list == '' {
		return []
	}
	mut programs := []DesktopProgram{}
	mut seen := map[string]bool{}
	for path in path_list.split(os.path_delimiter) {
		directory := if path == '' { '.' } else { path }
		for filename in os.ls(directory) or { continue } {
			$if windows {
				if !filename.to_lower().ends_with('.exe') {
					continue
				}
			}
			name := program_name(filename)
			if !name.starts_with('vtk') {
				continue
			}
			id := name[3..].trim_string_left('-')
			if id == 'desktop' || seen[id] || bundled_programs.any(it.command[0] == 'vtk-${id}') {
				continue
			}
			executable := os.join_path(directory, filename)
			if !os.is_file(executable) || !os.is_executable(executable) {
				continue
			}
			title := id.replace('-', ' ').trim_space().title()
			if title == '' {
				continue
			}
			seen[id] = true
			programs << DesktopProgram{title, [os.abs_path(executable)]}
		}
	}
	programs.sort(a.title < b.title)
	return programs
}

fn program_name(filename string) string {
	$if windows {
		return filename.to_lower().trim_string_right('.exe')
	} $else {
		return filename
	}
}

fn bundled_program_id(command string) ?string {
	filename := os.file_name(command)
	if filename != command && os.real_path(os.dir(command)) != os.real_path(os.dir(os.executable())) {
		return none
	}
	name := program_name(filename)
	if bundled_programs.any(it.command[0] == name) {
		return name.trim_string_left('vtk-')
	}
	return none
}

fn register_program(mut app vtk.App, program DesktopProgram, options RunOptions) {
	app.register(program.title, fn [program, options] (mut app vtk.App) {
		if program.command[0] == '@plugin' {
			if program.command.len < 2 || program.command[1] == '' {
				app.notify('Missing plugin path for ${program.title}', 4000)
			} else if launch := options.plugin {
				launch(program.command[1], program.command[2..], os.getwd()) or {
					app.notify(err.msg(), 4000)
				}
			} else {
				app.notify('Plugins require the shared VTK Desktop build', 4000)
			}
			return
		}
		if id := bundled_program_id(program.command[0]) {
			launch_request(mut app, common.LaunchRequest{ program: id, args: program.command[1..] })
			return
		}
		app.terminal_window(title: program.title, command: program.command, keep_open: true) or {
			app.notify(err.msg(), 4000)
			return
		}
	})
}

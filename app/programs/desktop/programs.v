module desktop

import os
import vtk
import vtk.app.programs.common
import vtk.app.programs.start

fn configure_programs(mut app vtk.App, catalog start.Catalog, plugin ?PluginLauncher) {
	app.clock_clicked = clock_clicked
	app.run_command = fn [plugin] (command []string, mut app vtk.App) bool {
		return open_plugin(mut app, plugin, command)
	}
	for program in catalog.programs {
		category := if catalog.custom { '' } else { program.info.category_label() }
		register_program(mut app, program, category, plugin)
	}
}

fn register_program(mut app vtk.App, program start.Program, category string, plugin ?PluginLauncher) {
	app.register(program.info.name, fn [program, plugin] (mut app vtk.App) {
		if program.bundled != '' {
			launch_request(mut app, common.LaunchRequest{ program: program.bundled, args: program.command[1..] })
			return
		}
		if open_plugin(mut app, plugin, program.command) { return }
		app.terminal_window(title: program.info.name, command: program.command, keep_open: true) or {
			app.notify(err.msg(), 4000)
			return
		}
	},
		category:    category
		icon:        program.info.icon
		description: program.info.description
	)
}

fn open_plugin(mut app vtk.App, plugin ?PluginLauncher, command []string) bool {
	mut path := ''
	mut first_arg := 1
	if command[0] == '@plugin' {
		if command.len < 2 || command[1] == '' {
			app.notify('Missing VTK plugin path', 4000)
			return true
		}
		path, first_arg = command[1], 2
	} else {
		executable := os.find_abs_path_of_executable(command[0]) or { return false }
		if !os.is_file(executable) || !os.is_executable(executable) { return false }
		path = executable + start.plugin_suffix
		if !os.is_file(path) {
			path = os.real_path(executable) + start.plugin_suffix
			if !os.is_file(path) { return false }
		}
	}
	if launch := plugin {
		launch(path, command[first_arg..], os.getwd()) or { app.notify(err.msg(), 4000) }
	} else {
		app.notify('Plugins require the shared VTK Desktop build', 4000)
	}
	return true
}

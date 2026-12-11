module desktop

import os
import vtk
import vtk.app.programs.common
import vtk.app.programs.start

fn configure_programs(mut app vtk.App, catalog start.Catalog, plugin ?PluginLauncher) {
	$if vtk_shared_desktop ? {
		if executable := os.find_abs_path_of_executable('vtk-clock') {
			app.set_bar_widget_click('vtk.clock', fn [executable, plugin] (event vtk.Event, mut app vtk.App) {
				if event.button == .left {
					launch_command(mut app, 'VTK Clock', [executable], plugin)
				}
			})
		}
	} $else {
		app.set_bar_widget_click('vtk.clock', clock_clicked)
	}
	app.run_command = fn [plugin] (command []string, mut app vtk.App) bool {
		$if !vtk_shared_desktop ? {
			program := start.bundled_id(command[0])
			if program != '' {
				launch_request(mut app, common.LaunchRequest{ program: program, args: command[1..] })
				return true
			}
		}
		return open_plugin(mut app, plugin, command)
	}
	for program in catalog.programs {
		category := if catalog.custom { '' } else { program.info.category_label() }
		register_program(mut app, program, category, plugin)
	}
}

fn register_program(mut app vtk.App, program start.Program, category string, plugin ?PluginLauncher) {
	app.register(program.info.name, fn [program, plugin] (mut app vtk.App) {
		$if !vtk_shared_desktop ? {
			if program.bundled != '' {
				launch_request(mut app, common.LaunchRequest{ program: program.bundled, args: program.command[1..] })
				return
			}
		}
		launch_command(mut app, program.info.name, program.command, plugin)
	},
		category:    category
		icon:        program.info.icon
		icon_id:     program.id()
		icon_art:    program.info.icon_art
		description: program.info.description
	)
}

fn launch_command(mut app vtk.App, name string, command []string, plugin ?PluginLauncher) {
	if open_plugin(mut app, plugin, command) { return }
	app.terminal_window(title: name, command: command, keep_open: true) or {
		app.notify(err.msg(), 4000)
		return
	}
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
		if command[0] != '@plugin' { return false }
		app.notify('Plugins require the shared VTK Desktop build', 4000)
	}
	return true
}

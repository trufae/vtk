module desktop

import os
import vtk
import vtk.app.programs.common
import vtk.app.programs.start

fn configure_programs(mut app vtk.App, catalog start.Catalog, plugin ?PluginLauncher) {
	app.clock_clicked = clock_clicked
	for program in catalog.programs {
		category := if catalog.custom { '' } else { program.info.category_label() }
		register_program(mut app, program, category, plugin)
	}
}

fn register_program(mut app vtk.App, program start.Program, category string, plugin ?PluginLauncher) {
	app.register(program.info.name, fn [program, plugin] (mut app vtk.App) {
		if program.command[0] == '@plugin' {
			if program.command.len < 2 || program.command[1] == '' {
				app.notify('Missing plugin path for ${program.info.name}', 4000)
			} else if launch := plugin {
				launch(program.command[1], program.command[2..], os.getwd()) or {
					app.notify(err.msg(), 4000)
				}
			} else {
				app.notify('Plugins require the shared VTK Desktop build', 4000)
			}
			return
		}
		if program.bundled != '' {
			launch_request(mut app, common.LaunchRequest{ program: program.bundled, args: program.command[1..] })
			return
		}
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

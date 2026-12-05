module desktop

import vtk
import vtk.app.programs.common
import vtk.app.programs.start

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'VTK Desktop'
	icon:        '▣'
	description: 'Start the VTK desktop'
	author:      'pancake'
}

pub type PluginLauncher = fn (string, []string, string) !

@[params]
pub struct RunOptions {
pub:
	plugin ?PluginLauncher
}

pub fn run(mut app vtk.App, options RunOptions) {
	app.start_programs = true
	app.desktop_info = app_info
	app.keep_running_without_windows = true
	app.ctrl_c = .copy
	app.native_clipboard = true
	$if vtk_shared_desktop ? {
		common.run(mut app, fn [options] (mut app vtk.App) {
			start_desktop(mut app, options.plugin)
		})
	} $else {
		run_bundled_desktop(mut app, options.plugin)
	}
}

fn start_desktop(mut app vtk.App, plugin ?PluginLauncher) {
	configure_programs(mut app, start.load_home(), plugin)
	app.notify('Click Start or press Ctrl+Esc to begin', 5000)
}

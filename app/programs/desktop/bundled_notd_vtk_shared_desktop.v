module desktop

import vtk
import vtk.app.programs.clock
import vtk.app.programs.common

fn clock_clicked(event vtk.Event, mut app vtk.App) {
	if event.button == .left {
		clock.open_or_raise(mut app)
	}
}

fn run_bundled_desktop(mut app vtk.App, plugin ?PluginLauncher) {
	if common.forward_launch('desktop', []) { return }
	mut session := common.start_desktop_session() or {
		eprintln(err)
		return
	}
	defer { session.close() }
	common.run(mut app, fn [session, plugin] (mut app vtk.App) {
		start_desktop(mut app, plugin)
		app.every(100, fn [session] (mut app vtk.App) {
			for request in session.requests() {
				launch_request(mut app, request)
			}
		})
	})
}

module gemini

import net.ssl
import os
import vtk

fn ca_bundle_path(value string) !string {
	path := value.trim_space()
	if path == '' { return '' }
	if !os.is_file(path) { return error('Select a certificate or CA bundle file.') }
	absolute := os.abs_path(path)
	mut connection := ssl.new_ssl_conn(validate: true, verify: absolute) or {
		return error('Could not read certificates from this file. Select a PEM file.')
	}
	connection.close() or {}
	return absolute
}

fn (mut b Browser) manage_ca(mut app vtk.App) {
	previous := b.ca_file
	mut body := vtk.box(true)
	mut hint := vtk.label('PEM certificate or CA bundle. An empty path uses system CAs.')
	mut row := vtk.box(false)
	mut path := vtk.entry(previous, 0)
	mut browse := vtk.button('Browse…')
	row.add(mut path)
	row.add(mut browse)
	mut status := vtk.label('')
	mut buttons := vtk.button_bar()
	mut system := vtk.button('System CAs')
	mut cancel := vtk.button('Cancel')
	mut apply := vtk.button('Apply')
	buttons.add(mut system)
	buttons.add(mut cancel)
	buttons.add(mut apply)
	body.add(mut hint)
	body.add(mut row)
	body.add(mut status)
	body.add(mut buttons)
	mut dialog := app.dialog('Certificate Authorities', mut body)
	browse.changed = fn [mut path, mut status, dialog] (mut _ vtk.Ctl, mut app vtk.App) {
		start := os.dir(path.text())
		if filename := app.file_pick_for(dialog, if os.is_dir(start) {
			start
		} else {
			os.home_dir()
		}) {
			path.set_text(filename)
			status.set_text('')
		}
	}
	system.changed = fn [mut path, mut status] (mut _ vtk.Ctl, mut app vtk.App) {
		path.set_text('')
		status.set_text('')
		app.set_focus(path)
	}
	cancel.changed = fn [mut dialog] (mut _ vtk.Ctl, mut app vtk.App) { app.close(mut dialog) }
	apply.changed = fn [mut b, path, mut status, mut dialog] (mut _ vtk.Ctl, mut app vtk.App) {
		selected := ca_bundle_path(path.text()) or {
			status.set_text(err.msg())
			app.set_focus(path)
			return
		}
		if app.close(mut dialog) { b.ca_file = selected }
	}
	app.set_default_button(mut dialog, apply)
	app.set_focus(path)
	app.modal_for(mut dialog, b.window)
	app.destroy_ctl(mut dialog)
	if b.ca_file == previous || b.window.is_closed() { return }
	for i, mut tab in b.pages {
		if i == b.tabs.get_value() || tab.pending != 0 {
			b.load(mut app, mut tab, tab.history[tab.index])
		}
	}
}

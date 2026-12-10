module vtk

import image
import image.color
import image.png
import io.util
import os

fn desktop_settings_form(body &Ctl) &Ctl {
	mut tabs := body.kids[0]
	tabs.set_value(1)
	assert tabs.kids[1].text() == 'Desktop'
	return tabs.kids[1].kids[0].kids[0]
}

fn test_settings_gradient_renders_immediately_and_survives_reload() ! {
	directory := util.temp_dir(pattern: 'vtk-gradient-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, 'settings.ini')
	mut app := new_app()
	app.settings_file(path)
	app.theme.desk_bg = color_rgb(240, 120, 60)
	app.after(0, fn (mut app App) {
		mut settings := app.top_window() or { panic('expected Settings') }
		body := settings.kids[0]
		form := desktop_settings_form(body)
		mut mode := form.kids[0].kids[1]
		mode.set_value(int(DesktopBackgroundKind.gradient))
		assert app.background.kind == .gradient
		assert !form.kids[1].kids[1].hidden
		app.after(0, fn (mut app App) {
			picker := app.top_window() or { panic('expected the gradient end color picker') }
			assert picker.text() == 'Gradient end color'
			mut sliders := picker.kids[0].kids.filter(it.kind == .slider)
			for mut slider in sliders { slider.set_value(0) }
			app.set_focus(picker.default_button or { panic('expected OK') })
			app.dispatch(Event{key: int(Key.enter)})
		})
		form.kids[1].kids[1].fire()
		app.redraw()
		preview := form.kids[2]
		assert app.screen.cells[preview.y * app.width + preview.x].bg == app.theme.desk_bg
		assert app.screen.cells[(preview.y + preview.h - 1) * app.width + preview.x].bg == color_rgb(0, 0, 0)
		assert !app.settings_saved()
		body.kids.last().kids[0].fire()
		app.close(mut settings)
	})
	app.settings_dialog()
	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load()!
	loaded.dispatch(Event{kind: .resize, width: 40, height: 10})
	loaded.redraw()
	width := loaded.width
	assert loaded.screen.cells[0].bg == color_rgb(240, 120, 60)
	assert loaded.screen.cells[4 * width].bg == color_rgb(120, 60, 30)
	assert loaded.screen.cells[8 * width].bg == color_rgb(0, 0, 0)
	loaded.screen.cells[4 * width].bg = white
	loaded.invalidate_area(Rect{0, 4, 1, 1})
	loaded.repaint()
	assert loaded.screen.cells[4 * width].bg == color_rgb(120, 60, 30)
	loaded.settings_reset()!
	loaded.redraw()
	assert loaded.background.kind == .color && loaded.screen.cells[0].bg == theme_default().desk_bg
}

fn test_settings_picture_picker_cancels_and_restores_a_saved_picture() ! {
	directory := util.temp_dir(pattern: 'vtk-wallpaper-')!
	defer { os.rmdir_all(directory) or {} }
	picture := os.join_path(directory, 'my picture = sample.png')
	settings_path := os.join_path(directory, 'settings.ini')
	mut source := image.new_nrgba(image.rect(0, 0, 1, 1))
	source.set_nrgba(0, 0, color.NRGBA{255, 0, 0, 255})
	os.write_file_array(picture, png.encode_to_bytes(source)!)!
	mut app := new_app()
	app.settings_file(settings_path)
	app.after(0, fn [picture] (mut app App) {
		mut settings := app.top_window() or { panic('expected Settings') }
		body := settings.kids[0]
		form := desktop_settings_form(body)
		mut mode := form.kids[0].kids[1]
		app.after(0, fn (mut app App) { app.dispatch(Event{key: int(Key.escape)}) })
		mode.set_value(int(DesktopBackgroundKind.picture))
		assert app.background.kind == .color && mode.value == int(DesktopBackgroundKind.color)
		app.after(0, fn [picture] (mut app App) {
			picker := app.top_window() or { panic('expected picture picker') }
			assert picker.text() == 'Choose desktop picture'
			assert (picker.modal_owner or { panic('expected Settings as owner') }).text() == 'Settings'
			mut address := picker.kids[0].kids[0].kids[1]
			address.set_text(picture)
			app.set_focus(address)
			app.dispatch(Event{key: int(Key.enter)})
		})
		mode.set_value(int(DesktopBackgroundKind.picture))
		assert app.background.kind == .picture && app.background.picture_path == picture
		assert !app.settings_saved()
		body.kids.last().kids[0].fire()
		app.close(mut settings)
	})
	app.settings_dialog()
	mut loaded := new_app()
	loaded.settings_file(settings_path)
	loaded.settings_load()!
	loaded.redraw()
	assert loaded.background.picture_path == picture
	assert loaded.screen.cells[loaded.width / 2].bg == color_rgb(255, 0, 0)
	assert loaded.screen.cells[0].bg == loaded.theme.desk_bg
	os.rm(picture)!
	loaded.settings_load()!
	loaded.redraw()
	assert loaded.screen.cells[loaded.width / 2].bg == loaded.theme.desk_bg
	os.write_file(settings_path, '[vtk]\ndesk_bg = 4\n')!
	loaded.settings_load()!
	assert loaded.background.kind == .color
}

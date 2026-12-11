module vtk

fn test_vertical_slider_uses_y_for_clicks_drags_and_paint() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Slider', 25, 10)
	mut body := box(true)
	mut fader := slider(-12, 12)
	fader.vertical = true
	fader.expand = false
	body.add(mut fader)
	window.add(mut body)
	app.redraw()
	bounds := fader.rect()
	assert bounds.h == 5
	x := bounds.x + bounds.w / 2
	app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, x: x, y: bounds.y + 2 })
	assert fader.get_value() == 0
	app.dispatch(Event{ kind: .mouse, button: .left, pressed: true, motion: true, x: x + 1, y: bounds.y - 1 })
	assert fader.get_value() == 12
	app.dispatch(Event{ kind: .mouse, button: .left, x: x + 1, y: bounds.y - 1 })
	app.redraw()
	assert app.screen.cells[bounds.y * app.width + x].glyph == '█'
	app.dispatch(Event{ key: int(Key.down) })
	assert fader.get_value() == 11
	fader.slider_style = .thin
	fader.set_value(12)
	app.redraw()
	assert app.screen.cells[bounds.y * app.width + x].glyph == '─'
	assert app.screen.cells[bounds.y * app.width + x - 1].glyph == ' '
}

fn test_label_aligns_each_line_inside_its_allocation() {
	mut app := new_app()
	app.screen.resize(12, 3)
	mut caption := label('100\n0')
	caption.text_align = .center
	caption.layout(Rect{0, 0, 9, 2})
	app.draw_ctl(mut caption)
	assert app.screen.cells[3].glyph == '1'
	assert app.screen.cells[12 + 4].glyph == '0'
}

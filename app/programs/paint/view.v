module paint

import math
import vtk

enum GridStyle {
	lines
	braille
}

struct GridOptions {
	columns int = 5
	rows    int = 3
	style   GridStyle
}

fn (options GridOptions) glyph(x int, y int, ascii bool) rune {
	vertical := x % options.columns == 0
	horizontal := y % options.rows == 0
	if ascii {
		return if vertical && horizontal { `+` } else if vertical { `|` } else if horizontal { `-` } else { rune(0) }
	}
	if options.style == .braille {
		return if vertical && horizontal { `⡗` } else if vertical { `⡇` } else if horizontal { `⠒` } else { rune(0) }
	}
	return if vertical && horizontal { `┼` } else if vertical { `│` } else if horizontal { `─` } else { rune(0) }
}

fn (drawing &Drawing) art_bounds(bounds vtk.Rect) vtk.Rect {
	if !drawing.ruler { return bounds }
	left := math.min(drawing.page.height.str().len + 1, math.max(0, bounds.w - 1))
	top := math.min(2, math.max(0, bounds.h - 1))
	return vtk.Rect{bounds.x + left, bounds.y + top, bounds.w - left, bounds.h - top}
}

fn (drawing &Drawing) paint_ruler(mut screen vtk.Screen, bounds vtk.Rect, area vtk.Rect, view vtk.Rect) {
	visible := view.intersection(drawing.page.bounds())
	left, top := area.x - bounds.x, area.y - bounds.y
	fg, bg := rgb_color(0xa1abbc), rgb_color(0x252932)
	if top > 0 {
		clip := screen.set_clip(vtk.Rect{area.x + visible.x - view.x, bounds.y, visible.w, top})
		for x in visible.x .. visible.x + visible.w {
			column := x + 1
			sx := area.x + x - view.x
			major := column == 1 || column % 5 == 0
			if major { screen.text(sx, bounds.y, column.str(), fg, bg, 0) }
			if top > 1 {
				glyph := if major { '+' } else { '.' }
				screen.text(sx, area.y - 1, glyph, fg, bg, 0)
			}
		}
		screen.restore_clip(clip)
	}
	if left > 1 {
		for y in visible.y .. visible.y + visible.h {
			row := (y + 1).str()
			sy := area.y + y - view.y
			if row.len < left { screen.text(area.x - row.len - 1, sy, row, fg, bg, 0) }
			screen.put(area.x - 1, sy, `│`, fg, bg, 0)
		}
	}
}

fn grid_slider(mut body vtk.Ctl, text string, value int) &vtk.Ctl {
	mut label := vtk.label('${text} ${value}')
	body.add(mut label)
	mut slider := vtk.slider(2, 32)
	slider.set_value(value)
	slider.link = label
	slider.changed = fn [text] (mut c vtk.Ctl, mut _ vtk.App) {
		if mut caption := c.link { caption.set_text('${text} ${c.get_value()}') }
	}
	body.add(mut slider)
	return slider
}

@[heap]
struct GridForm {
	columns &vtk.Ctl @[required]
	rows    &vtk.Ctl @[required]
	style   &vtk.Ctl @[required]
mut:
	drawing &Drawing @[required]
}

fn apply_grid_settings(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[GridForm]() or { return }
	style := GridStyle.from(form.style.get_value()) or { return }
	form.drawing.grid_options = GridOptions{form.columns.get_value(), form.rows.get_value(), style}
	form.drawing.grid = true
	app.invalidate()
}

fn grid_settings(mut drawing Drawing, mut app vtk.App) {
	options := drawing.grid_options
	mut body := vtk.box(true)
	columns := grid_slider(mut body, 'Columns between lines', options.columns)
	rows := grid_slider(mut body, 'Rows between lines', options.rows)
	mut style := vtk.combo()
	style.add_item('Lines')
	style.add_item('Braille')
	style.set_value(int(options.style))
	add_label(mut body, 'Grid style')
	body.add(mut style)
	mut buttons := vtk.button_bar()
	mut apply := vtk.button('Apply')
	mut close := vtk.button('Close')
	apply.set_context(&GridForm{columns: columns, rows: rows, style: style, drawing: &drawing})
	apply.changed = apply_grid_settings
	close.changed = close_form
	buttons.add(mut apply)
	buttons.add(mut close)
	body.add(mut buttons)
	mut window := app.dialog('Grid settings', mut body)
	app.set_default_button(mut window, apply)
	app.set_focus(columns)
	app.modal_for(mut window, drawing.window)
	app.destroy_ctl(mut window)
}

enum PalettePosition {
	top
	left
	bottom
	right
}

fn (mut drawing Drawing) place_palette(position PalettePosition) {
	for i in 0 .. drawing.palette_slots.len {
		drawing.palette_slots[i].hidden = i != int(position)
	}
	vertical := position in [.left, .right]
	drawing.palette_position = position
	drawing.palette_panel.vertical = vertical
	drawing.palette.min_w = if vertical { 7 } else { default_palette.len * 4 - 1 }
	drawing.palette.min_h = if vertical { 8 } else { 1 }
	drawing.palette_slots[int(position)].add(mut drawing.palette_panel)
}

fn pick_palette_position(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	position := PalettePosition.from(c.data) or { return }
	drawing.stop_drawing()
	drawing.pointer = none
	drawing.place_palette(position)
	update_status(mut drawing)
	app.set_focus(drawing.canvas)
	app.invalidate()
}

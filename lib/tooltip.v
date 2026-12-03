module vtk

import math { min }

// set_tooltip shows text beside the pointer while the control is hovered.
// An empty string clears the tooltip.
pub fn (mut c Ctl) set_tooltip(text string) {
	if c.tooltip == text { return }
	c.tooltip = text
	if c.hovered {
		if mut app := c.root().app { app.invalidate_area(app.tooltip_row()) }
	}
}

fn (app &App) tooltip_row() Rect {
	y := if app.mouse_y == 0 { 1 } else { app.mouse_y - 1 }
	return Rect{0, y, app.width, 1}
}

fn (mut app App) draw_tooltip() {
	c := app.hover or { return }
	row := app.tooltip_row()
	if c.tooltip == '' || !app.screen.paints(row) { return }
	columns := app.screen.line_width(c.tooltip)
	if columns == 0 { return }
	x := app.mouse_x
	left, right := x - 1, app.width - x - 2
	// Leave one cell for the tip. Use the other side if it gives the text more room.
	opens_right := right >= columns || right >= left
	width := min(columns + 2, if opens_right { right } else { left })
	if width <= 0 { return }
	tip_x := if opens_right { x + 1 } else { x - 1 }
	body_x := if opens_right { tip_x + 1 } else { tip_x - width }
	above := row.y < app.mouse_y
	tip := if opens_right {
		if above { `◢` } else { `◥` }
	} else {
		if above { `◣` } else { `◤` }
	}
	t := app.theme
	// Keep the background under the triangle so it joins the bubble cleanly.
	under := app.screen.cells[row.y * app.width + tip_x]
	background := if under.attr & reverse != 0 { under.fg } else { under.bg }
	app.screen.put(tip_x, row.y, tip, t.tool_bg, background, 0)
	app.screen.fill(Rect{body_x, row.y, width, 1}, ` `, t.tool_fg, t.tool_bg)
	pad := int(width == columns + 2)
	app.screen.aligned_text(body_x + pad, row.y, width - 2 * pad, c.tooltip, .left,
		t.tool_fg, t.tool_bg, 0)
}

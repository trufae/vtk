// A cell-canvas editor for ASCII and ANSI art.
module paint

import math
import os
import strconv
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Paint'
	icon:        '#'
	icon_art:    '  ____  \n / o o\\ \n| o __/ \n \\__/   '
	description: 'Draw and edit artwork'
	category:    'graphics'
	author:      'pancake'
}
const recent_scope = 'paint'
const tip_names = ['Round', 'Square', 'Diamond', 'Horizontal', 'Vertical']
const mode_names = ['Draw', 'Paint FG', 'Paint BG', 'Erase']

enum PaintAction {
	new_drawing
	new_icon
	open
	import_art
	save
	save_as
	export_canvas
	export_layer
	export_selection
	quit
	undo
	redo
	clear
	copy
	cut
	paste
	page
	select
	insert
	draw
	paint_fg
	paint_bg
	erase
	glyph
	foreground
	background
	palette
	color
	hex_color
	grid
	grid_options
	ruler
	center_page
	layer_panel
	layer_new
	layer_select
	layer_rename
	layer_rename_all
	layer_visibility
	layer_up
	layer_down
	layer_delete
	layer_merge
	help
	about
}

struct Command {
	label string
	id    PaintAction
}

const pencil_mode_commands = [
	Command{'Draw      D', .draw},
	Command{'Erase     E', .erase},
	Command{'Select    S', .select},
	Command{'Insert    I', .insert},
]

@[heap]
struct Drawing {
mut:
	page         Page
	strokes      []Stroke
	undone       []Stroke
	saved        DrawingFile
	path         string
	new_icon     bool
	layers       []Layer = initial_layers
	active_layer int
	active_layer_only bool
	layer_panel  LayerPanel @[required]
	origin       Point
	raster       Raster
	ink          ArtCell = ArtCell{glyph: `#`}
	colors       []int = default_palette
	custom_palettes []NamedPalette
	mode         InkMode
	tip          PencilShape
	tip_width    int = 1
	tip_height   int = 1
	tool         ShapeTool
	fill_shapes  bool
	sides        int = 6
	tips         int = 5
	edit_bg      bool
	grid         bool
	ruler        bool
	pointer      ?Point
	grid_options GridOptions
	palette_position PalettePosition
	interaction  Interaction
	caret        Point
	anchor       ?Point
	selecting    bool
	active       bool
	shape_start  ?Point
	preview      []Point
	window       &vtk.Ctl @[required]
	canvas       &vtk.Ctl @[required]
	mode_picker  &vtk.Ctl @[required]
	tool_picker  &vtk.Ctl @[required]
	fill_toggle  &vtk.Ctl @[required]
	tip_picker   &vtk.Ctl @[required]
	width        &vtk.Ctl @[required]
	height       &vtk.Ctl @[required]
	corner_label &vtk.Ctl @[required]
	corners      &vtk.Ctl @[required]
	glyph_button &vtk.Ctl @[required]
	fg_button    &vtk.Ctl @[required]
	bg_button    &vtk.Ctl @[required]
	palette      &vtk.Ctl @[required]
	palette_panel &vtk.Ctl @[required]
	palette_slots [4]&vtk.Ctl
	pencil_mode_items []&vtk.Ctl
	status       &vtk.Ctl @[required]
}

fn (drawing &Drawing) dirty() bool {
	return drawing.page != drawing.saved.page || drawing.strokes != drawing.saved.strokes
		|| drawing.colors != drawing.saved.palette || drawing.custom_palettes != drawing.saved.custom_palettes
		|| drawing.layers != drawing.saved.layers || drawing.active_layer != drawing.saved.active_layer
}

fn (mut drawing Drawing) stop_drawing() {
	drawing.active = false
	drawing.shape_start = none
	drawing.selecting = false
}

fn (drawing &Drawing) current_stroke(points []Point) Stroke {
	return Stroke{
		layer: drawing.active_layer
		mode: drawing.mode
		ink: drawing.ink
		tip: if drawing.mode == .erase { .square } else { drawing.tip }
		width: drawing.tip_width
		height: drawing.tip_height
		clip: drawing.page.drawable()
		filled: drawing.fill_shapes && drawing.tool.closed_shape() && points.len >= 4
		points: points
	}
}

fn (mut drawing Drawing) add_stroke(points []Point) {
	drawing.strokes << drawing.current_stroke(points)
	drawing.undone = []
}

fn (drawing &Drawing) document() DrawingFile {
	return DrawingFile{
		page: drawing.page
		strokes: drawing.strokes
		palette: drawing.colors
		custom_palettes: drawing.custom_palettes
		layers: drawing.layers
		active_layer: drawing.active_layer
	}
}

fn (drawing &Drawing) file_stem() string {
	return if drawing.path == '' { 'untitled' } else { drawing.path.trim_string_right(os.file_ext(drawing.path)) }
}

fn (drawing &Drawing) view(bounds vtk.Rect) vtk.Rect {
	area := drawing.art_bounds(bounds)
	return vtk.Rect{
		vtk.clamp(drawing.origin.x, if area.w > 0 { 1 - area.w } else { 0 }, drawing.page.width - 1),
		vtk.clamp(drawing.origin.y, if area.h > 0 { 1 - area.h } else { 0 }, drawing.page.height - 1),
		area.w,
		area.h,
	}
}

fn (mut drawing Drawing) pan(dx int, dy int, mut app vtk.App) {
	view := drawing.view(drawing.canvas.rect())
	min_x, min_y := 1 - view.w, 1 - view.h
	max_x, max_y := math.max(min_x, drawing.page.width - 1), math.max(min_y, drawing.page.height - 1)
	drawing.stop_drawing()
	drawing.pointer = none
	drawing.origin = Point{
		int(math.clip(i64(view.x) + i64(dx), i64(min_x), i64(max_x))),
		int(math.clip(i64(view.y) + i64(dy), i64(min_y), i64(max_y))),
	}
	update(mut drawing)
	app.invalidate()
}

fn rgb_color(rgb int) int {
	return vtk.color_rgb((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255)
}

fn paint(mut c vtk.Ctl, mut screen vtk.Screen) {
	mut drawing := c.context[Drawing]() or { return }
	bounds := c.rect()
	area := drawing.art_bounds(bounds)
	view := drawing.view(bounds)
	visible := view.intersection(drawing.page.bounds())
	drawable := drawing.page.drawable()
	selection := drawing.selection()
	preview := if drawing.shape_start != none && c.has_mouse_capture() { ?Stroke(drawing.current_stroke(drawing.preview)) } else { none }
	drawing.raster.render(visible, drawing.document(), preview, active_layer_only: drawing.active_layer_only)
	clip := screen.set_clip(bounds)
	matte := rgb_color(0x252932)
	screen.fill(bounds, ` `, vtk.white, matte)
	if drawing.ruler { drawing.paint_ruler(mut screen, bounds, area, view) }
	for y in 0 .. visible.h {
		row := unsafe { drawing.raster.cells[y * visible.w .. (y + 1) * visible.w] }
		for x in 0 .. visible.w {
			px, py := visible.x + x, visible.y + y
			sx, sy := area.x + px - view.x, area.y + py - view.y
			cell := visible_cell(row, x)
			selected := selection.contains(px, py)
			attr := if selected { vtk.reverse } else { 0 }
			grid_glyph := if drawing.grid && cell == ArtCell{} { drawing.grid_options.glyph(px, py, screen.ascii) } else { rune(0) }
			if cell == ArtCell{} && !drawable.contains(px, py) {
				screen.put(sx, sy, `.`, vtk.gray, matte, 0)
			} else if grid_glyph != 0 {
				screen.put(sx, sy, grid_glyph, rgb_color(0x414758), rgb_color(cell.bg), attr)
			} else {
				fg := if selected && cell.fg == cell.bg { vtk.bright_white } else { rgb_color(cell.fg) }
				bg := rgb_color(cell.bg)
				if screen.ascii {
					screen.put(sx, sy, if cell.glyph == 0 { ` ` } else { rune(ascii_glyph(cell.glyph)) }, fg, bg, attr)
				} else if cell.cluster != '' {
					screen.text(sx, sy, cell.cluster, fg, bg, attr)
				} else if cell.glyph != 0 {
					screen.put(sx, sy, cell.glyph, fg, bg, attr)
				}
			}
		}
	}
	if c.has_focus() && view.contains(drawing.caret.x, drawing.caret.y) {
		shape := if drawing.interaction == .insert { vtk.CursorShape.bar } else { vtk.CursorShape.block }
		screen.set_cursor(area.x + drawing.caret.x - view.x, area.y + drawing.caret.y - view.y, shape)
	}
	screen.restore_clip(clip)
}

fn (drawing &Drawing) palette_color() int {
	return if drawing.edit_bg { drawing.ink.bg } else { drawing.ink.fg }
}

fn (mut drawing Drawing) set_palette_color(rgb int) {
	drawing.stop_drawing()
	if drawing.edit_bg {
		drawing.ink.bg = rgb
	} else {
		drawing.ink.fg = rgb
	}
	if drawing.interaction == .select { drawing.recolor_selection(rgb) }
}

fn paint_palette(mut c vtk.Ctl, mut screen vtk.Screen) {
	bounds := c.rect()
	drawing := c.context[Drawing]() or { return }
	vertical := drawing.palette_position in [.left, .right]
	for i, rgb in drawing.colors {
		color := rgb_color(rgb)
		x := bounds.x + (if vertical { i / 8 } else { i }) * 4
		y := bounds.y + if vertical { i % 8 } else { 0 }
		screen.fill(vtk.Rect{x, y, 3, 1}, `█`, color, color)
		if rgb == drawing.palette_color() {
			fg := if ((rgb >> 16) & 255) + ((rgb >> 8) & 255) + (rgb & 255) > 380 {
				vtk.black
			} else {
				vtk.bright_white
			}
			screen.put(x, y, `[`, fg, color, 0)
			screen.put(x + 2, y, `]`, fg, color, 0)
		}
	}
}

fn update(mut drawing Drawing) {
	name := if drawing.path == '' { '[Untitled]' } else { os.file_name(drawing.path) }
	drawing.window.set_text(name + (if drawing.dirty() { ' *' } else { '' }) + ' - ${app_info.name}')
	drawing.mode_picker.set_value(int(drawing.mode), notify: false)
	drawing.tool_picker.set_value(int(drawing.tool), notify: false)
	drawing.fill_toggle.hidden = !drawing.tool.closed_shape()
	drawing.fill_toggle.set_value(int(drawing.fill_shapes), notify: false)
	drawing.tip_picker.set_value(int(drawing.tip), notify: false)
	drawing.width.set_value(drawing.tip_width, notify: false)
	drawing.height.set_value(drawing.tip_height, notify: false)
	custom := drawing.tool in [.polygon, .star]
	drawing.corner_label.hidden = !custom
	drawing.corners.hidden = !custom
	drawing.corner_label.set_text(if drawing.tool == .star { 'Points' } else { 'Sides' })
	drawing.corners.set_value(if drawing.tool == .star { drawing.tips } else { drawing.sides }, notify: false)
	glyph := if drawing.ink.glyph == ` ` { 'Space' } else { drawing.ink.glyph_text() }
	drawing.glyph_button.set_text('Char ${glyph}')
	drawing.fg_button.set_text('FG #${drawing.ink.fg:06x}')
	drawing.bg_button.set_text('BG #${drawing.ink.bg:06x}')
	drawing.fg_button.set_value(int(!drawing.edit_bg), notify: false)
	drawing.bg_button.set_value(int(drawing.edit_bg), notify: false)
	for i, mut item in drawing.pencil_mode_items {
		command := pencil_mode_commands[i]
		checked := match command.id {
			.draw { drawing.interaction == .brush && drawing.mode == .draw }
			.erase { drawing.interaction == .brush && drawing.mode == .erase }
			.select { drawing.interaction == .select }
			.insert { drawing.interaction == .insert }
			else { false }
		}
		mark := if checked { 'x' } else { ' ' }
		item.set_text('[${mark}] ${command.label}')
	}
	drawing.sync_layer_panel()
	update_status(mut drawing)
}

fn update_status(mut drawing Drawing) {
	view := drawing.view(drawing.canvas.rect())
	position := if view.x != 0 || view.y != 0 { ' @ ${view.x + 1},${view.y + 1}' } else { '' }
	target := if drawing.edit_bg { 'BG' } else { 'FG' }
	mode := match drawing.interaction {
		.brush { mode_names[int(drawing.mode)] }
		.select { 'Select' }
		.insert { 'Insert' }
		.normal { 'Normal' }
	}
	coordinates := if drawing.ruler {
		point := drawing.pointer or { drawing.caret }
		' | Col ${point.x + 1} Row ${point.y + 1}'
	} else { '' }
	layer := drawing.layers[drawing.active_layer_index()]
	visibility := if layer.visible { '' } else { ' (hidden)' }
	scope := if drawing.active_layer_only { ' (solo)' } else { '' }
	drawing.status.set_text('${mode} | ${drawing.page.width}x${drawing.page.height}${position}${coordinates} | ${layer.name}${visibility}${scope} | Palette ${target}')
}

fn ruler_leave(mut c vtk.Ctl, mut _ vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	if drawing.pointer != none {
		drawing.pointer = none
		update_status(mut drawing)
		drawing.status.invalidate_paint()
	}
}

fn mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut drawing := c.context[Drawing]() or { return false }
	if e.pressed && e.button in [.wheel_up, .wheel_down, .wheel_left, .wheel_right] {
		delta := app.wheel_delta(e)
		if e.button in [.wheel_left, .wheel_right] {
			drawing.pan(delta, 0, mut app)
		} else {
			drawing.pan(0, delta, mut app)
		}
		return true
	}
	if e.button !in [.left, .none] { return false }
	bounds := c.rect()
	area := drawing.art_bounds(bounds)
	view := drawing.view(bounds)
	point := Point{view.x + e.x - area.x, view.y + e.y - area.y}
	if drawing.ruler {
		pointer := if view.contains(point.x, point.y) && drawing.page.bounds().contains(point.x, point.y) { ?Point(point) } else { none }
		if drawing.pointer != pointer {
			drawing.pointer = pointer
			update_status(mut drawing)
			drawing.status.invalidate_paint()
		}
	}
	captured := c.has_mouse_capture()
	press := e.button == .left && e.pressed && !e.motion
	if !press && !captured { return false }
	if e.motion && !e.pressed {
		drawing.stop_drawing()
		return false
	}
	allowed := view.intersection(drawing.page.drawable())
	if press {
		drawing.stop_drawing()
		if !allowed.contains(point.x, point.y) { return false }
		app.set_focus(c)
	}
	if allowed.w <= 0 || allowed.h <= 0 {
		drawing.stop_drawing()
		return false
	}
	end := Point{vtk.clamp(point.x, allowed.x, allowed.x + allowed.w - 1), vtk.clamp(point.y, allowed.y, allowed.y + allowed.h - 1)}
	if drawing.interaction != .brush {
		if press {
			drawing.caret = end
			drawing.selecting = drawing.interaction == .select
			drawing.anchor = if drawing.selecting { ?Point(end) } else { none }
		} else if drawing.selecting {
			drawing.caret = end
			drawing.selecting = e.pressed
		}
		return true
	}
	if press {
		drawing.anchor = none
		drawing.caret = end
	}
	if drawing.tool != .freehand {
		if press {
			drawing.shape_start = point
			drawing.preview.clear()
			return true
		}
		start := drawing.shape_start or { return false }
		corners := if drawing.tool == .star { drawing.tips } else { drawing.sides }
		shape_path(mut drawing.preview, drawing.tool, corners, start, end)
		if !e.pressed {
			drawing.shape_start = none
			if drawing.preview.len > 0 {
				drawing.add_stroke(drawing.preview.clone())
				update(mut drawing)
				app.invalidate()
			}
		}
		return true
	}
	if !e.pressed {
		drawing.active = false
		return false
	}
	if !drawing.active {
		drawing.add_stroke([end])
		drawing.active = true
		update(mut drawing)
		app.invalidate()
	} else {
		at := drawing.strokes.len - 1
		if drawing.strokes[at].points.last() != end { drawing.strokes[at].points << end }
	}
	return true
}

fn palette_mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	bounds := c.rect()
	if e.button != .left || !e.pressed || e.motion { return false }
	mut drawing := c.context[Drawing]() or { return false }
	x, y := e.x - bounds.x, e.y - bounds.y
	vertical := drawing.palette_position in [.left, .right]
	at := if vertical { x / 4 * 8 + y } else { x / 4 }
	if x < 0 || y < 0 || at >= drawing.colors.len || x % 4 == 3 || (vertical && y >= 8) { return false }
	drawing.set_palette_color(drawing.colors[at])
	update(mut drawing)
	app.set_focus(drawing.canvas)
	app.invalidate()
	return true
}

fn (mut drawing Drawing) set_mode(mode InkMode) {
	drawing.mode = mode
	if mode in [.paint_fg, .paint_bg] {
		drawing.edit_bg = mode == .paint_bg
		if drawing.interaction == .select { return }
	}
	drawing.interaction = .brush
}

fn (mut drawing Drawing) set_palette_channel(background bool) {
	drawing.edit_bg = background
	if drawing.mode in [.paint_fg, .paint_bg] {
		drawing.mode = if background { .paint_bg } else { .paint_fg }
	}
}

fn settings_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	drawing.stop_drawing()
	if c == drawing.mode_picker {
		mode := InkMode.from(c.get_value()) or { return }
		drawing.set_mode(mode)
	} else if c == drawing.tool_picker {
		drawing.tool = ShapeTool.from(c.get_value()) or { return }
		drawing.interaction = .brush
	} else if c == drawing.tip_picker {
		drawing.tip = PencilShape.from(c.get_value()) or { return }
	} else if c == drawing.width {
		drawing.tip_width = c.get_value()
	} else if c == drawing.height {
		drawing.tip_height = c.get_value()
	} else if c == drawing.fill_toggle {
		drawing.fill_shapes = c.get_value() != 0
	} else if drawing.tool == .star {
		drawing.tips = c.get_value()
	} else {
		drawing.sides = c.get_value()
	}
	update(mut drawing)
	app.invalidate()
}

fn save(mut drawing Drawing, save_as bool, mut app vtk.App) bool {
	drawing.stop_drawing()
	mut path := drawing.path
	if path == '' || save_as {
		extension := if drawing.new_icon { vtk.icon_extension } else { '.vtkdraw' }
		initial := if path == '' { drawing.file_stem() + extension } else { path }
		path = app.file_save_for(drawing.window, 'Save drawing', initial) or { return false }
	}
	if path.trim_space() == '' { return false }
	if os.abs_path(path) != os.abs_path(drawing.path) && !common.confirm_replace(mut app, drawing.window, path) { return false }
	file := drawing.document()
	is_icon := os.file_ext(path).to_lower() == vtk.icon_extension
	data := if is_icon {
		encode_icon(file) or {
			app.msgbox_for(drawing.window, 'Cannot save icon', err.msg())
			return false
		}
	} else {
		encode_drawing(file)
	}
	vtk.save_atomic(path, data) or {
		app.msgbox_for(drawing.window, 'Cannot save drawing', err.msg())
		return false
	}
	drawing.path = path
	if is_icon { app.reload_icon_pack() }
	// Only the current freehand stroke can receive more points.
	drawing.saved = DrawingFile{...file, strokes: file.strokes.clone(), layers: file.layers.clone()}
	update(mut drawing)
	app.notify('Saved ${path}', 1500)
	return true
}

fn may_discard(mut drawing Drawing, mut app vtk.App) bool {
	drawing.stop_drawing()
	if !drawing.dirty() { return true }
	return match common.ask_unsaved(mut app, drawing.window, 'Unsaved drawing') {
		.save { save(mut drawing, false, mut app) }
		.discard { true }
		.cancel { false }
	}
}

fn closing(mut w vtk.Ctl, mut app vtk.App) bool {
	mut drawing := w.context[Drawing]() or { return true }
	return may_discard(mut drawing, mut app)
}

fn open_drawing(mut drawing Drawing, path string, allow_import bool, mut app vtk.App) bool {
	text := os.read_file(path) or {
		app.msgbox_for(drawing.window, 'Cannot open drawing', err.msg())
		return false
	}
	opened := open_art(text, path) or {
		app.msgbox_for(drawing.window, 'Cannot open drawing', err.msg())
		return false
	}
	if opened.from_text && !allow_import {
		app.msgbox_for(drawing.window, 'Open drawing', 'Use File > Import for plain text and ANSI art.')
		return false
	}
	drawing.stop_drawing()
	mut target := if drawing.path != '' || drawing.dirty() { new_drawing(mut app) } else { &drawing }
	file := opened.file
	if opened.from_text {
		target.import_layer(file, path)
	} else {
		target.page = file.page
		target.strokes = file.strokes.clone()
		target.colors = file.palette
		target.custom_palettes = file.custom_palettes
		target.layers = file.layers.clone()
		target.active_layer = file.active_layer
		target.saved = file
		target.undone = []
		target.origin = Point{}
		target.anchor = none
		target.caret = Point{file.page.left, file.page.top}
		target.path = path
		app.remember_recent_file(recent_scope, path)
	}
	update(mut target)
	app.set_focus(target.canvas)
	app.invalidate()
	return true
}

fn open_recent_drawing(mut window vtk.Ctl, path string, mut app vtk.App) {
	mut drawing := window.context[Drawing]() or { return }
	open_drawing(mut drawing, path, false, mut app)
}

fn action(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	id := PaintAction.from(c.data) or { return }
	drawing_action(mut drawing, id, mut app)
}

fn drawing_action(mut drawing Drawing, id PaintAction, mut app vtk.App) {
	drawing.stop_drawing()
	match id {
		.new_drawing {
			launch(mut app)
			return
		}
		.new_icon {
			mut icon := new_drawing(mut app)
			icon.page = Page{width: vtk.icon_width, height: vtk.icon_height}
			icon.saved = icon.document()
			icon.new_icon = true
			update(mut icon)
			return
		}
		.open {
			directory := if drawing.path == '' { '.' } else { os.dir(drawing.path) }
			if path := app.file_pick_for(drawing.window, directory) {
				if open_drawing(mut drawing, path, false, mut app) { return }
			}
		}
		.import_art {
			directory := if drawing.path == '' { '.' } else { os.dir(drawing.path) }
			if path := app.file_pick_for(drawing.window, directory) {
				import_art(mut drawing, path) or { app.msgbox_for(drawing.window, 'Cannot import art', err.msg()) }
			}
		}
		.save { save(mut drawing, false, mut app) }
		.save_as { save(mut drawing, true, mut app) }
		.export_canvas, .export_layer, .export_selection { export_dialog(drawing, id, mut app) }
		.quit {
			app.close(mut drawing.window)
			return
		}
		.undo {
			if drawing.strokes.len > 0 {
				drawing.undone << drawing.strokes.last()
				drawing.strokes.delete_last()
			}
		}
		.redo {
			if drawing.undone.len > 0 {
				drawing.strokes << drawing.undone.last()
				drawing.undone.delete_last()
			}
		}
		.clear {
			if drawing.strokes.any(it.layer == drawing.active_layer) && app.confirm_for(drawing.window, 'Clear layer', 'Clear the active layer?') {
				drawing.clear_layer()
			}
		}
		.copy { drawing.copy_selection(false, mut app) }
		.cut { drawing.copy_selection(true, mut app) }
		.paste { drawing.paste_clipboard(app) }
		.page {
			if page := page_settings(drawing, mut app) {
				drawing.page = page
				view := drawing.view(drawing.canvas.rect())
				drawing.origin = Point{view.x, view.y}
				drawing.move_caret(drawing.caret, drawing.anchor != none)
			}
		}
		.select { drawing.toggle_interaction(.select) }
		.insert { drawing.toggle_interaction(.insert) }
		.draw { drawing.set_mode(.draw) }
		.paint_fg { drawing.set_mode(.paint_fg) }
		.paint_bg { drawing.set_mode(.paint_bg) }
		.erase { drawing.set_mode(.erase) }
		.glyph {
			if text := app.prompt_for(drawing.window, 'Drawing character', 'Enter a printable character that fits one cell.', drawing.ink.glyph_text()) {
				mut cells := []ArtCell{}
				append_text_cells(mut cells, text, drawing.ink)
				if cells.len == 1 && cells[0].columns() == 1 && cells[0].valid() && cells[0].glyph_text() == text {
					drawing.ink = cells[0]
					drawing.set_mode(.draw)
				} else {
					app.msgbox_for(drawing.window, 'Invalid character', 'Use one printable character that fits one cell.')
				}
			}
		}
		.foreground, .background { drawing.set_palette_channel(id == .background) }
		.palette {
			if form := palette_settings(drawing, mut app) {
				drawing.colors = form.colors
				drawing.custom_palettes = form.custom
			}
		}
		.color {
			name := if drawing.edit_bg { 'Background' } else { 'Foreground' }
			if rgb := app.color_pick(drawing.window, '${name} color', drawing.palette_color()) {
				drawing.set_palette_color(rgb)
			}
		}
		.hex_color {
			name := if drawing.edit_bg { 'Background' } else { 'Foreground' }
			if text := app.prompt_for(drawing.window, '${name} color', 'RGB hex (RRGGBB)', '${drawing.palette_color():06x}') {
				hex := text.trim_space().trim_string_left('#')
				if hex.len == 6 && hex.bytes().all(it in `0` .. `9` + 1 || it in `a` .. `f` + 1 || it in `A` .. `F` + 1) {
					rgb := strconv.parse_uint(hex, 16, 32) or { return }
					drawing.set_palette_color(int(rgb))
				} else {
					app.msgbox_for(drawing.window, 'Invalid color', 'Enter six hex digits, for example ff8800.')
				}
			}
		}
		.grid { drawing.grid = !drawing.grid }
		.ruler {
			drawing.ruler = !drawing.ruler
			drawing.pointer = none
		}
		.center_page {
			area := drawing.art_bounds(drawing.canvas.rect())
			drawing.origin = Point{(drawing.page.width - area.w) / 2, (drawing.page.height - area.h) / 2}
			drawing.pointer = none
		}
		.layer_panel { drawing.layer_panel.panel.hidden = !drawing.layer_panel.panel.hidden }
		.layer_new, .layer_select, .layer_rename, .layer_rename_all, .layer_visibility, .layer_up, .layer_down, .layer_delete, .layer_merge {
			layer_dialog(mut drawing, id, mut app)
		}
		.grid_options {
			grid_settings(mut drawing, mut app)
		}
		.help {
			app.msgbox_for(drawing.window, 'Paint help', 'D draws, P paints the palette channel, E erases.\nhjkl moves the caret. HJKL paints. +/- resizes the pencil.\nDrag a shape. Fill adds its interior. Esc cancels its preview.\nS selects. Ctrl-C/X/V copy, cut and paste on the active layer.\nPick a color in Select to recolor its foreground or background.\nI types into cells. Esc enters Normal mode.\nPan with arrows or the mouse wheel. 0 returns to the page origin.\nEdit > Page Settings sets dimensions and margins.\nFile > Import loads text or ANSI into a new layer.\nFile > Export offers Canvas, Layer and Selection.\nCtrl-Z/Y undo or redo. F10 opens the menus.')
		}
		.about { app.about_app_for(drawing.window, app_info) }
	}
	update(mut drawing)
	app.set_focus(drawing.canvas)
	app.invalidate()
}

fn key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut drawing := c.context[Drawing]() or { return false }
	if e.kind == .paste && c == drawing.canvas {
		drawing.paste_text(e.text)
		update(mut drawing)
		app.invalidate()
		return true
	}
	code := if e.key >= int(`A`) && e.key <= int(`Z`) { e.key + 32 } else { e.key }
	if !e.ctrl && !e.alt {
		if c == drawing.canvas && code == int(`0`) && drawing.interaction != .insert {
			view := drawing.view(c.rect())
			drawing.pan(-view.x, -view.y, mut app)
			return true
		}
		if e.key == int(vtk.Key.escape) && drawing.shape_start != none {
			drawing.stop_drawing()
			drawing.canvas.invalidate_paint()
			return true
		}
		if c == drawing.canvas && drawing.interaction in [.brush, .normal]
			&& code in [int(`h`), int(`j`), int(`k`), int(`l`)] {
			drawing.stop_drawing()
			drawing.move_caret(drawing.caret, false)
			start := drawing.caret
			dx := int(code == int(`l`)) - int(code == int(`h`))
			dy := int(code == int(`j`)) - int(code == int(`k`))
			drawing.move_caret(Point{start.x + dx, start.y + dy}, false)
			if (e.shift || e.key != code) && drawing.caret != start { drawing.add_stroke([start, drawing.caret]) }
			update(mut drawing)
			app.invalidate()
			return true
		}
		if c == drawing.canvas && drawing.interaction != .brush {
			if drawing.editor_key(e, mut app) { return true }
			if drawing.interaction == .insert && e.key != int(vtk.Key.f1) { return false }
		} else if c == drawing.canvas {
			if code in [int(`+`), int(`-`)] {
				delta := if code == int(`+`) { 1 } else { -1 }
				drawing.stop_drawing()
				drawing.tip_width = vtk.clamp(drawing.tip_width + delta, 1, max_tip_span)
				drawing.tip_height = vtk.clamp(drawing.tip_height + delta, 1, max_tip_span)
				update(mut drawing)
				app.invalidate()
				return true
			}
			step := if e.shift { 8 } else { 1 }
			match e.key {
				int(vtk.Key.left) { drawing.pan(-step, 0, mut app); return true }
				int(vtk.Key.right) { drawing.pan(step, 0, mut app); return true }
				int(vtk.Key.up) { drawing.pan(0, -step, mut app); return true }
				int(vtk.Key.down) { drawing.pan(0, step, mut app); return true }
				else {}
			}
		}
		id := match code {
			int(`s`) { PaintAction.select }
			int(`i`) { PaintAction.insert }
			int(`d`) { PaintAction.draw }
			int(`p`) { if drawing.edit_bg { PaintAction.paint_bg } else { PaintAction.paint_fg } }
			int(`e`) { PaintAction.erase }
			int(vtk.Key.f1) { PaintAction.help }
			else { return false }
		}
		drawing_action(mut drawing, id, mut app)
		return true
	}
	if !e.ctrl { return false }
	id := match code {
		int(`c`) { PaintAction.copy }
		int(`x`) { PaintAction.cut }
		int(`v`) { PaintAction.paste }
		int(`n`) { PaintAction.new_drawing }
		int(`o`) { PaintAction.open }
		int(`s`) { if e.shift { PaintAction.save_as } else { PaintAction.save } }
		int(`q`) { PaintAction.quit }
		int(`z`) { if e.shift { PaintAction.redo } else { PaintAction.undo } }
		int(`y`) { PaintAction.redo }
		else { return false }
	}
	drawing_action(mut drawing, id, mut app)
	return true
}

fn menu_item(mut menu vtk.Ctl, drawing &Drawing, label string, id PaintAction, options vtk.MenuItemOptions) &vtk.Ctl {
	mut item := menu.menu_item(label, action, options)
	item.set_context(drawing)
	item.data = i64(id)
	return item
}

fn menu_items(mut menu vtk.Ctl, drawing &Drawing, commands []Command) {
	for cmd in commands { menu_item(mut menu, drawing, cmd.label, cmd.id) }
}

fn command_button(label string, id PaintAction) &vtk.Ctl {
	mut button := vtk.toolbutton(label)
	button.changed = action
	button.data = i64(id)
	return button
}

fn picker(items []string) &vtk.Ctl {
	mut combo := vtk.combo()
	for item in items { combo.add_item(item) }
	combo.changed = settings_changed
	return combo
}

fn bind(mut c vtk.Ctl, drawing &Drawing) {
	c.set_context(drawing)
	c.keyfn = key
}

fn add_label(mut bar vtk.Ctl, text string) {
	mut label := vtk.label(text)
	bar.add(mut label)
}

fn new_drawing(mut app vtk.App) &Drawing {
	mut drawing := &Drawing{
		layers: initial_layers.clone()
		layer_panel: new_layer_panel()
		window: app.window(app_info.name, 78, 23, application_id: 'vtk.paint')
		mode_picker: picker(mode_names)
		tool_picker: picker(tool_names)
		fill_toggle: vtk.checkbox('Fill', false)
		tip_picker: picker(tip_names)
		width: vtk.spin(1, max_tip_span)
		height: vtk.spin(1, max_tip_span)
		corner_label: vtk.label('')
		corners: vtk.spin(3, max_corners)
		glyph_button: command_button('', .glyph)
		fg_button: command_button('', .foreground)
		bg_button: command_button('', .background)
		palette: vtk.canvas(0, 0, paint_palette)
		palette_panel: vtk.box(false)
		palette_slots: [vtk.box(false), vtk.box(false), vtk.box(false), vtk.box(false)]!
		canvas: vtk.canvas(1, 1, paint)
		status: vtk.statusbar('')
	}
	bind(mut drawing.window, drawing)
	drawing.window.closing = closing
	mut file := drawing.window.add_menu('File')
	mut new_menu := file.add_menu('New')
	menu_item(mut new_menu, drawing, 'Drawing', .new_drawing, shortcut: 'Ctrl-N')
	menu_item(mut new_menu, drawing, 'ASCII icon (8x4)', .new_icon)
	menu_item(mut file, drawing, 'Open...', .open, shortcut: 'Ctrl-O')
	file.add_recent_files(recent_scope, open_recent_drawing)
	menu_item(mut file, drawing, 'Import text or ANSI...', .import_art)
	menu_item(mut file, drawing, 'Save', .save, shortcut: 'Ctrl-S')
	menu_item(mut file, drawing, 'Save as...', .save_as, shortcut: 'Ctrl-Shift-S')
	mut export_menu := file.add_menu('Export')
	menu_items(mut export_menu, drawing, [Command{'Canvas...', .export_canvas},
		Command{'Layer...', .export_layer}, Command{'Selection...', .export_selection}])
	file.menu_separator()
	menu_item(mut file, drawing, 'Quit', .quit, shortcut: 'Ctrl-Q')
	mut edit := drawing.window.add_menu('Edit')
	menu_item(mut edit, drawing, 'Undo stroke', .undo, shortcut: 'Ctrl-Z')
	menu_item(mut edit, drawing, 'Redo stroke', .redo, shortcut: 'Ctrl-Y')
	edit.menu_separator()
	menu_item(mut edit, drawing, 'Copy', .copy, shortcut: 'Ctrl-C')
	menu_item(mut edit, drawing, 'Cut', .cut, shortcut: 'Ctrl-X')
	menu_item(mut edit, drawing, 'Paste', .paste, shortcut: 'Ctrl-V')
	menu_item(mut edit, drawing, 'Clear layer...', .clear)
	menu_item(mut edit, drawing, 'Page Settings...', .page)
	mut tools := drawing.window.add_menu('Pencil')
	menu_items(mut tools, drawing, [
		Command{'Paint FG', .paint_fg},
		Command{'Paint BG', .paint_bg},
		Command{'Character...', .glyph},
	])
	tools.menu_separator()
	for command in pencil_mode_commands {
		drawing.pencil_mode_items << menu_item(mut tools, drawing, command.label, command.id)
	}
	mut color := drawing.window.add_menu('Color')
	menu_item(mut color, drawing, 'Palette...', .palette)
	mut view := drawing.window.add_menu('View')
	menu_items(mut view, drawing, [Command{'Layers', .layer_panel}, Command{'Center Page', .center_page}, Command{'Show / hide grid', .grid},
		Command{'Grid settings...', .grid_options}, Command{'Show / hide ruler', .ruler}])
	mut position := view.add_menu('Palette position')
	for i, name in ['Top', 'Left', 'Bottom', 'Right'] {
		mut item := position.menu_item(name, pick_palette_position)
		item.set_context(drawing)
		item.data = i
	}
	mut layers := drawing.window.add_menu('Layers')
	menu_items(mut layers, drawing, [Command{'New layer...', .layer_new}, Command{'Select active layer...', .layer_select},
		Command{'Rename active layer...', .layer_rename}, Command{'Show / hide active layer', .layer_visibility},
		Command{'Move layer up', .layer_up}, Command{'Move layer down', .layer_down}, Command{'Delete layer...', .layer_delete},
		Command{'Merge Visible to New Layer', .layer_merge}])
	mut help := drawing.window.add_menu('Help')
	menu_item(mut help, drawing, 'Drawing help', .help, shortcut: 'F1')
	menu_item(mut help, drawing, 'About', .about)

	mut body := vtk.box(true)
	mut edit_bar := vtk.toolbar()
	for cmd in [Command{'Undo', .undo}, Command{'Redo', .redo}, Command{'Clear', .clear}, Command{'Layers', .layer_panel}] {
		mut button := command_button(cmd.label, cmd.id)
		bind(mut button, drawing)
		edit_bar.add(mut button)
	}
	add_label(mut edit_bar, 'Tip')
	edit_bar.add(mut drawing.tip_picker)
	body.add(mut edit_bar)

	mut tool_bar := vtk.toolbar()
	add_label(mut tool_bar, 'Mode')
	tool_bar.add(mut drawing.mode_picker)
	add_label(mut tool_bar, 'Tool')
	tool_bar.add(mut drawing.tool_picker)
	tool_bar.add(mut drawing.glyph_button)
	tool_bar.add(mut drawing.corner_label)
	tool_bar.add(mut drawing.corners)
	tool_bar.add(mut drawing.fill_toggle)
	body.add(mut tool_bar)

	mut inks := vtk.toolbar()
	add_label(mut inks, 'Width')
	inks.add(mut drawing.width)
	add_label(mut inks, 'Height')
	inks.add(mut drawing.height)
	inks.add(mut drawing.fg_button)
	inks.add(mut drawing.bg_button)
	for cmd in [Command{'RGB...', .color}, Command{'Hex', .hex_color}] {
		mut button := command_button(cmd.label, cmd.id)
		bind(mut button, drawing)
		inks.add(mut button)
	}
	body.add(mut inks)
	mut controls := [drawing.mode_picker, drawing.tool_picker, drawing.glyph_button, drawing.corners,
		drawing.tip_picker, drawing.width, drawing.height, drawing.fg_button, drawing.bg_button, drawing.fill_toggle]
	for mut ctl in controls {
		bind(mut ctl, drawing)
	}
	drawing.corners.changed = settings_changed
	drawing.width.changed = settings_changed
	drawing.height.changed = settings_changed
	drawing.fill_toggle.changed = settings_changed

	add_label(mut drawing.palette_panel, 'Palette')
	drawing.palette.set_context(drawing)
	drawing.palette.mousefn = palette_mouse
	drawing.palette_panel.add(mut drawing.palette)
	drawing.place_palette(.bottom)
	body.add(mut drawing.palette_slots[int(PalettePosition.top)])

	drawing.canvas.expand = true
	drawing.canvas.focusable = true
	drawing.canvas.mouse_capture = true
	drawing.canvas.mousefn = mouse
	drawing.canvas.mouse_leave = ruler_leave
	bind(mut drawing.canvas, drawing)
	mut canvas_menu := vtk.context_menu()
	menu_item(mut canvas_menu, drawing, 'Undo stroke', .undo, shortcut: 'Ctrl-Z')
	menu_item(mut canvas_menu, drawing, 'Redo stroke', .redo, shortcut: 'Ctrl-Y')
	canvas_menu.menu_separator()
	menu_item(mut canvas_menu, drawing, 'Cut', .cut, shortcut: 'Ctrl-X')
	menu_item(mut canvas_menu, drawing, 'Copy', .copy, shortcut: 'Ctrl-C')
	menu_item(mut canvas_menu, drawing, 'Paste', .paste, shortcut: 'Ctrl-V')
	canvas_menu.menu_separator()
	menu_item(mut canvas_menu, drawing, 'Page Settings...', .page)
	drawing.canvas.set_menu(mut canvas_menu)
	mut workspace := vtk.box(false)
	workspace.expand = true
	workspace.add(mut drawing.palette_slots[int(PalettePosition.left)])
	workspace.add(mut drawing.canvas)
	workspace.add(mut drawing.palette_slots[int(PalettePosition.right)])
	drawing.bind_layer_panel()
	workspace.add(mut drawing.layer_panel.panel)
	body.add(mut workspace)
	body.add(mut drawing.palette_slots[int(PalettePosition.bottom)])
	body.add(mut drawing.status)
	drawing.window.add(mut body)
	update(mut drawing)
	app.set_focus(drawing.canvas)
	return drawing
}

pub fn launch(mut app vtk.App) {
	_ := new_drawing(mut app)
}

pub fn open_file(mut app vtk.App, path string) {
	mut drawing := new_drawing(mut app)
	if !open_drawing(mut drawing, path, true, mut app) { app.close(mut drawing.window) }
}

pub fn run_args(args []string) {
	if common.forward_launch('paint', args) { return }
	mut app := vtk.new_app()
	mut drawing := new_drawing(mut app)
	common.run(mut app, fn [mut drawing, args] (mut app vtk.App) {
		if args.len > 0 { open_drawing(mut drawing, args[0], true, mut app) }
	})
}

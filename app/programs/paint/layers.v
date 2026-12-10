module paint

import math
import os
import vtk

struct Layer {
	id      int
	name    string
	visible bool = true
}

const initial_layers = [Layer{name: 'Layer 1'}]
const layer_panel_width = 22
const layer_checkbox_width = 4

struct LayerPanel {
mut:
	panel  &vtk.Ctl @[required]
	list   &vtk.Ctl @[required]
	active_only &vtk.Ctl @[required]
	up     &vtk.Ctl @[required]
	down   &vtk.Ctl @[required]
	delete &vtk.Ctl @[required]
	merge  &vtk.Ctl @[required]
}

fn new_layer_panel() LayerPanel {
	mut list := vtk.table(layer_cell, 0)
	list.table_column('', width: layer_checkbox_width)
	list.table_column('Layers', width: layer_panel_width - layer_checkbox_width - 1)
	list.table.copyable = false
	list.min_w = layer_panel_width
	list.changed = select_layer_row
	list.mousefn = layer_list_mouse
	mut panel := vtk.box(true)
	panel.hidden = true
	panel.add(mut list)
	return LayerPanel{
		panel: panel
		list: list
		active_only: vtk.checkbox('Active layer only', false)
		up: command_button('Up', .layer_up)
		down: command_button('Down', .layer_down)
		delete: command_button('Delete', .layer_delete)
		merge: command_button('Merge Visible', .layer_merge)
	}
}

fn (mut drawing Drawing) bind_layer_panel() {
	bind(mut drawing.layer_panel.list, drawing)
	drawing.layer_panel.list.keyfn = layer_list_key
	drawing.layer_panel.list.prepare_context_menu = layer_context_menu
	mut menu := vtk.context_menu()
	menu_items(mut menu, drawing, [Command{'New layer...', .layer_new},
		Command{'Move up', .layer_up}, Command{'Move down', .layer_down},
		Command{'Delete layer...', .layer_delete}, Command{'Merge visible', .layer_merge}])
	drawing.layer_panel.list.set_menu(mut menu)
	bind(mut drawing.layer_panel.active_only, drawing)
	drawing.layer_panel.active_only.changed = layer_view_changed
	drawing.layer_panel.panel.add(mut drawing.layer_panel.active_only)
	mut reorder := vtk.toolbar()
	reorder.add(mut drawing.layer_panel.up)
	reorder.add(mut drawing.layer_panel.down)
	reorder.add(mut drawing.layer_panel.delete)
	drawing.layer_panel.panel.add(mut reorder)
	mut create := vtk.toolbar()
	mut add := command_button('Add', .layer_new)
	mut rename := command_button('Rename All', .layer_rename_all)
	create.add(mut add)
	create.add(mut rename)
	drawing.layer_panel.panel.add(mut create)
	mut merge := vtk.toolbar()
	merge.add(mut drawing.layer_panel.merge)
	drawing.layer_panel.panel.add(mut merge)
	mut buttons := [drawing.layer_panel.up, drawing.layer_panel.down, drawing.layer_panel.delete,
		drawing.layer_panel.merge, add, rename]
	for mut button in buttons {
		bind(mut button, drawing)
		button.changed = layer_panel_action
	}
}

fn layer_context_menu(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	row, _ := c.table_cell_at(e.x, e.y) or { return false }
	c.set_value(row)
	app.set_focus(c)
	return true
}

fn layer_panel_action(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	id := PaintAction.from(c.data) or { return }
	drawing_action(mut drawing, id, mut app)
	app.set_focus(if c.disabled { drawing.layer_panel.list } else { &c })
}

fn layer_cell(c &vtk.Ctl, row int, column int) string {
	drawing := c.context[Drawing]() or { return '' }
	index := drawing.layers.len - 1 - row
	if index < 0 || index >= drawing.layers.len { return '' }
	layer := drawing.layers[index]
	return if column == 0 { if layer.visible { '[x]' } else { '[ ]' } } else { layer.name }
}

fn layer_view_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	drawing.stop_drawing()
	drawing.active_layer_only = c.get_value() != 0
	update_status(mut drawing)
	app.invalidate()
}

fn layer_list_mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	if e.button != .left || !e.pressed || e.motion { return false }
	column := c.table_column_rect(0)
	if e.y <= column.y || !column.contains(e.x, e.y) { return false }
	return toggle_visibility_row(mut c, c.table_row_at(c.top + e.y - column.y - 1), mut app)
}

fn layer_list_key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	if e.key == int(vtk.Key.space) && !e.ctrl && !e.alt {
		return toggle_visibility_row(mut c, c.get_value(), mut app)
	}
	return key(mut c, e, mut app)
}

fn toggle_visibility_row(mut c vtk.Ctl, row int, mut app vtk.App) bool {
	mut drawing := c.context[Drawing]() or { return false }
	index := drawing.layers.len - 1 - row
	if index < 0 || index >= drawing.layers.len { return false }
	drawing.stop_drawing()
	drawing.toggle_layer_visibility(index)
	update(mut drawing)
	app.set_focus(c)
	app.invalidate()
	return true
}

fn select_layer_row(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	index := drawing.layers.len - 1 - c.get_value()
	if index < 0 || index >= drawing.layers.len { return }
	id := drawing.layers[index].id
	if drawing.active_layer == id { return }
	drawing.stop_drawing()
	drawing.active_layer = id
	update(mut drawing)
	app.invalidate()
}

fn (mut drawing Drawing) sync_layer_panel() {
	index := drawing.active_layer_index()
	mut panel := &drawing.layer_panel
	if panel.list.row_count != drawing.layers.len {
		panel.list.row_count = drawing.layers.len
		panel.list.scroll_hold = false
	}
	row := drawing.layers.len - 1 - index
	if panel.list.get_value() != row { panel.list.table_select(0, row, 0, row) }
	panel.up.disabled = index == drawing.layers.len - 1
	panel.down.disabled = index == 0
	panel.delete.disabled = drawing.layers.len < 2
	panel.merge.disabled = drawing.layers.count(it.visible == true) < 2
}

fn (drawing &Drawing) active_layer_index() int {
	for i, layer in drawing.layers {
		if layer.id == drawing.active_layer { return i }
	}
	return 0
}

fn (mut drawing Drawing) add_layer(name string) int {
	mut id := 0
	for drawing.layers.any(it.id == id) { id++ }
	drawing.layers << Layer{id: id, name: name}
	drawing.active_layer = id
	return id
}

fn (mut drawing Drawing) move_layer(delta int) {
	index := drawing.active_layer_index()
	next := index + delta
	if next < 0 || next >= drawing.layers.len { return }
	drawing.layers[index], drawing.layers[next] = drawing.layers[next], drawing.layers[index]
}

fn (mut drawing Drawing) clear_layer() {
	drawing.strokes = drawing.strokes.filter(it.layer != drawing.active_layer)
	drawing.undone = []
}

// Keep the source layers editable and put a snapshot of the visible stack above them.
fn (mut drawing Drawing) merge_visible_layers() {
	layers := drawing.layers.filter(it.visible)
	if layers.len < 2 { return }
	ids := layers.map(it.id)
	strokes := drawing.strokes.filter(it.layer in ids)
	mut x, mut y := max_page_extent, max_page_extent
	mut right, mut bottom := 0, 0
	for stroke in strokes {
		bounds := stroke.art_bounds()
		if bounds.w == 0 || bounds.h == 0 { continue }
		x, y = math.min(x, bounds.x), math.min(y, bounds.y)
		right = math.max(right, bounds.x + bounds.w)
		bottom = math.max(bottom, bounds.y + bounds.h)
	}
	id := drawing.add_layer('Merged Visible')
	drawing.undone = []
	if right <= x || bottom <= y { return }
	area := vtk.Rect{x, y, right - x, bottom - y}
	file := DrawingFile{layers: layers, strokes: strokes}
	mut rows := [][]ArtCell{cap: area.h}
	mut raster := Raster{}
	for start := area.y; start < bottom; start += raster_band_height {
		band := vtk.Rect{area.x, start, area.w, math.min(raster_band_height, bottom - start)}
		raster.render(band, file, none, backdrop: .transparent)
		for row in 0 .. band.h {
			first := row * band.w
			mut end := first + band.w
			for end > first && raster.cells[end - 1].coverage == .transparent { end-- }
			rows << raster.cells[first .. end].clone()
		}
	}
	drawing.strokes << Stroke{layer: id, patch: CellPatch{area: area, rows: rows, preserve_spaces: true}}
}

fn (mut drawing Drawing) import_layer(file DrawingFile, path string) {
	if drawing.path == '' && drawing.strokes.len == 0 && drawing.page == Page{} {
		drawing.page = file.page
	} else {
		drawing.page = Page{
			...drawing.page
			width: math.max(drawing.page.width, file.page.width)
			height: math.max(drawing.page.height, file.page.height)
		}
	}
	name := os.file_name(path)
	id := drawing.add_layer(if valid_layer_name(name) { name } else { 'Imported art' })
	for stroke in file.strokes { drawing.strokes << Stroke{...stroke, layer: id} }
	drawing.undone = []
}

fn valid_layer_name(name string) bool {
	return name.trim_space() != '' && !name.runes().any(it < 32 || it in 0x7f .. 0xa0)
}

fn (mut drawing Drawing) toggle_layer_visibility(index int) {
	layer := drawing.layers[index]
	drawing.layers[index] = Layer{...layer, visible: !layer.visible}
}

@[heap]
struct LayerNamesForm {
	editor &vtk.Ctl @[required]
	count int
mut:
	message &vtk.Ctl @[required]
	names []string
}

fn apply_layer_names(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[LayerNamesForm]() or { return }
	names := form.editor.text().trim_string_right('\n').split('\n').map(it.trim_space())
	if names.len != form.count || names.any(!valid_layer_name(it)) {
		form.message.set_text('Enter one valid name for each layer.')
		app.set_focus(form.editor)
		return
	}
	form.names = names
	accept_form(mut c, mut app)
}

fn rename_all_layers(mut drawing Drawing, mut app vtk.App) {
	initial := drawing.layers.map(it.name).reverse().join('\n')
	mut body := vtk.box(true)
	add_label(mut body, 'One name per line, top layer first.')
	mut editor := vtk.multiline(initial)
	editor.min_w = 36
	editor.min_h = math.min(12, drawing.layers.len + 1)
	body.add(mut editor)
	mut message := vtk.label('')
	body.add(mut message)
	form := &LayerNamesForm{editor: editor, count: drawing.layers.len, message: message}
	mut apply := form_buttons(mut body, apply_layer_names)
	apply.set_context(form)
	mut window := app.dialog('Rename all layers', mut body)
	app.set_default_button(mut window, apply)
	app.set_focus(editor)
	accepted := app.modal_for(mut window, drawing.window) == 1
	app.destroy_ctl(mut window)
	if accepted {
		for i, name in form.names {
			index := drawing.layers.len - 1 - i
			drawing.layers[index] = Layer{...drawing.layers[index], name: name}
		}
	}
}

fn layer_dialog(mut drawing Drawing, action PaintAction, mut app vtk.App) {
	index := drawing.active_layer_index()
	layer := drawing.layers[index]
	match action {
		.layer_new, .layer_rename {
			initial := if action == .layer_new { 'Layer ${drawing.layers.len + 1}' } else { layer.name }
			if name := app.prompt_for(drawing.window, 'Layer name', 'Name', initial) {
				if !valid_layer_name(name) { return }
				if action == .layer_new {
					drawing.add_layer(name.trim_space())
				} else {
					drawing.layers[index] = Layer{...layer, name: name.trim_space()}
				}
			}
		}
		.layer_select {
			mut items := []string{cap: drawing.layers.len}
			for i := drawing.layers.len - 1; i >= 0; i-- {
				item := drawing.layers[i]
				items << if item.visible { item.name } else { '${item.name} (hidden)' }
			}
			at := app.list_choice_for(drawing.window, 'Select active layer', items, drawing.layers.len - 1 - index)
			if at >= 0 {
				drawing.active_layer = drawing.layers[drawing.layers.len - 1 - at].id
			}
		}
		.layer_rename_all { rename_all_layers(mut drawing, mut app) }
		.layer_visibility { drawing.toggle_layer_visibility(index) }
		.layer_up { drawing.move_layer(1) }
		.layer_down { drawing.move_layer(-1) }
		.layer_merge { drawing.merge_visible_layers() }
		.layer_delete {
			if drawing.layers.len > 1 && app.confirm_for(drawing.window, 'Delete layer', 'Delete ${layer.name}?') {
				drawing.clear_layer()
				drawing.layers.delete(index)
				drawing.active_layer = drawing.layers[math.min(index, drawing.layers.len - 1)].id
			}
		}
		else {}
	}
}

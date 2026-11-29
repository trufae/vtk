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

struct LayerPanel {
mut:
	panel  &vtk.Ctl @[required]
	list   &vtk.Ctl @[required]
	up     &vtk.Ctl @[required]
	down   &vtk.Ctl @[required]
	delete &vtk.Ctl @[required]
	merge  &vtk.Ctl @[required]
}

fn new_layer_panel() LayerPanel {
	mut list := vtk.table(layer_cell, 0)
	list.table_column('Layers')
	list.table.copyable = false
	list.min_w = 22
	list.changed = select_layer_row
	mut panel := vtk.box(true)
	panel.hidden = true
	panel.add(mut list)
	return LayerPanel{
		panel: panel
		list: list
		up: command_button('Up', .layer_up)
		down: command_button('Down', .layer_down)
		delete: command_button('Delete', .layer_delete)
		merge: command_button('Merge Visible', .layer_merge)
	}
}

fn (mut drawing Drawing) bind_layer_panel() {
	bind(mut drawing.layer_panel.list, drawing)
	mut reorder := vtk.toolbar()
	reorder.add(mut drawing.layer_panel.up)
	reorder.add(mut drawing.layer_panel.down)
	reorder.add(mut drawing.layer_panel.delete)
	drawing.layer_panel.panel.add(mut reorder)
	mut create := vtk.toolbar()
	mut add := command_button('Add', .layer_new)
	create.add(mut add)
	create.add(mut drawing.layer_panel.merge)
	drawing.layer_panel.panel.add(mut create)
	mut buttons := [drawing.layer_panel.up, drawing.layer_panel.down, drawing.layer_panel.delete,
		drawing.layer_panel.merge, add]
	for mut button in buttons {
		bind(mut button, drawing)
		button.changed = layer_panel_action
	}
}

fn layer_panel_action(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	id := PaintAction.from(c.data) or { return }
	drawing_action(mut drawing, id, mut app)
	app.set_focus(if c.disabled { drawing.layer_panel.list } else { &c })
}

fn layer_cell(c &vtk.Ctl, row int, _ int) string {
	drawing := c.context[Drawing]() or { return '' }
	index := drawing.layers.len - 1 - row
	if index < 0 || index >= drawing.layers.len { return '' }
	layer := drawing.layers[index]
	return if layer.visible { layer.name } else { '(hidden) ${layer.name}' }
}

fn select_layer_row(mut c vtk.Ctl, mut app vtk.App) {
	mut drawing := c.context[Drawing]() or { return }
	index := drawing.layers.len - 1 - c.value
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
	if panel.list.value != row { panel.list.table_select(0, row, 0, row) }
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
		raster.render(band, file, none, .transparent)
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
		.layer_visibility {
			drawing.layers[index] = Layer{...layer, visible: !layer.visible}
		}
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

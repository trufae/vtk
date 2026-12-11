module paint

import io.util
import os
import strings
import vtk

fn test_paint_edits_and_saves_ascii_icons() ! {
	directory := util.temp_dir(pattern: 'vtk-paint-icon-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, 'folder.8x4.vtkicon')
	os.write_file(path, ' ___\n|   \\___\n|      |\n|______|\n')!
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	assert open_drawing(mut drawing, path, false, mut app)
	assert drawing.page == Page{width: 8, height: 4} && !drawing.dirty()
	drawing.add_stroke([Point{3, 2}])
	assert save(mut drawing, false, mut app)
	assert os.read_file(path)! == ' ___    \n|   \\___\n|  #   |\n|______|\n'
	assert !drawing.dirty()
	compact := open_art('F\n', 'folder.1x1.vtkicon')!
	assert compact.file.page == Page{width: 1, height: 1}
	assert encode_icon(compact.file)! == 'F\n'
}

fn test_paint_windows_follow_desktop_cascade() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
	first := new_drawing(mut app)
	second := new_drawing(mut app)
	assert second.window.rect().y > first.window.rect().y
}

fn test_save_preserves_trailing_space_in_drawing_path() ! {
	$if !windows {
		directory := util.temp_dir(pattern: 'vtk-paint-save-')!
		defer { os.rmdir_all(directory) or {} }
		path := os.join_path(directory, 'drawing.vtkdraw ')
		os.write_file(path, 'original')!
		mut app := vtk.new_app()
		defer { app.fini() }
		mut drawing := new_drawing(mut app)
		drawing.path = path
		assert save(mut drawing, false, mut app)
		assert drawing.path == path
		assert os.read_file(path)! == encode_drawing(DrawingFile{})
		assert !os.exists(path.trim_space())
	}
}

fn test_undo_redo_preserve_points_and_new_stroke_discards_redo() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	drawing := new_drawing(mut app)
	app.redraw()
	bounds := drawing.canvas.rect()
	x, y := bounds.x + 1, bounds.y + 1
	app.dispatch(vtk.Event{kind: .mouse, x: x, y: y, button: .left, pressed: true})
	app.dispatch(vtk.Event{kind: .mouse, x: x + 2, y: y, button: .left, pressed: true, motion: true})
	app.dispatch(vtk.Event{kind: .mouse, x: x + 2, y: y, button: .left})
	assert drawing.strokes.len == 1
	assert drawing.strokes[0].points == [Point{1, 1}, Point{3, 1}]
	undo := vtk.Event{key: int(`z`), ctrl: true}
	redo := vtk.Event{key: int(`y`), ctrl: true}
	app.dispatch(undo)
	assert drawing.strokes.len == 0
	app.dispatch(redo)
	assert drawing.strokes.len == 1
	assert drawing.strokes[0].points == [Point{1, 1}, Point{3, 1}]
	app.dispatch(vtk.Event{kind: .mouse, x: x, y: y + 1, button: .left, pressed: true})
	app.dispatch(undo)
	app.dispatch(vtk.Event{kind: .mouse, x: x + 1, y: y + 1, button: .left, pressed: true,
		motion: true})
	app.dispatch(vtk.Event{kind: .mouse, x: x + 1, y: y + 1, button: .left})
	app.dispatch(redo)
	assert drawing.strokes.len == 2
	assert drawing.strokes[0].points == [Point{1, 1}, Point{3, 1}]
	assert drawing.strokes[1].points == [Point{2, 2}]
}

fn send_pointer(mut app vtk.App, drawing &Drawing, point Point, pressed bool, motion bool) {
	bounds := drawing.canvas.rect()
	area := drawing.art_bounds(bounds)
	view := drawing.view(bounds)
	app.dispatch(vtk.Event{
		kind: .mouse
		x: area.x + point.x - view.x
		y: area.y + point.y - view.y
		button: .left
		pressed: pressed
		motion: motion
	})
}

fn click_cell(mut app vtk.App, drawing &Drawing, point Point) {
	send_pointer(mut app, drawing, point, true, false)
	send_pointer(mut app, drawing, point, false, false)
}

fn read_cell(drawing &Drawing, x int, y int) ArtCell {
	mut raster := Raster{}
	raster.render(vtk.Rect{x, y, 1, 1}, drawing.document(), none)
	return raster.cells[0]
}

fn test_shape_preview_cancels_and_commits_one_stroke_with_captured_release() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut drawing := new_drawing(mut app)
	drawing.tool_picker.set_value(int(ShapeTool.line))
	app.redraw()
	send_pointer(mut app, drawing, Point{1, 1}, true, false)
	send_pointer(mut app, drawing, Point{8, 1}, true, true)
	app.redraw()
	assert drawing.raster.cells[drawing.raster.area.w + 4].glyph == `#`
	assert drawing.strokes.len == 0
	assert !drawing.dirty()
	app.dispatch(vtk.Event{key: int(vtk.Key.escape)})
	app.redraw()
	assert drawing.raster.cells[drawing.raster.area.w + 4].glyph == ` `
	send_pointer(mut app, drawing, Point{9, 1}, false, false)
	assert drawing.strokes.len == 0
	send_pointer(mut app, drawing, Point{1, 2}, true, false)
	send_pointer(mut app, drawing, Point{90, 2}, false, false)
	assert drawing.strokes.len == 1
	assert drawing.strokes[0].points == [Point{1, 2}, Point{drawing.page.width - 1, 2}]
	app.dispatch(vtk.Event{key: int(`z`), ctrl: true})
	assert drawing.strokes.len == 0
	app.dispatch(vtk.Event{key: int(`y`), ctrl: true})
	assert drawing.strokes.len == 1
}

fn test_shape_presets_fit_the_drag_and_star_alternates_radii() {
	mut points := []Point{}
	shape_path(mut points, .triangle, 6, Point{20, 12}, Point{0, 0})
	assert points == [Point{10, 0}, Point{20, 12}, Point{0, 12}, Point{10, 0}]
	shape_path(mut points, .square, 6, Point{20, 12}, Point{0, 0})
	assert points == [Point{0, 2}, Point{20, 2}, Point{20, 12}, Point{0, 12}, Point{0, 2}]
	shape_path(mut points, .circle, 6, Point{0, 0}, Point{40, 20})
	assert points[0] == Point{20, 0}
	assert points.last() == points[0]
	assert points.contains(Point{40, 10})
	assert points.contains(Point{20, 20})
	shape_path(mut points, .polygon, 7, Point{0, 0}, Point{40, 20})
	assert points.len == 8
	shape_path(mut points, .star, 5, Point{0, 0}, Point{40, 20})
	assert points.len == 11
	assert points[0] == Point{20, 0}
	assert points[1].x < points[2].x
	assert points.last() == points[0]
}

fn test_draw_and_recolor_respect_original_margins() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.page = Page{width: 8, height: 5, left: 2, top: 1, right: 1, bottom: 1}
	drawing.ink = ArtCell{glyph: `@`, fg: 0x010203, bg: 0x040506}
	drawing.width.set_value(3)
	app.redraw()
	click_cell(mut app, drawing, Point{1, 1})
	assert drawing.strokes.len == 0
	click_cell(mut app, drawing, Point{2, 1})
	assert read_cell(drawing, 2, 1) == drawing.ink
	drawing.page = Page{width: 8, height: 5}
	assert read_cell(drawing, 1, 1) == ArtCell{}
	assert read_cell(drawing, 2, 0) == ArtCell{}
	drawing.width.set_value(1)
	drawing.mode_picker.set_value(int(InkMode.paint_fg))
	drawing.set_palette_color(0xabcdef)
	app.redraw()
	click_cell(mut app, drawing, Point{2, 1})
	assert read_cell(drawing, 2, 1) == ArtCell{glyph: `@`, fg: 0xabcdef, bg: 0x040506}
	drawing.mode_picker.set_value(int(InkMode.paint_bg))
	drawing.set_palette_color(0x123456)
	click_cell(mut app, drawing, Point{2, 1})
	assert read_cell(drawing, 2, 1) == ArtCell{glyph: `@`, fg: 0xabcdef, bg: 0x123456}
}

fn pick_swatch(mut app vtk.App, drawing &Drawing, index int) {
	app.redraw()
	palette := drawing.palette.rect()
	app.dispatch(vtk.Event{kind: .mouse, x: palette.x + index * 4, y: palette.y,
		button: .left, pressed: true})
}

fn test_palette_channel_switches_the_paint_brush() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.ink = ArtCell{glyph: `A`, fg: 0x123456, bg: 0x654321}
	app.redraw()
	click_cell(mut app, drawing, Point{1, 1})
	drawing.mode_picker.set_value(int(InkMode.paint_fg))
	drawing.bg_button.fire()
	pick_swatch(mut app, drawing, 4)
	click_cell(mut app, drawing, Point{1, 1})
	assert read_cell(drawing, 1, 1) == ArtCell{glyph: `A`, fg: 0x123456, bg: drawing.colors[4]}
	drawing.fg_button.fire()
	pick_swatch(mut app, drawing, 5)
	app.dispatch(vtk.Event{key: int(`L`)})
	assert read_cell(drawing, 1, 1) == ArtCell{glyph: `A`, fg: drawing.colors[5], bg: drawing.colors[4]}
}

fn test_pencil_paint_modes_keep_the_region_selected_for_recoloring() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	app.redraw()
	click_cell(mut app, drawing, Point{1, 1})
	click_cell(mut app, drawing, Point{2, 1})
	app.dispatch(vtk.Event{key: int(`s`)})
	send_pointer(mut app, drawing, Point{1, 1}, true, false)
	send_pointer(mut app, drawing, Point{2, 1}, false, false)
	assert drawing.selection() == vtk.Rect{1, 1, 2, 1}
	pencil := drawing.window.children().filter(it.kind == .menu && it.text() == 'Pencil')[0]
	mut paint_fg := pencil.children()[0]
	paint_fg.fire()
	pick_swatch(mut app, drawing, 4)
	mut paint_bg := pencil.children()[1]
	paint_bg.fire()
	pick_swatch(mut app, drawing, 5)
	for x in 1 .. 3 {
		assert read_cell(drawing, x, 1) == ArtCell{glyph: `#`, fg: drawing.colors[4], bg: drawing.colors[5]}
	}
	assert read_cell(drawing, 3, 1) == ArtCell{}
	assert drawing.interaction == .select
	assert drawing.selection() == vtk.Rect{1, 1, 2, 1}
}

fn test_insert_select_cut_and_paste_preserve_cells_across_windows() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	app.vim_set(true)
	mut first := new_drawing(mut app)
	first.ink = ArtCell{fg: 0x123456, bg: 0xfedcba}
	app.redraw()
	app.dispatch(vtk.Event{key: int(`i`)})
	assert first.interaction == .insert
	app.dispatch(vtk.Event{key: int(`A`)})
	app.dispatch(vtk.Event{key: int(`i`)})
	assert read_cell(first, 1, 0).glyph == `i`
	app.dispatch(vtk.Event{key: int(vtk.Key.escape)})
	assert first.interaction == .normal
	app.dispatch(vtk.Event{key: int(`h`)})
	assert first.caret == Point{1, 0}
	app.dispatch(vtk.Event{key: int(`s`)})
	send_pointer(mut app, first, Point{0, 0}, true, false)
	send_pointer(mut app, first, Point{1, 0}, true, true)
	send_pointer(mut app, first, Point{1, 0}, false, false)
	assert first.selection() == vtk.Rect{0, 0, 2, 1}
	app.dispatch(vtk.Event{key: int(`c`), ctrl: true})
	assert app.clipboard_text() == 'Ai'
	app.dispatch(vtk.Event{key: int(`x`), ctrl: true})
	assert read_cell(first, 0, 0) == ArtCell{}
	app.dispatch(vtk.Event{key: int(`z`), ctrl: true})
	assert read_cell(first, 0, 0).glyph == `A`

	mut second := new_drawing(mut app)
	second.page = Page{width: 4, height: 4, left: 1, right: 1}
	app.redraw()
	app.dispatch(vtk.Event{key: int(`i`)})
	click_cell(mut app, second, Point{2, 1})
	app.dispatch(vtk.Event{key: int(`v`), ctrl: true})
	assert read_cell(second, 2, 1) == ArtCell{glyph: `A`, fg: 0x123456, bg: 0xfedcba}
	assert read_cell(second, 3, 1) == ArtCell{}
	assert decode_drawing(encode_drawing(second.document()))! == second.document()
}

fn test_palette_edges_grid_and_ruler_use_canvas_coordinates() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	for position in [PalettePosition.top, .left, .bottom, .right] {
		drawing.place_palette(position)
		app.redraw()
		canvas := drawing.canvas.rect()
		palette := drawing.palette.rect()
		assert match position {
			.top { palette.y < canvas.y }
			.bottom { palette.y >= canvas.y + canvas.h }
			.left { palette.x < canvas.x }
			.right { palette.x >= canvas.x + canvas.w }
		}
		drawing.edit_bg = true
		app.dispatch(vtk.Event{kind: .mouse, x: palette.x, y: palette.y, button: .left, pressed: true})
		assert drawing.ink.bg == drawing.colors[0]
	}
	assert GridOptions{}.glyph(5, 3, false) == `┼`
	assert GridOptions{columns: 4, rows: 2, style: .braille}.glyph(4, 2, false) == `⡗`
	assert GridOptions{style: .braille}.glyph(5, 3, true) == `+`
	drawing.ruler = true
	drawing.page = Page{width: 100, height: 40}
	drawing.origin = Point{9, 12}
	app.redraw()
	click_cell(mut app, drawing, Point{11, 13})
	assert drawing.strokes.last().points == [Point{11, 13}]
	assert drawing.status.text().contains('Col 12 Row 14')
}

fn test_legacy_drawing_loads_and_exports_escaped_html_ansi_and_ascii() ! {
	legacy := '{"format":"vtk-drawing","version":2,"strokes":[{"rgb":16711680,"shape":"round","size":1,"erase":false,"points":[{"x":1,"y":0}]}]}'
	file := decode_drawing(legacy)!
	assert file.strokes[0].ink == ArtCell{glyph: `█`, fg: 0xff0000, bg: 0xff0000}
	mut colors := default_palette.clone()
	colors[0] = 0x123456
	doc := DrawingFile{
		page: Page{width: 5, height: 2}
		palette: colors
		strokes: [
			file.strokes[0],
			Stroke{patch: CellPatch{area: vtk.Rect{2, 0, 3, 1}, cells: [
				ArtCell{glyph: `<`, fg: 0x010203, bg: 0x040506},
				ArtCell{glyph: `&`, fg: 0x010203, bg: 0x040506},
				ArtCell{glyph: `>`, fg: 0x010203, bg: 0x040506},
			]}},
		]
	}
	assert decode_drawing(encode_drawing(doc))! == doc
	mut html := strings.new_builder(128)
	export_art(mut html, doc, ExportOptions{format: .html})!
	assert html.str().contains('<span style="color:#010203;background-color:#040506">&lt;&amp;&gt;</span>')
	mut ansi := strings.new_builder(128)
	export_art(mut ansi, doc, ExportOptions{ansi: true})!
	assert ansi.str().contains('\x1b[38;2;1;2;3;48;2;4;5;6m<&>\x1b[0m')
	mut plain := strings.new_builder(128)
	export_art(mut plain, doc, ExportOptions{utf8: false})!
	assert plain.str() == ' #<&>\n     \n'
}

fn test_paint_menus() {
	mut app := vtk.new_app()
	defer { app.fini() }
	drawing := new_drawing(mut app)
	app.redraw()
	snapshot := app.snapshot()
	assert !snapshot.contains('[New]')
	assert !snapshot.contains('[Open]')
	assert !snapshot.contains('[Save]')
	assert !snapshot.contains('[Quit]')
	menus := drawing.window.children().filter(it.kind == .menu)
	file := menus.filter(it.text() == 'File')[0]
	edit := menus.filter(it.text() == 'Edit')[0]
	assert drawing.window.text() == '[Untitled] - Paint'
	new_menu := file.children().filter(it.kind == .menu && it.text() == 'New')[0]
	assert new_menu.children().map(it.text()) == ['Drawing', 'ASCII icon (8x4)']
	assert file.children().any(it.kind == .menu && it.text() == 'Open Recent')
	export_menu := file.children().filter(it.kind == .menu && it.text() == 'Export')[0]
	assert export_menu.children().map(it.text()) == ['Canvas...', 'Layer...', 'Selection...']
	assert !file.children().any(it.text() == 'Page Settings...')
	assert edit.children().any(it.text() == 'Page Settings...' && it.data == i64(PaintAction.page))
	color := menus.filter(it.text() == 'Color')[0]
	assert color.children().map(it.text()) == ['Palette...']
	pencil := menus.filter(it.text() == 'Pencil')[0]
	items := pencil.children()
	assert items[3].kind == .separator
	assert items[4..].map(it.data) == [i64(PaintAction.draw), i64(PaintAction.erase),
		i64(PaintAction.select), i64(PaintAction.insert)]
	mut draw_item := items[4]
	mut erase_item := items[5]
	assert draw_item.text().starts_with('[x]')
	erase_item.fire()
	assert drawing.mode == .erase
	assert erase_item.text().starts_with('[x]') && draw_item.text().starts_with('[ ]')
	mut select_item := pencil.children().filter(it.text().contains('Select'))[0]
	select_item.fire()
	assert drawing.interaction == .select
	assert select_item.text().starts_with('[x]') && erase_item.text().starts_with('[ ]')
	select_item.fire()
	assert drawing.interaction == .brush
	assert erase_item.text().starts_with('[x]')
	draw_item.fire()
	assert draw_item.text().starts_with('[x]') && erase_item.text().starts_with('[ ]')
	help := menus.filter(it.text() == 'Help')[0]
	mut about := help.children().filter(it.text() == 'About')[0]
	app.after(0, fn (mut app vtk.App) {
		app.redraw()
		text := app.snapshot()
		assert text.contains('${app_info.name} version ${app_info.version}')
		assert text.contains(app_info.description)
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	about.fire()
}

fn submit_file_path(path string, mut app vtk.App) {
	app.after(0, fn [path] (mut app vtk.App) {
		picker := app.top_window() or { panic('missing file picker') }
		body := picker.children()[0].children()
		mut field := body[0].children()[1]
		mut accept := body.last().children()[0]
		field.set_text(path)
		accept.fire()
	})
}

fn test_open_reuses_blank_window_and_new_keeps_open_drawings() ! {
	directory := util.temp_dir(pattern: 'vtk-paint-open-')!
	defer { os.rmdir_all(directory) or {} }
	first_path := os.join_path(directory, 'first.vtkdraw')
	second_path := os.join_path(directory, 'second.vtkdraw')
	os.write_file(first_path, encode_drawing(DrawingFile{page: Page{width: 8, height: 4}}))!
	os.write_file(second_path, encode_drawing(DrawingFile{page: Page{width: 12, height: 6}}))!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.settings_file(os.join_path(directory, 'vtk.ini'))
	mut first := new_drawing(mut app)
	file := first.window.children().filter(it.kind == .menu && it.text() == 'File')[0]
	mut open := file.children().filter(it.data == i64(PaintAction.open) && it.kind == .menuitem)[0]
	submit_file_path(first_path, mut app)
	open.fire()
	assert first.path == first_path
	assert app.window_list() == [first.window]
	first.add_stroke([Point{1, 1}])
	submit_file_path(second_path, mut app)
	open.fire()
	assert app.window_list().len == 2
	second_window := app.top_window() or { panic('missing second drawing') }
	second := second_window.context[Drawing]() or { panic('missing second drawing context') }
	assert second.path == second_path
	assert second.page.width == 12
	assert first.path == first_path && first.page.width == 8
	assert first.dirty() && read_cell(first, 1, 1).glyph == `#`
	app.dispatch(vtk.Event{key: int(`i`)})
	assert second.interaction == .insert
	assert first.interaction == .brush
	mut create := file.children().filter(it.kind == .menu && it.text() == 'New')[0].children()[0]
	create.fire()
	assert app.window_list().len == 3
	new_window := app.top_window() or { panic('missing new drawing') }
	assert new_window.text() == '[Untitled] - Paint'
	assert first.dirty() && second.path == second_path
}

fn test_export_selection_crops_visible_layers_and_writes_cropped_page_header() ! {
	directory := util.temp_dir(pattern: 'vtk-paint-export-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, 'selection.ans')
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.page = Page{width: 8, height: 6, left: 1, top: 1}
	drawing.add_patch(vtk.Rect{1, 2, 3, 1}, [ArtCell{glyph: `A`}, ArtCell{glyph: `X`}, ArtCell{glyph: `Y`}])
	drawing.add_layer('Overlay')
	drawing.add_patch(vtk.Rect{2, 2, 1, 2}, [ArtCell{glyph: `B`, fg: 0x123456}, ArtCell{glyph: `C`, bg: 0x654321}])
	app.redraw()
	app.dispatch(vtk.Event{key: int(`s`)})
	send_pointer(mut app, drawing, Point{1, 2}, true, false)
	send_pointer(mut app, drawing, Point{2, 3}, false, false)
	app.after(0, fn [path] (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing export dialog') }
		assert dialog.text() == 'Export selection'
		body := dialog.children()[0].children()
		mut ansi := body[2]
		mut header := body[4]
		ansi.set_value(1)
		header.set_value(1)
		submit_file_path(path, mut app)
		mut apply := dialog.get_default_button() or { panic('missing export button') }
		apply.fire()
	})
	file := drawing.window.children().filter(it.kind == .menu && it.text() == 'File')[0]
	mut selection := file.children().filter(it.kind == .menu && it.text() == 'Export')[0].children()[2]
	selection.fire()
	exported := decode_text_art(os.read_file(path)!)!
	assert exported.page == Page{width: 2, height: 2}
	mut raster := Raster{}
	raster.render(exported.page.bounds(), exported, none)
	assert raster.cells == [ArtCell{glyph: `A`}, ArtCell{glyph: `B`, fg: 0x123456}, ArtCell{},
		ArtCell{glyph: `C`, bg: 0x654321}]
	assert drawing.selection() == vtk.Rect{1, 2, 2, 2}
}

fn test_import_reads_dimensions_unicode_and_ansi_foreground_and_background() ! {
	plain := open_art('{___}\r\né界\r\n\r\n', 'art.txt')!
	assert plain.from_text
	assert plain.file.page == Page{width: 5, height: 3}
	plain_patch := plain.file.strokes[0].patch or { panic('missing imported rows') }
	assert plain_patch.rows[1].map(it.glyph) == [`é`, `界`, rune(0)]

	source := '#!vtkdraw width=8 height=4 top=1 left=1\n\x1b[38;2;1;2;3;48:2::4:5:6mÉA\nB\x1b[0mC\x1b]0;ignored title\x07\x1b[2J'
	file := decode_text_art(source)!
	assert file.page == Page{width: 8, height: 4, top: 1, left: 1}
	mut raster := Raster{}
	raster.render(file.page.bounds(), file, none)
	assert raster.cells[0] == ArtCell{glyph: `É`, fg: 0x010203, bg: 0x040506}
	assert raster.cells[8] == ArtCell{glyph: `B`, fg: 0x010203, bg: 0x040506}
	assert raster.cells[9] == ArtCell{glyph: `C`}
	assert raster.cells[10] == ArtCell{}
	if _ := decode_text_art('#!vtkdraw width=2\nabc') {
		assert false, 'a short header width must not silently crop artwork'
	}
}

fn test_text_and_dos_export_preserve_cell_positions() ! {
	file := decode_text_art('#!vtkdraw width=5 height=2 left=1\n\x1b[38;2;0;0;170;48;2;255;255;85m█é界\x1b[0m\n' + 'e\xcc\x81')!
	mut ansi := strings.new_builder(128)
	export_art(mut ansi, file, ExportOptions{ansi: true, header: true})!
	reopened := decode_text_art(ansi.str())!
	assert reopened.page == file.page
	mut raster := Raster{}
	raster.render(file.page.bounds(), reopened, none)
	assert raster.cells[0] == ArtCell{glyph: `█`, fg: 0x0000aa, bg: 0xffff55}
	assert raster.cells[2].glyph == `界` && raster.cells[3].glyph == 0
	assert raster.cells[5].cluster == 'e\xcc\x81'
	mut plain := strings.new_builder(32)
	export_art(mut plain, file, ExportOptions{})!
	assert plain.str() == '█é界 \ne\xcc\x81    \n'
	mut ascii := strings.new_builder(32)
	export_art(mut ascii, file, ExportOptions{utf8: false})!
	assert ascii.str() == '#??  \ne    \n'
	mut dos := strings.new_builder(32)
	export_art(mut dos, file, ExportOptions{format: .dos})!
	assert dos.len == 20
	assert []u8(dos)[..8] == [u8(0xdb), 0xe1, 0x82, 0xe1, `?`, 0xe1, ` `, 0xe1]
}

fn test_layers_hold_imports_and_composite_selected_color_channels() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.ink = ArtCell{glyph: `A`, fg: 0xffffff, bg: 0x101010}
	app.redraw()
	click_cell(mut app, drawing, Point{0, 0})
	click_cell(mut app, drawing, Point{1, 0})
	dir := util.temp_dir(pattern: 'vtk-import-')!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'overlay.txt')
	os.write_file(path, ' B')!
	import_art(mut drawing, path)!
	assert drawing.layers.len == 2
	assert drawing.layers[drawing.active_layer_index()].name == 'overlay.txt'
	assert read_cell(drawing, 0, 0).glyph == `A`
	assert read_cell(drawing, 1, 0).glyph == `B`
	drawing.move_layer(-1)
	assert read_cell(drawing, 1, 0).glyph == `A`
	drawing.move_layer(1)
	drawing.interaction = .select
	drawing.anchor = Point{0, 0}
	drawing.caret = Point{1, 0}
	drawing.set_palette_color(0x010203)
	drawing.edit_bg = true
	drawing.set_palette_color(0x040506)
	assert read_cell(drawing, 0, 0) == ArtCell{glyph: `A`, fg: 0x010203, bg: 0x040506}
	assert read_cell(drawing, 1, 0) == ArtCell{glyph: `B`, fg: 0x010203, bg: 0x040506}
	drawing.custom_palettes = [NamedPalette{'My colors', dos_palette.clone()}]
	assert decode_drawing(encode_drawing(drawing.document()))! == drawing.document()
	drawing_action(mut drawing, .layer_visibility, mut app)
	assert read_cell(drawing, 1, 0) == ArtCell{glyph: `A`, fg: 0xffffff, bg: 0x101010}
}

fn test_center_page_and_panning_keep_page_coordinates() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.page = Page{width: 8, height: 6}
	app.redraw()
	assert drawing.palette_position == .bottom
	drawing_action(mut drawing, .center_page, mut app)
	view := drawing.view(drawing.canvas.rect())
	assert view.x < 0 && view.y < 0
	assert view.w + 2 * view.x in [8, 9]
	assert view.h + 2 * view.y in [6, 7]
	app.redraw()
	click_cell(mut app, drawing, Point{-1, 0})
	assert drawing.strokes.len == 0
	click_cell(mut app, drawing, Point{2, 3})
	assert drawing.strokes[0].points == [Point{2, 3}]
	drawing.pan(-1000, -1000, mut app)
	view_at_edge := drawing.view(drawing.canvas.rect())
	assert view_at_edge.x == 1 - view_at_edge.w
	assert view_at_edge.y == 1 - view_at_edge.h
}

fn test_fill_rectangle_and_ellipse_and_resize_pencil_with_keys() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.tool_picker.set_value(int(ShapeTool.rectangle))
	drawing.fill_toggle.set_value(1)
	app.redraw()
	send_pointer(mut app, drawing, Point{1, 1}, true, false)
	send_pointer(mut app, drawing, Point{14, 5}, false, false)
	assert read_cell(drawing, 12, 3).glyph == `#`
	assert read_cell(drawing, 8, 6) == ArtCell{}
	assert drawing.strokes.last().filled
	drawing.tool_picker.set_value(int(ShapeTool.ellipse))
	app.redraw()
	send_pointer(mut app, drawing, Point{16, 1}, true, false)
	send_pointer(mut app, drawing, Point{30, 5}, false, false)
	assert read_cell(drawing, 23, 3).glyph == `#`
	assert read_cell(drawing, 16, 1) == ArtCell{}
	assert read_cell(drawing, 30, 3).glyph == `#`
	drawing.tool_picker.set_value(int(ShapeTool.freehand))
	drawing.tip_picker.set_value(int(PencilShape.square))
	drawing.width.set_value(3)
	drawing.height.set_value(2)
	app.dispatch(vtk.Event{key: int(`+`)})
	assert drawing.tip_width == 4 && drawing.tip_height == 3
	app.dispatch(vtk.Event{key: int(`-`)})
	drawing.caret = Point{10, 9}
	app.dispatch(vtk.Event{key: int(`l`)})
	assert drawing.caret == Point{11, 9}
	assert read_cell(drawing, 11, 9) == ArtCell{}
	app.dispatch(vtk.Event{key: int(`H`)})
	assert drawing.caret == Point{10, 9}
	width, height := drawing.strokes.last().tip_span()
	assert width == 3 && height == 2
	assert read_cell(drawing, 12, 10).glyph == `#`
	assert read_cell(drawing, 12, 11) == ArtCell{}
}

fn test_escape_from_insert_always_enters_normal_and_grid_apply_stays_open() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	app.redraw()
	app.dispatch(vtk.Event{key: int(`i`)})
	mut input := vtk.Input{}
	for event in input.feed('\x1b[27u') { app.dispatch(event) }
	assert drawing.interaction == .normal
	assert drawing.strokes.len == 0
	app.dispatch(vtk.Event{key: int(`l`)})
	assert drawing.caret == Point{1, 0}
	assert drawing.strokes.len == 0
	app.dispatch(vtk.Event{key: int(`l`), shift: true})
	assert drawing.interaction == .normal
	assert drawing.caret == Point{2, 0}
	assert read_cell(drawing, 1, 0).glyph == `#`

	app.after(0, fn [drawing] (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing grid dialog') }
		assert dialog.text() == 'Grid settings'
		body := dialog.children()[0].children()
		mut columns := body[1]
		columns.set_value(11)
		commands := body.last().children()
		mut apply := commands[0]
		apply.fire()
		assert drawing.grid_options.columns == 11
		assert !dialog.is_closed()
		mut close := commands[1]
		assert close.text() == 'Close'
		close.fire()
	})
	grid_settings(mut drawing, mut app)
	assert drawing.grid
}

fn test_layers_sidebar_selects_and_operates_on_the_active_layer() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	app.redraw()
	wide := drawing.canvas.rect().w
	assert drawing.layer_panel.panel.hidden
	view := drawing.window.children().filter(it.kind == .menu && it.text() == 'View')[0]
	mut toggle := view.children().filter(it.text() == 'Layers')[0]
	toggle.fire()
	app.redraw()
	canvas := drawing.canvas.rect()
	assert drawing.layer_panel.panel.rect().x >= canvas.x + canvas.w
	assert canvas.w < wide
	assert drawing.layer_panel.delete.disabled

	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Add layer dialog') }
		mut ok := dialog.get_default_button() or { panic('missing Add layer action') }
		ok.fire()
	})
	mut add := drawing.layer_panel.panel.children()[3].children()[0]
	add.fire()
	app.redraw()
	assert drawing.layer_panel.list.table_cell(0, 1) == 'Layer 2'
	assert drawing.layer_panel.list.get_value() == 0
	row := drawing.layer_panel.list.table_cell_rect(1, 1)
	app.dispatch(vtk.Event{kind: .mouse, x: row.x, y: row.y, button: .left, pressed: true})
	assert drawing.active_layer == 0
	assert !drawing.layer_panel.up.disabled
	drawing.layer_panel.up.fire()
	assert drawing.layer_panel.list.table_cell(0, 1) == 'Layer 1'
	assert drawing.layer_panel.list.get_value() == 0
	drawing.layer_panel.down.fire()
	assert drawing.layer_panel.list.table_cell(1, 1) == 'Layer 1'

	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Delete layer dialog') }
		mut yes := dialog.get_default_button() or { panic('missing Delete layer confirmation') }
		yes.fire()
	})
	drawing.layer_panel.delete.fire()
	assert drawing.layers.len == 1
	assert drawing.layer_panel.list.table_cell(0, 1) == 'Layer 2'
	assert drawing.layer_panel.delete.disabled
	toggle.fire()
	app.redraw()
	assert drawing.layer_panel.panel.hidden
	assert drawing.canvas.rect().w == wide
}

fn test_merge_visible_layer_copies_rendered_coverage_and_keeps_sources() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.ink = ArtCell{glyph: `A`}
	drawing.add_stroke([Point{0, 0}, Point{1, 0}])
	drawing.add_layer('Hidden')
	drawing.ink = ArtCell{glyph: `H`}
	drawing.add_stroke([Point{2, 0}])
	drawing_action(mut drawing, .layer_visibility, mut app)
	drawing.add_layer('Foreground')
	drawing.ink = ArtCell{}
	drawing.add_stroke([Point{1, 0}])
	drawing.mode = .paint_fg
	drawing.ink = ArtCell{fg: 0xabcdef}
	drawing.add_stroke([Point{0, 0}])
	drawing.add_stroke([Point{2, 0}, Point{3, 0}])
	drawing.undone << drawing.strokes.last()
	drawing_layer_count := drawing.layers.len
	before := drawing.layers.clone()
	drawing_action(mut drawing, .layer_panel, mut app)
	drawing.layer_panel.merge.fire()
	assert drawing.layers.len == drawing_layer_count + 1
	assert drawing.layers[..drawing_layer_count] == before
	assert drawing.layers.last().name == 'Merged Visible'
	assert drawing.active_layer == drawing.layers.last().id
	assert drawing.undone.len == 0

	mut raster := Raster{}
	raster.render_layer(vtk.Rect{0, 0, 4, 1}, drawing.strokes, drawing.active_layer)
	assert raster.cells[0] == ArtCell{glyph: `A`, fg: 0xabcdef}
	assert raster.cells[1] == ArtCell{}
	assert raster.cells[2] == ArtCell{fg: 0xabcdef, coverage: .foreground}
	assert raster.cells[3] == ArtCell{fg: 0xabcdef, coverage: .foreground}
	assert decode_drawing(encode_drawing(drawing.document()))! == drawing.document()
}

fn test_layer_checkboxes_and_active_only_view_keep_export_scopes_separate() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	drawing.page = Page{width: 3, height: 1}
	drawing.ink = ArtCell{glyph: `A`}
	drawing.add_stroke([Point{0, 0}])
	top_id := drawing.add_layer('Top')
	drawing.ink = ArtCell{glyph: `B`}
	drawing.add_stroke([Point{1, 0}])
	drawing_action(mut drawing, .layer_panel, mut app)
	app.redraw()
	checkbox := drawing.layer_panel.list.table_cell_rect(1, 0)
	click := vtk.Event{kind: .mouse, x: checkbox.x, y: checkbox.y, button: .left, pressed: true}
	app.dispatch(click)
	assert drawing.active_layer == top_id
	assert drawing.layer_panel.list.table_cell(1, 0) == '[ ]'
	app.redraw()
	assert drawing.raster.cells[0].glyph == ` `
	app.dispatch(vtk.Event{key: int(vtk.Key.space)})
	assert drawing.layer_panel.list.table_cell(0, 0) == '[ ]'
	app.dispatch(vtk.Event{key: int(vtk.Key.space)})
	app.dispatch(click)
	assert drawing.layers.all(it.visible)
	drawing.layer_panel.active_only.set_value(1)
	app.redraw()
	assert drawing.raster.cells.map(it.glyph) == [` `, `B`, ` `]
	assert drawing.layers.all(it.visible)

	mut full := strings.new_builder(4)
	export_art(mut full, export_document(drawing, false), ExportOptions{})!
	assert full.str() == 'AB \n'
	drawing.toggle_layer_visibility(1)
	mut single := strings.new_builder(4)
	export_art(mut single, export_document(drawing, true), ExportOptions{})!
	assert single.str() == ' B \n'
	assert !drawing.layers[1].visible
}

fn test_rename_all_layers_validates_and_keeps_stacking_order() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	id := drawing.add_layer('Top')
	drawing_action(mut drawing, .layer_panel, mut app)
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing rename dialog') }
		body := dialog.children()[0].children()
		mut editor := body[1]
		assert editor.text() == 'Top\nLayer 1'
		mut apply := dialog.get_default_button() or { panic('missing Apply button') }
		editor.set_text('One name')
		apply.fire()
		assert !dialog.is_closed()
		editor.set_text('Ink\nPaper')
		apply.fire()
	})
	mut rename := drawing.layer_panel.panel.children()[3].children()[1]
	rename.fire()
	assert drawing.layers.map(it.name) == ['Paper', 'Ink']
	assert drawing.active_layer == id
}

fn test_zero_returns_to_page_origin_but_types_a_digit_in_insert() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut drawing := new_drawing(mut app)
	app.redraw()
	drawing.pan(-10, 5, mut app)
	assert drawing.origin == Point{-10, 5}
	app.dispatch(vtk.Event{key: int(`0`)})
	assert drawing.origin == Point{}
	app.dispatch(vtk.Event{key: int(`i`)})
	app.dispatch(vtk.Event{key: int(`0`)})
	assert read_cell(drawing, 0, 0).glyph == `0`
}

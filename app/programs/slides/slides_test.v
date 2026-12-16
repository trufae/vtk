module slides

import io.util
import os
import vtk

fn test_parse_chart() {
	text := 'columns|Revenue\n|Q1|Q2|Q3|Q4\nRevenue|12|18|15|24\nPlan|10|14|18|20'
	data := parse_chart(text)
	assert data.kind == 'columns'
	assert data.title == 'Revenue'
	assert data.labels == ['Q1', 'Q2', 'Q3', 'Q4']
	assert data.names == ['Revenue', 'Plan']
	assert data.series.len == 2
	assert data.series[0] == [12.0, 18.0, 15.0, 24.0]
	assert data.series[1] == [10.0, 14.0, 18.0, 20.0]
}

fn test_parse_single_series_chart() {
	data := parse_chart('lines\nJan,10\nFeb,20\nMar,15')
	assert data.kind == 'lines'
	assert data.labels == ['Jan', 'Feb', 'Mar']
	assert data.names == ['Value']
	assert data.series[0] == [10.0, 20.0, 15.0]
}

fn test_transition_preferences() {
	assert parse_prefs('transition = 0').transition == SlideTransition.none
	assert parse_prefs('# Slides preferences\n\ntransition = 1').transition == SlideTransition.slide
	assert parse_prefs('transition = 2').transition == SlideTransition.fade
	assert parse_prefs('transition = 3').transition == SlideTransition.cube
	assert parse_prefs('transition = 1\ntransition = 2').transition == SlideTransition.slide
	for value in ['', '4', '-1', '99', '2fade', '4294967298'] {
		assert parse_prefs('transition = ${value}').transition == SlideTransition.none
	}
	assert transition_label(.slide) == 'Slide'
	assert transition_label(.cube) == 'Cube'
	assert !parse_prefs('transition = 3').auto_fit_titles
	assert parse_prefs('auto_fit_titles = 1\ntransition = invalid').auto_fit_titles
}

fn test_title_auto_fit_is_opt_in_and_saved_separately_from_the_deck() ! {
	home := util.temp_dir(pattern: 'vtk-slides-settings-')!
	defer { os.rmdir_all(home) or {} }
	home_key := $if windows { 'USERPROFILE' } $else { 'HOME' }
	old_home := os.getenv_opt(home_key)
	os.setenv(home_key, home, true)
	defer {
		if value := old_home { os.setenv(home_key, value, true) } else { os.unsetenv(home_key) }
	}
	os.write_file(prefs_file(), 'transition = 3\n')!
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := open_deck_window(mut app, '', [Slide{body: '<!-- vtk:title-font arcade -->\n# AB CD\nBody'}])
	original := deck.text()
	mut screen := vtk.Screen{}
	screen.resize(32, 16)
	area := vtk.Rect{0, 0, 32, 16}
	deck.draw_presentation_slide(mut screen, area, 0)
	assert screen.snapshot().split_into_lines()[11].contains('Body')
	app.after(0, fn (mut app vtk.App) {
		app.dispatch(vtk.Event{key: int(vtk.Key.tab)})
		assert (app.focused_ctl() or { panic('missing checkbox') }).text().contains('Auto-fit')
		app.dispatch(vtk.Event{key: int(vtk.Key.space)})
		dialog := app.top_window() or { panic('missing settings') }
		app.set_focus(dialog.get_default_button() or { panic('missing OK') })
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	settings_dialog(mut deck, mut app)
	assert deck.prefs.auto_fit_titles && deck.prefs.transition == .cube
	assert load_prefs() == deck.prefs
	assert deck.text() == original && !deck.dirty
	deck.draw_presentation_slide(mut screen, area, 0)
	assert screen.snapshot().split_into_lines()[6].contains('Body')
}

fn slides_test_launcher(mut app vtk.App) {
	app.invalidate()
}

fn test_transition_hook_runs() {
	mut app := vtk.new_app()
	app.register('test', slides_test_launcher)
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	deck.slides = [Slide{
			id:   1
			body: '# Alpha'
		}, Slide{
			id:   2
			body: '# Beta'
	}]
	deck.prefs.transition = .fade
	deck.presentation = app.window('Presentation', 40, 12)
	deck.start_transition(1, mut app)
	assert deck.transition_active
	for _ in 0 .. 20 {
		app.step(30)
	}
	assert !deck.transition_active
	assert deck.presentation_index == 1
	app.fini()
}

fn test_transition_render() {
	mut app := vtk.new_app()
	defer { app.fini() }
	window := app.window('Slides', 40, 12)
	for transition in [SlideTransition.slide, .fade, .cube] {
		for step in [0, 4, 8, 12, 15] {
			mut deck := new_deck_state(window)
			deck.slides = [Slide{
					id:   1
					body: '# Alpha\n\nFirst slide body'
				}, Slide{
					id:   2
					body: '# Beta'
			}]
			deck.prefs.transition = transition
			deck.transition_active = true
			deck.transition_to = 1
			deck.transition_step = step
			mut screen := vtk.Screen{}
			screen.resize(60, 18)
			deck.draw_transition(mut screen, vtk.Rect{0, 0, 60, 18})
			image := screen.snapshot()
			assert image.len > 0
			if step == 0 {
				assert image.contains('First slide body')
			}
		}
	}
}

fn test_cube_turn_projects_both_faces_and_reverses() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	deck.slides = [
		Slide{body: '<!-- vtk:background #cc0000 -->\n**AAAAAAAAAAAA**\n界界界界界界界界界界界界'},
		Slide{body: '<!-- vtk:background #0000cc -->\n**BBBBBBBBBBBB**'},
	]
	deck.prefs.transition = .cube
	deck.start_transition(1, mut app)
	mut screen := vtk.Screen{}
	screen.resize(72, 22)
	area := vtk.Rect{4, 2, 64, 18}
	deck.transition_step = transition_frames / 4
	deck.draw_transition(mut screen, area)
	quarter := screen.cell_snapshot()
	center := 11 * 72 + 36
	assert vtk.color_as_rgb(quarter[center].bg) >> 16 > 128
	assert quarter.any(it.glyph == '界')
	for i, cell in quarter {
		if cell.glyph == '界' {
			assert i % 72 < 71 && quarter[i + 1].continuation
		}
		if cell.continuation {
			assert i % 72 > 0 && quarter[i - 1].glyph == '界'
		}
	}

	deck.transition_step = transition_frames / 2
	deck.draw_transition(mut screen, area)
	cells := screen.cell_snapshot()
	left, right := cells[center - 1].bg, cells[center].bg
	assert vtk.color_as_rgb(left) >> 16 > 128
	assert vtk.color_as_rgb(right) & 255 > 128
	assert cells.any(it.glyph == 'A' && it.attr & vtk.bold != 0)
	assert cells.any(it.glyph == 'B' && it.attr & vtk.bold != 0)
	// Both faces meet at full height and taper toward the outer edges.
	for row in [2, 19] {
		assert cells[row * 72 + 35].bg == left && cells[row * 72 + 36].bg == right
		assert cells[row * 72 + 12].bg == slide_background()
		assert cells[row * 72 + 59].bg == slide_background()
	}
	assert cells[center - 24].bg == left && cells[center + 23].bg == right
	deck.finish_transition(mut app)
	deck.start_transition(0, mut app)
	deck.transition_step = 3 * transition_frames / 4
	deck.draw_transition(mut screen, area)
	assert screen.cell_snapshot() == quarter

	screen.resize(33, 9)
	deck.draw_transition(mut screen, vtk.Rect{0, 0, 33, 9})
	resized := screen.snapshot()
	assert resized.contains('A') && resized.contains('B')
	deck.finish_transition(mut app)
	assert deck.presentation_index == 0
}

fn test_parse_shapes_with_colors() {
	area := vtk.Rect{0, 0, 100, 50}
	rect := parse_shape('rect 10 20 40 30 #ff8800', area, vtk.cyan) or {
		panic('missing rectangle')
	}
	assert rect.kind == 'rect'
	assert rect.a == 10
	assert rect.b == 10
	assert rect.c == 40
	assert rect.d == 15
	assert rect.color == vtk.color_rgb(255, 136, 0)
	line := parse_shape('line 0 100 100 100 #00ff00', area, vtk.cyan) or {
		panic('missing line')
	}
	assert line.kind == 'line'
	assert line.b == 49
	assert line.d == 49
	assert line.color == vtk.color_rgb(0, 255, 0)
}

fn test_deck_roundtrip() {
	slides := [Slide{
		id:    1
		body:  '# One'
		notes: 'Only the speaker sees this.'
	}, Slide{
		id:    2
		body:  '# Two\n\n```slide\nrect 10 10 20 20 #59adff\n```'
		notes: 'Second note.\n${hidden_slide_marker}'
		hidden: true
	}, Slide{
		id:   3
		body: '# Three\n\n${hidden_slide_marker}'
	}]
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	deck.slides = slides
	text := deck.text()
	assert text.contains('<!-- slide -->')
	parsed := parse_deck(text)
	assert parsed.len == 3
	assert parsed[0].body == '# One'
	assert parsed[0].notes == 'Only the speaker sees this.'
	assert !parsed[0].hidden
	assert parsed[1].body == '# Two\n\n```slide\nrect 10 10 20 20 #59adff\n```'
	assert parsed[1].notes == 'Second note.\n${hidden_slide_marker}' && parsed[1].hidden
	assert parsed[2].body == slides[2].body && !parsed[2].hidden
}

fn test_slide_workspace_can_edit_source_and_return_to_preview() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	app.redraw()
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	assert deck.canvas.has_focus() && deck.editor.hidden && deck.notes.hidden
	assert app.snapshot().contains('Press F5 to present.')
	app.dispatch(vtk.Event{kind: .key, key: `e`, ctrl: true})
	assert deck.editor.has_focus() && deck.canvas.hidden && deck.editor.markdown_mode() == .source
	deck.editor.replace_range(0, deck.editor.text().len, '# Updated title')
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.escape)})
	app.redraw()
	assert deck.canvas.has_focus() && app.snapshot().contains('Updated title')
}

fn test_edit_text_shows_and_saves_literal_markdown_image_paths() ! {
	dir := util.temp_dir(pattern: 'vtk-image-path-')!
	defer { os.rmdir_all(dir) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	path := os.join_path(dir, 'pictures.md')
	empty_caption := '![](photo_one_(1).png) {mode=ascii_color}'
	captioned := '![Map](folder/map_2.png)'
	body := '# Photos\n\n${empty_caption}\n${captioned}'
	mut deck := open_deck_window(mut app, path, [Slide{body: body}])
	deck.action(.edit_text, mut app)
	app.redraw()
	assert app.snapshot().contains(empty_caption)
	assert app.snapshot().contains(captioned)
	assert deck.editor.text() == body && !deck.dirty
	start := body.index('photo_one') or { panic('missing image path') }
	assert deck.editor.replace_range(start, start + 'photo_one'.len, 'photo_two')
	assert deck.save(false, mut app)
	expected := body.replace('photo_one', 'photo_two')
	assert os.read_file(path)! == expected + '\n'
	deck.load_text(read_deck_file(path)!, 0, mut app)
	assert deck.editor.text() == expected
	assert deck.slides[0].body == expected
}

fn test_blank_final_slide_and_fenced_separator_roundtrip() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	body := '# Example\n\n```html\n<!-- slide -->\n<!-- vtk:speaker-notes -->\n```'
	deck.slides = [Slide{id: 1, body: body, notes: 'Quote:\n<!-- slide -->'}, Slide{id: 2}]
	parsed := parse_deck(deck.text())
	assert parsed.len == 2
	assert parsed[0].body == body
	assert parsed[0].notes == deck.slides[0].notes
	assert parsed[1].body == ''
}

fn test_incomplete_fence_cannot_hide_following_slides_or_notes() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	body := '# Draft\n\n```text\nstill typing'
	notes := 'Keep this example:\n<!-- /vtk:speaker-notes -->'
	deck.slides = [Slide{id: 1, body: body, notes: notes}, Slide{id: 2, body: '# Next slide'}]
	parsed := parse_deck(deck.text())
	assert parsed.len == 2
	assert parsed[0].body == body && parsed[0].notes == notes
	assert parsed[1].body == '# Next slide'
}

fn check_deck_without_reload_prompt(mut deck Deck, mut app vtk.App) {
	hook := app.after(0, fn (mut _ vtk.App) { panic('unexpected reload prompt') })
	deck.check_for_reload(mut app)
	app.cancel_hook(hook)
}

fn test_open_deck_offers_to_reload_external_markdown_edits() {
	path := os.join_path(os.temp_dir(), 'vtk-slides-reload-${os.getpid()}.md')
	defer { os.rm(path) or {} }
	os.write_file(path, '# First\n${slide_separator}\n# Original\n') or { panic(err) }
	mut app := vtk.new_app()
	defer { app.fini() }
	open_file(mut app, path)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	deck.select(1, mut app)
	deck.change_text(.body, '# Unsaved', mut app)
	changed := '# First\n${slide_separator}\n# External\n'
	present_slide(mut deck, 1, false, mut app)
	os.write_file(path, changed) or { panic(err) }
	check_deck_without_reload_prompt(mut deck, mut app)
	deck.stop_presentation(mut app)
	app.after(1050, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing reload prompt') }
		assert dialog.text() == 'Reload slides?'
		app.redraw()
		assert app.snapshot().contains('Reloading will discard unsaved changes.')
		mut keep_editing := dialog.children()[0].children().last().children()[0]
		keep_editing.fire()
	})
	for _ in 0 .. 25 {
		app.step(60)
		if deck.declined_file_text != none { break }
	}
	assert deck.declined_file_text == ?string(changed)
	check_deck_without_reload_prompt(mut deck, mut app)
	assert deck.dirty && deck.slides[1].body == '# Unsaved'
	app.after(0, fn (mut app vtk.App) {
		mut dialog := app.top_window() or { panic('missing overwrite prompt') }
		assert dialog.text() == 'Overwrite slides?'
		app.close(mut dialog)
	})
	assert !deck.save(false, mut app)
	assert (os.read_file(path) or { panic(err) }) == changed

	os.write_file(path, '# First\n${slide_separator}\n${hidden_slide_marker}\n# Updated\n') or { panic(err) }
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing reload prompt') }
		assert dialog.text() == 'Reload slides?'
		mut reload := dialog.children()[0].children().last().children()[1]
		reload.fire()
	})
	deck.check_for_reload(mut app)
	assert deck.current == 1 && deck.editor.text() == '# Updated'
	assert deck.slides[1].hidden && !deck.dirty && deck.undo_stack.len == 0
	deck.change_text(.body, '# Saved in Slides', mut app)
	assert deck.save(false, mut app)
	check_deck_without_reload_prompt(mut deck, mut app)
	assert deck.slides[1].body == '# Saved in Slides' && !deck.dirty
	app.close(mut deck.window)
	app.step(0)
	assert deck.reload_hook == 0
}

fn test_deck_undo_crosses_slide_edits_and_reordering() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	first := deck.slides[0]
	deck.change_text(.body, '# Revised', mut app)
	deck.select(1, mut app)
	deck.move(-1, mut app)
	deck.delete_slide(mut app)
	assert deck.slides.len == 2
	deck.undo_deck(mut app)
	assert deck.slides.len == 3 && deck.slides[1].body == '# Revised'
	deck.undo_deck(mut app)
	assert deck.slides[0].body == '# Revised'
	deck.undo_deck(mut app)
	assert deck.slides[0].body == first.body && !deck.dirty
	deck.redo_deck(mut app)
	assert deck.slides[0].body == '# Revised' && deck.dirty
}

fn test_hide_and_show_slide_from_menu() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	mut visibility := deck.visibility_item or { panic('missing slide menu command') }
	assert visibility.text() == 'Hide slide'
	deck_action(mut visibility, mut app)
	app.redraw()
	assert deck.slides[0].hidden && deck.dirty
	assert deck.thumbnails.len == 3 && app.snapshot().contains('1 · Hidden')
	assert visibility.text() == 'Show slide'
	deck.undo_deck(mut app)
	assert !deck.slides[0].hidden && !deck.dirty
	deck.redo_deck(mut app)
	assert deck.slides[0].hidden && deck.dirty
	deck_action(mut visibility, mut app)
	assert !deck.slides[0].hidden && visibility.text() == 'Hide slide'
}

fn test_light_background_and_gradient_fill_render() {
	mut screen := vtk.Screen{}
	screen.resize(20, 10)
	mut cache := ImageCache{}
	body := with_background('# Cover\n\n```slide\nfillrect 0 40 100 60 #ff0000 gradient #0000ff\n```',
		vtk.color_rgb(255, 255, 255))
	draw_slide(mut screen, vtk.Rect{0, 0, 20, 10}, body, SlidePaint{cache: &cache})
	cells := screen.cell_snapshot()
	assert cells[21].bg == vtk.color_rgb(255, 255, 255)
	assert cells[4 * 20 + 1].bg == vtk.color_rgb(255, 0, 0)
	assert cells[7 * 20 + 1].bg == vtk.color_rgb(0, 0, 255)
	assert screen.snapshot().split_into_lines()[1].contains_any('█▀▄▘▝▖▗')
	screen.fill(vtk.Rect{0, 0, 20, 10}, ` `, vtk.white, vtk.black)
	draw_fill(mut screen, vtk.Rect{0, 0, 20, 10}, slide_fill('gradient', vtk.red, vtk.blue), true)
	filled := screen.cell_snapshot()
	assert filled[0].bg == vtk.black
	assert filled[10].bg == vtk.color_rgb(205, 0, 0)
}

fn test_two_column_template_renders_side_by_side() {
	mut screen := vtk.Screen{}
	screen.resize(52, 16)
	mut cache := ImageCache{}
	template := layout_templates().filter(it.name == 'Two columns')[0]
	draw_slide(mut screen, vtk.Rect{0, 0, 52, 16}, template.slides[0].body, SlidePaint{cache: &cache})
	assert screen.snapshot().split_into_lines().any(it.contains('First idea') && it.contains('Second idea'))
	for preset in deck_templates() {
		assert preset.slides.len > 1
		assert plain_title(preset.slides[0].body) == preset.name
	}
}

fn test_drag_and_resize_objects_from_workspace() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	deck.add_object('fillrect 58 22 36 42 #0e7490 checker #67e8f9', mut app)
	app.redraw()
	before := deck.slides[0].body
	area := slide_interior(workspace_area(deck.canvas), true)
	object := deck.workspace.objects(before, area).last()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: object.bounds.x + 1, y: object.bounds.y + 1}
	move := vtk.Event{...press, x: press.x - 4, y: press.y + 1, motion: true, alt: true}
	app.dispatch(press)
	app.dispatch(move)
	assert deck.slides[0].body == before
	app.dispatch(vtk.Event{...move, pressed: false, motion: false})
	moved := deck.slides[0].body
	assert moved != before && moved.contains('checker #67e8f9')
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.left), shift: true})
	assert deck.slides[0].body != moved
	deck.undo_deck(mut app)
	assert deck.slides[0].body == moved
	deck.undo_deck(mut app)
	assert deck.slides[0].body == before
	image := positioned_image('image 10 5 80 90 ![Chart](image (1).png)', area) or { panic('missing image') }
	assert image.link.path == 'image (1).png'
}

fn test_chart_grid_serializes_to_editable_chart_block() {
	cells := [['Category', 'Jan', 'Feb'], ['Revenue', '-4.5', '12'], ['Plan', '8', '9']]
	block := chart_data_text('lines', 'Monthly results', cells) or { panic(err) }
	charts := slide_charts('# Results\n\n${block}\n\nSource: planning grid')
	assert charts.len == 1 && charts[0].first == 2
	assert charts[0].data.kind == 'lines' && charts[0].data.title == 'Monthly results'
	assert charts[0].data.labels == ['Jan', 'Feb']
	assert charts[0].data.series[0] == [-4.5, 12.0]
	mut screen := vtk.Screen{}
	screen.resize(52, 16)
	mut cache := ImageCache{}
	draw_slide(mut screen, vtk.Rect{0, 0, 52, 16}, block, SlidePaint{cache: &cache})
	assert screen.snapshot().contains('Monthly results')
	assert screen.snapshot().contains('■ Revenue')
}

fn test_image_layers_order_images_with_text_and_shapes() {
	white := vtk.raster_image([u8(255), 255, 255], 1, 1, .rgb8) or { panic(err) }
	mut cache := ImageCache{entries: {'white.png': white}}
	area := vtk.Rect{0, 0, 8, 4}
	shape := '```slide\nline 0 25 100 25 #ff0000\n```'
	for layer in [ImageLayer.back, .normal, .front] {
		mut screen := vtk.Screen{}
		screen.resize(area.w, area.h)
		body := shape + '\n```slide\nimage 0 0 100 100 ![](white.png) {mode=ascii layer=${layer}}\n```\nText'
		render_slide_body(mut screen, area, body, SlidePaint{cache: &cache}, slide_foreground(), slide_background())
		rows := screen.snapshot().split_into_lines()
		assert rows[0] == if layer == .front { '########' } else { 'Text####' }
		assert rows[1] == if layer == .back { '────────' } else { '########' }
		assert rows[3] == '########'
	}
	mut screen := vtk.Screen{}
	screen.resize(area.w, area.h)
	render_slide_body(mut screen, area, '![](white.png) {mode=ascii}', SlidePaint{cache: &cache},
		slide_foreground(), slide_background())
	assert screen.snapshot().split_into_lines()[0] == '########'
}

fn test_ascii_images_keep_pink_edges_on_light_and_dark_slides() {
	pink := vtk.color_rgb(255, 64, 160)
	white := vtk.color_rgb(255, 255, 255)
	black := vtk.color_rgb(0, 0, 0)
	// Each column has about 100%, 50%, 25%, or 0% coverage, respectively.
	img := vtk.raster_image([
		u8(255), 64, 160, 255, 255, 64, 160, 255, 255, 64, 160, 128, 0, 255, 0, 0,
		255, 64, 160, 255, 0, 255, 0, 0, 0, 0, 255, 0, 255, 0, 0, 0,
	], 4, 2, .rgba8) or { panic(err) }
	mut cache := ImageCache{entries: {'pink.png': img}}
	area := vtk.Rect{0, 0, 10, 4}
	inner := slide_interior(area, false)
	start := inner.y * area.w + inner.x
	mut screen := vtk.Screen{}
	screen.resize(area.w, area.h)
	for mode in [vtk.ImageMode.ascii_background, .ascii_color, .ascii] {
		image := '```slide\nimage 0 0 50 50 ![](pink.png) {mode=${mode}}\n```'
		for bg in [white, black] {
			draw_slide(mut screen, area, with_background(image, bg), SlidePaint{cache: &cache})
			cells := screen.cell_snapshot()[start..start + 4]
			glyphs := cells.map(it.glyph).join('')
			assert glyphs == '+,` '
			assert cells[1..].all(it.bg == bg)
			if mode != .ascii {
				assert cells[..3].all(it.fg == pink)
			}
			if mode == .ascii_background {
				assert cells[0].bg == vtk.color_rgb(127, 32, 80)
			}
		}
	}
}

fn test_image_layers_guide_hit_testing_and_preserve_options_when_moving() {
	area := vtk.Rect{0, 0, 100, 50}
	image := 'image 10 5 80 90 ![Chart](image (1).png) {mode=braille layer=front}'
	shape := 'fillrect 10 5 80 90 #ff0000'
	for layer in [ImageLayer.front, .back] {
		line := with_image_attribute(image, 'layer', layer.str())
		objects := WorkspaceLayout{}.objects('```slide\n${line}\n${shape}\n```', area)
		assert objects.len == 2
		top := object_at(objects, area, 20, 10) or { panic('missing object') }
		assert top.is_image == (layer == .front)
		moved := transform_object(line, 3, 0, false)
		positioned := positioned_image(moved, area) or { panic('missing image') }
		assert positioned.bounds.x == 13
		assert positioned.link.path == 'image (1).png'
		assert positioned.link.mode == .braille
		assert positioned.link.layer == layer
	}
}

fn test_image_dialogs_save_per_image_options_and_support_undo() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := open_deck_window(mut app, '', [Slide{body: '# Images'}])
	deck.add_object('image 10 5 80 90 ![Chart](image (1).png)', mut app)
	original := deck.slides[0].body
	app.after(0, fn (mut app vtk.App) {
		app.dispatch(vtk.Event{key: int(vtk.Key.down)})
		app.dispatch(vtk.Event{key: int(vtk.Key.down)})
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	deck.action(.image_rendering, mut app)
	rendered := deck.slides[0].body
	assert rendered.contains('{mode=braille}')
	app.after(0, fn (mut app vtk.App) {
		app.dispatch(vtk.Event{key: int(vtk.Key.down)})
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	deck.action(.image_layer, mut app)
	assert parse_deck(deck.text())[0].body.contains('{mode=braille layer=front}')
	deck.undo_deck(mut app)
	assert deck.slides[0].body == rendered
	deck.undo_deck(mut app)
	assert deck.slides[0].body == original
}

fn test_image_options_preview_on_the_slide_and_cancel_without_editing() {
	mut app := vtk.new_app()
	defer { app.fini() }
	original := '```slide\nimage 10 5 80 90 ![](white.png)\n```'
	mut deck := open_deck_window(mut app, '', [Slide{body: original}])
	deck.images.entries[os.join_path(deck.base_dir(), 'white.png')] = vtk.raster_image([u8(255), 255, 255],
		1, 1, .rgb8) or { panic(err) }
	deck.selected_object = 1
	app.redraw()
	assert !app.snapshot().contains('####')
	for accept in [false, true] {
		app.after(0, fn [accept] (mut app vtk.App) {
			mut modes := app.focused_ctl() or { panic('missing image modes') }
			modes.set_value(image_modes.index(.ascii))
			app.redraw()
			assert app.snapshot().contains('####')
			assert app.snapshot().contains('Cancel') && app.snapshot().contains('OK')
			assert !app.snapshot().contains('Apply')
			modes.set_value(image_modes.index(.blocks))
			app.redraw()
			assert !app.snapshot().contains('####')
			modes.set_value(image_modes.index(.ascii))
			app.dispatch(vtk.Event{key: int(vtk.Key.tab)})
			app.dispatch(vtk.Event{key: int(vtk.Key.down)})
			app.dispatch(vtk.Event{key: int(vtk.Key.tab)})
			if !accept { app.dispatch(vtk.Event{key: int(vtk.Key.tab)}) }
			app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
		})
		deck.action(.image_rendering, mut app)
		app.redraw()
		assert deck.image_preview == none && deck.dirty == accept
		assert app.snapshot().contains('####') == accept
		assert deck.editor.text() == deck.slides[0].body
		if !accept { assert deck.slides[0].body == original && deck.undo_stack.len == 0 }
	}
	assert deck.slides[0].body.contains('{mode=ascii layer=front}')
	assert deck.undo_stack.len == 1
	deck.undo_deck(mut app)
	assert deck.slides[0].body == original && !deck.dirty
}

fn test_markdown_image_selection_controls_rendering_position_and_delete() {
	mut app := vtk.new_app()
	defer { app.fini() }
	path := 'a_(1).png'
	link := '![](${path})'
	body := '<!-- vtk:background #001122 -->\n\n## Photo\n${link}'
	mut deck := open_deck_window(mut app, '', [Slide{body: body}])
	deck.images.entries[os.join_path(deck.base_dir(), path)] = vtk.raster_image([u8(255), 255, 255],
		1, 1, .rgb8) or { panic(err) }
	app.redraw()
	area := slide_interior(workspace_area(deck.canvas), true)
	click := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + area.w / 2, y: area.y + 2}
	app.dispatch(vtk.Event{...click, button: .right})
	app.dispatch(vtk.Event{...click, button: .right, pressed: false})
	assert deck.selected_object == 3
	app.after(0, fn (mut app vtk.App) {
		mut modes := app.focused_ctl() or { panic('missing image modes') }
		modes.set_value(image_modes.index(.ascii))
		app.redraw()
		assert app.snapshot().contains('####')
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	rendered := body + ' {mode=ascii}'
	assert deck.slides[0].body == rendered && deck.selected_object == 3
	deck.action(.edit_text, mut app)
	app.redraw()
	assert app.snapshot().contains(link)
	assert deck.editor.text()[deck.editor.caret_position()..].starts_with(path)
	deck.action(.edit_text, mut app)
	app.redraw()
	app.dispatch(click)
	move := vtk.Event{...click, x: click.x + 3, motion: true, alt: true}
	app.dispatch(move)
	app.redraw()
	assert deck.slides[0].body == rendered
	app.dispatch(vtk.Event{...move, pressed: false, motion: false})
	moved := deck.slides[0].body
	assert moved.count(link) == 1 && moved.contains('image ') && moved.contains('{mode=ascii}')
	object := deck.selected_slide_object(moved, area) or { panic('missing moved image') }
	assert object.is_image && object.bounds.x + object.bounds.w / 2 > click.x
	app.dispatch(vtk.Event{key: int(vtk.Key.left), shift: true})
	assert deck.slides[0].body != moved && deck.slides[0].body.contains(link)
	deck.undo_deck(mut app)
	assert deck.slides[0].body == moved
	deck.undo_deck(mut app)
	assert deck.slides[0].body == rendered
	deck.undo_deck(mut app)
	assert deck.slides[0].body == body && !deck.dirty
	app.redraw()
	app.dispatch(click)
	app.dispatch(vtk.Event{...click, pressed: false})
	app.dispatch(vtk.Event{key: int(vtk.Key.delete)})
	assert deck.slides[0].body == body.all_before_last('\n')
	deck.undo_deck(mut app)
	assert deck.slides[0].body == body
}

fn test_image_rendering_from_text_uses_caret_and_restores_editor() {
	mut app := vtk.new_app()
	defer { app.fini() }
	body := '![First](missing.png)\n![](white.png)'
	mut deck := open_deck_window(mut app, '', [Slide{body: body}])
	deck.images.entries[os.join_path(deck.base_dir(), 'white.png')] = vtk.raster_image([u8(255), 255, 255],
		1, 1, .rgb8) or { panic(err) }
	for action in [SlideAction.edit_text, .source] {
		deck.action(action, mut app)
		mode := deck.editor.markdown_mode()
		deck.editor.scroll_to_offset(body.len - 3)
		app.after(0, fn [action] (mut app vtk.App) {
			mut modes := app.focused_ctl() or { panic('missing image modes') }
			modes.set_value(image_modes.index(.ascii))
			app.redraw()
			assert app.snapshot().contains('####')
			key := if action == .edit_text { vtk.Key.escape } else { vtk.Key.enter }
			app.dispatch(vtk.Event{key: int(key)})
		})
		deck.action(.image_rendering, mut app)
		assert deck.editor.has_focus() && deck.editor.markdown_mode() == mode
		if action == .edit_text {
			assert deck.editor.text() == body && !deck.dirty
			assert deck.editor.caret_position() == body.len - 3
		} else {
			assert deck.editor.text() == body + ' {mode=ascii}'
		}
	}
}

fn test_markdown_image_in_a_column_can_change_layer_without_editing_examples() {
	mut app := vtk.new_app()
	defer { app.fini() }
	example := '```text\n![](example.png)\n```'
	link := '![Map](a b.png) {mode=braille}'
	body := '${example}\n```columns\nLeft\n---\n${link}\nRight\n```'
	mut deck := open_deck_window(mut app, '', [Slide{body: body}])
	app.redraw()
	area := slide_interior(workspace_area(deck.canvas), true)
	objects := deck.workspace.objects(body, area)
	assert objects.len == 1 && objects[0].line == link
	assert objects[0].bounds.x > area.x + area.w / 2
	deck.selected_object = objects[0].index
	app.after(0, fn (mut app vtk.App) {
		app.dispatch(vtk.Event{key: int(vtk.Key.up)})
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	deck.action(.image_layer, mut app)
	updated := deck.slides[0].body
	assert updated.starts_with('${example}\n```columns\nLeft\n---\nRight\n```')
	assert updated.contains('![Map](a b.png) {mode=braille layer=back}')
	assert updated.count('a b.png') == 1
	deck.undo_deck(mut app)
	assert deck.slides[0].body == body && !deck.dirty
}

fn test_slide_context_click_deletes_the_topmost_object_with_undo() {
	for button in [vtk.MouseButton.right, .left] {
		mut app := vtk.new_app()
		defer { app.fini() }
		mut deck := open_deck_window(mut app, '', [Slide{body: '# Shapes'}])
		deck.add_object('fillrect 30 25 40 40 #008888', mut app)
		deck.add_object('fillrect 30 25 40 40 #dd4411', mut app)
		app.redraw()
		before := deck.slides[0].body
		area := slide_interior(workspace_area(deck.canvas), true)
		object := deck.workspace.objects(before, area).last()
		click := vtk.Event{kind: .mouse, button: button, ctrl: button == .left, pressed: true,
			x: object.bounds.x + 1, y: object.bounds.y + 1}
		app.dispatch(click)
		app.dispatch(vtk.Event{...click, pressed: false, ctrl: false})
		app.redraw()
		assert app.snapshot().contains('Delete object')
		assert deck.selected_object == object.index && deck.object_drag == none
		assert deck.slides[0].body == before
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
		assert deck.slides[0].body.contains('#008888') && !deck.slides[0].body.contains('#dd4411')
		app.dispatch(vtk.Event{key: int(`z`), ctrl: true})
		assert deck.slides[0].body == before
	}
}

fn test_presenter_view_keeps_notes_out_of_audience_view() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	deck.slides[0].notes = 'Private cue for the first slide.'
	present_slide(mut deck, 0, true, mut app)
	app.redraw()
	assert app.snapshot().contains('00:00') && app.snapshot().contains('Next slide')
	assert app.snapshot().contains('Private cue for the first slide.')
	app.dispatch(vtk.Event{kind: .key, key: `p`})
	app.redraw()
	assert !app.snapshot().contains('Private cue')
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.escape)})
	assert deck.presentation == none && deck.presentation_clock == 0
	assert deck.canvas.has_focus()
}

fn test_presentation_skips_hidden_slides_in_both_views() {
	mut app := vtk.new_app()
	defer { app.fini() }
	open_deck_window(mut app, '', [Slide{body: 'Hidden first', hidden: true},
		Slide{body: 'First visible'}, Slide{body: 'Hidden middle', hidden: true},
		Slide{body: 'Next visible'}, Slide{body: 'Hidden last', hidden: true}])
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	deck.prefs.transition = .none
	present_slide(mut deck, 0, true, mut app)
	app.redraw()
	assert deck.presentation_index == 1
	assert app.snapshot().contains('Slide 1 / 2') && app.snapshot().contains('Next visible')
	assert !app.snapshot().contains('Hidden middle')
	app.dispatch(vtk.Event{kind: .key, key: `p`})
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.right)})
	app.redraw()
	assert deck.presentation_index == 3 && app.snapshot().contains('2 / 2')
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.right)})
	assert deck.presentation_index == 3
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.left)})
	assert deck.presentation_index == 1
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.end)})
	assert deck.presentation_index == 3
	app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.home)})
	assert deck.presentation_index == 1
	present_slide(mut deck, 4, false, mut app)
	assert deck.presentation_index == 3
	deck.stop_presentation(mut app)
	for mut slide in deck.slides { slide.hidden = true }
	present_slide(mut deck, 0, false, mut app)
	assert deck.presentation == none
}

fn test_html_export_includes_visible_slides_and_omits_speaker_notes() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut deck := new_deck_state(app.window('Slides', 40, 12))
	deck.slides = [Slide{body: '# Hidden first', hidden: true},
		Slide{body: '# First & <second>', notes: 'Private presenter cue'},
		Slide{body: '# Hidden middle', hidden: true}, Slide{body: '# <span style="color: #abcdef">Another slide</span>'}]
	path := os.join_path(os.temp_dir(), 'vtk-slides-html-${os.getpid()}.html')
	defer { os.rm(path) or {} }
	mut out := os.create(path) or { panic(err) }
	write_deck_html(mut out, deck) or { panic(err) }
	out.close()
	html := os.read_file(path) or { panic(err) }
	assert html.contains('color:#abcdef;') && !html.contains('&lt;span')
	assert html.contains('aria-label="Slide 1. First &amp; &lt;second&gt;">')
	assert html.contains('aria-label="Slide 2. Another slide" hidden')
	assert !html.contains('Private presenter cue') && !html.contains('Hidden first') && !html.contains('Hidden middle')
	assert html.contains('@media print') && html.contains('function showSlide(index)')
}

fn test_showcase_deck_renders_and_resolves_its_image() {
	path := os.join_path(@VMODROOT, 'examples', 'slides', 'showcase.md')
	text := os.read_file(path) or { panic(err) }
	slides := parse_deck(text)
	assert slides.len == 10 && slides.all(it.notes != '')
	mut screen := vtk.Screen{}
	screen.resize(128, 36)
	mut cache := ImageCache{}
	for slide in slides {
		draw_slide(mut screen, vtk.Rect{0, 0, 128, 36}, slide.body, SlidePaint{
			presentation: true
			cache: &cache
			base_dir: os.dir(path)
		})
		assert screen.snapshot().split_into_lines()[3].contains_any('█▀▄')
		if slide.body.contains('![VTK Desktop]') {
			assert screen.snapshot().contains('▀')
		}
	}
	assert cache.entries.len == 1
	width, _ := cache.entries.values()[0].size()
	assert width > 0
}

fn test_filmstrip_thumbnails_keep_aspect_when_resized() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	app.redraw()
	window := app.window_list()[0]
	deck := window.context[Deck]() or { panic('missing deck') }
	initial := deck.thumbnails[0].rect()
	pane := deck.sidebar_pane.rect()
	divider := vtk.Event{
		kind:    .mouse
		button:  .left
		pressed: true
		x:       pane.x + pane.w
		y:       pane.y + 2
	}
	app.dispatch(divider)
	app.dispatch(vtk.Event{ ...divider, x: divider.x + 24, motion: true })
	app.dispatch(vtk.Event{ ...divider, x: divider.x + 24, pressed: false })
	wide := deck.thumbnails[0].rect()
	assert wide.w > initial.w && wide.h > initial.h
	assert wide.w == deck.sidebar.rect().w - 1
	assert wide.h == (wide.w * 9 + 16) / 32
	assert deck.thumbnails[1].rect().y == wide.y + wide.h

	app.dispatch(vtk.Event{ ...divider, button: .wheel_down, x: wide.x + 1, y: wide.y + 2 })
	assert deck.sidebar.top > 0
	app.dispatch(vtk.Event{ kind: .resize, width: 64, height: 48 })
	app.redraw()
	resized := deck.thumbnails[0].rect()
	assert resized.w < wide.w && resized.h < wide.h
	assert resized.w == deck.sidebar.rect().w - 1
	assert resized.h == (resized.w * 9 + 16) / 32
	assert deck.sidebar.top == 0

	last := deck.thumbnails.last().rect()
	app.dispatch(vtk.Event{ ...divider, x: last.x + 1, y: last.y + 1 })
	assert deck.current == deck.slides.len - 1
}

fn test_slide_table_aligns_styled_headers_and_wide_cells() {
	body := '| **No.** | **Task** | Status |\n| --- | --- | --- |\n| 1 | **Ship 界** | `Ready` |\n| 2 | Café and 👩‍💻 | *Next* |'
	mut cache := ImageCache{}
	for width in [20, 54] {
		mut screen := vtk.Screen{}
		screen.resize(width, 5)
		used := render_slide_body(mut screen, vtk.Rect{0, 0, width, 5}, body,
			SlidePaint{cache: &cache}, vtk.white, vtk.black)
		assert used == 4
		cells := screen.cell_snapshot()
		mut divider_columns := []int{}
		for x in 0 .. width {
			if cells[width + x].glyph == '┼' { divider_columns << x }
		}
		assert divider_columns.len == 4
		for y in [0, 2, 3] {
			mut border_columns := []int{}
			for x in 0 .. width {
				if cells[y * width + x].glyph == '│' { border_columns << x }
			}
			assert border_columns == divider_columns
		}
		if width == 54 {
			assert cells.any(it.glyph == '界' && it.attr & vtk.bold != 0)
			assert cells.any(it.glyph == 'é')
			assert cells.any(it.glyph == '👩‍💻')
		}
	}
}

fn test_slide_colors_survive_wrapping_and_preserve_literal_code() {
	mut screen := vtk.Screen{}
	screen.resize(12, 6)
	mut cache := ImageCache{}
	body := '# <font color="red">Hi</font>\n- <span style="color: #0bd">**first second**</span> end\n```\n<font color="red">\n```'
	render_slide_body(mut screen, vtk.Rect{0, 0, 12, 6}, body, SlidePaint{cache: &cache, title_font: .plain},
		vtk.white, vtk.black)
	cells := screen.cell_snapshot()
	assert plain_title(body) == 'Hi'
	assert cells[5].glyph == 'H' && cells[5].fg == vtk.red
	for i, word in ['first', 'second'] {
		at := (i + 1) * 12 + 2
		part := cells[at..at + word.len]
		assert part.map(it.glyph).join('') == word
		assert part.all(it.fg == vtk.color_rgb(0, 187, 221) && it.attr == vtk.bold)
	}
	assert cells[33].glyph == 'e' && cells[33].fg == vtk.white
	assert screen.snapshot().contains('<font colo')
}

fn test_slide_text_color_menu_updates_deck_and_undo() {
	mut app := vtk.new_app()
	defer { app.fini() }
	launch(mut app)
	mut deck := app.window_list()[0].context[Deck]() or { panic('missing deck') }
	deck.reveal_editor(mut app)
	assert deck.editor.replace_range(0, deck.editor.text().len, 'Title')
	deck.editor.anchor = 0
	format := deck.window.children().filter(it.text() == 'Format')[0]
	mut item := format.children().filter(it.text() == 'Text color...')[0]
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing color picker') }
		assert dialog.text() == 'Text color'
		app.set_focus(dialog.get_default_button() or { panic('missing OK') })
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	item.fire()
	assert deck.slides[deck.current].body == '<span style="color: #59adff">Title</span>'
	deck.undo_deck(mut app)
	assert deck.editor.text() == 'Title'
}

fn test_title_font_menu_updates_one_slide_and_supports_undo() {
	mut app := vtk.new_app()
	defer { app.fini() }
	color := vtk.color_rgb(16, 40, 58)
	body := with_background('# Mixed Case\n\nBody', color)
	mut deck := open_deck_window(mut app, '', [Slide{body: body}, Slide{body: '# Other slide'}])
	format := deck.window.children().filter(it.text() == 'Format')[0]
	mut item := format.children().filter(it.text() == 'Title font...')[0]
	mut screen := vtk.Screen{}
	screen.resize(48, 15)
	// At 46 usable columns, Pixel and Arcade need two lines at full width.
	for font, rows in {TitleFont.compact: 3, .plain: 1, .pixel: 8, .arcade: 10} {
		app.after(0, fn [font] (mut app vtk.App) {
			for _ in 0 .. int(font) {
				app.dispatch(vtk.Event{key: int(vtk.Key.down)})
			}
			app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
		})
		item.fire()
		saved := parse_deck(deck.text())
		assert saved[0].body.contains('<!-- vtk:title-font ${font} -->')
		style, content := split_slide_style(saved[0].body)
		assert style.title_font == font && style.bg() == color
		assert content == '# Mixed Case\n\nBody'
		assert plain_title(saved[0].body) == 'Mixed Case'
		other_style, _ := split_slide_style(saved[1].body)
		assert other_style.title_font == .block

		draw_slide(mut screen, vtk.Rect{0, 0, 48, 15}, saved[0].body, SlidePaint{cache: &deck.images})
		assert screen.snapshot().contains('Mixed Case') == (font == .plain)
		assert screen.snapshot().split_into_lines()[rows + 2].contains('Body')
		deck.undo_deck(mut app)
		assert deck.slides[0].body == body
	}
	draw_slide(mut screen, vtk.Rect{0, 0, 48, 12}, deck.slides[0].body, SlidePaint{cache: &deck.images})
	assert !screen.snapshot().contains('Mixed Case')
	assert screen.snapshot().split_into_lines()[5].contains('Body')
}

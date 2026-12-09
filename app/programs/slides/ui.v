// VTK Slides: a Markdown presentation editor with slide previews, templates,
// full-screen presenting, and drawable shapes/charts/images inside Markdown.
module slides

import math
import os
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Slides'
	icon:        '▱'
	description: 'Create and present slide decks'
	category:    'office'
	author:      'pancake'
}

const application_id = 'vtk.slides'

const recent_scope = 'slides'


// 16:9 with terminal cells approximately twice as tall as they are wide.
const thumbnail_columns = 32

const thumbnail_rows = 9

const default_sidebar_share = 260

enum SlideAction {
	new_slide
	open
	save
	save_as
	quit
	clone_slide
	delete_slide
	move_up
	move_down
	toggle_sidebar
	toggle_notes
	source
	edit_text
	settings
	present
	present_start
	bold
	italic
	code
	strike
	font
	image
	chart_columns
	chart_bars
	chart_lines
	shape_rect
	shape_line
	shape_circle
	table
	bullet
	heading
	undo
	redo
	help
	about
}

struct TemplatePicker {
mut:
	picked int      = -1
}

struct SettingsDialog {
mut:
	deck   &Deck @[required]
	window &vtk.Ctl @[required]
	radio  &vtk.Ctl @[required]
}

fn (mut deck Deck) select(index int, mut app vtk.App) {
	if deck.slides.len == 0 {
		return
	}
	deck.current = vtk.clamp(index, 0, deck.slides.len - 1)
	deck.editor.set_text(deck.slides[deck.current].body)
	deck.editor.cursor = 0
	deck.editor.anchor = -1
	deck.editor.top = 0
	deck.notes.set_text(deck.slides[deck.current].notes)
	deck.notes.cursor = 0
	deck.notes.anchor = -1
	deck.notes.top = 0
	deck.refresh()
	deck.focus_slide(mut app)
	app.invalidate()
}

fn (mut deck Deck) refresh() {
	name := if deck.path == '' { '[Untitled]' } else { os.file_name(deck.path) }
	deck.window.set_text('${name}${if deck.dirty { ' *' } else { '' }} - VTK Slides')
	if deck.current < 0 || deck.current >= deck.slides.len {
		deck.status.set_text('No slides')
		return
	}
	slide := deck.slides[deck.current]
	mode := if deck.editor.hidden { 'Slide' } else if deck.editor.markdown_mode() == .source { 'Source' } else { 'Edit text' }
	deck.status.set_text('Slide ${deck.current + 1}/${deck.slides.len} · ${plain_title(slide.body)} · ${mode}')
}

fn (mut deck Deck) rebuild_thumbnails(mut app vtk.App) {
	for mut thumb in deck.thumbnails {
		app.destroy_ctl(mut thumb)
	}
	deck.thumbnails = []
	deck.sidebar_list.clear()
	for slide in deck.slides {
		mut thumb := vtk.canvas(thumbnail_columns, thumbnail_rows, paint_thumbnail)
		thumb.set_context(&deck)
		thumb.data = i64(slide.id)
		thumb.fit_width = true
		thumb.min_h = 3
		thumb.focusable = false
		thumb.mousefn = thumbnail_mouse
		deck.sidebar_list.add(mut thumb)
		deck.thumbnails << thumb
	}
	deck.sidebar_list.measure()
	app.invalidate()
}

fn thumbnail_mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut deck := c.context[Deck]() or { return false }
	if e.button != .left {
		return false
	}
	index := find_slide(deck, int(c.data))
	if index < 0 {
		return false
	}
	if e.pressed && !e.motion {
		deck.drag_id = int(c.data)
		deck.drag_from = index
		deck.drag_to = index
		deck.select(index, mut app)
		return true
	}
	if e.pressed && e.motion && deck.drag_id >= 0 {
		for thumb in deck.thumbnails {
			if thumb.rect().contains(e.x, e.y) {
				deck.drag_to = find_slide(deck, int(thumb.data))
				break
			}
		}
		app.invalidate()
		return true
	}
	if !e.pressed {
		from := deck.drag_from
		to := deck.drag_to
		deck.drag_id = -1
		deck.drag_from = -1
		deck.drag_to = -1
		if from >= 0 && to >= 0 && from != to && from < deck.slides.len {
			slide := deck.slides[from]
			deck.slides.delete(from)
			deck.slides.insert(vtk.clamp(to, 0, deck.slides.len), slide)
			deck.current = vtk.clamp(to, 0, deck.slides.len - 1)
			deck.dirty = true
			deck.rebuild_thumbnails(mut app)
			deck.refresh()
		}
		app.invalidate()
		return true
	}
	return false
}

fn notes_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut deck := c.context[Deck]() or { return }
	if deck.current >= 0 && deck.current < deck.slides.len {
		deck.slides[deck.current].notes = c.text()
		deck.dirty = true
		deck.refresh()
	}
	app.invalidate()
}

fn editor_changed(mut c vtk.Ctl, mut app vtk.App) {
	mut deck := c.context[Deck]() or { return }
	if deck.current >= 0 && deck.current < deck.slides.len {
		deck.slides[deck.current].body = c.text()
		deck.dirty = true
		deck.refresh()
		for thumb in deck.thumbnails {
			thumb.invalidate()
		}
	}
	app.invalidate()
}

fn closing(mut w vtk.Ctl, mut app vtk.App) bool {
	mut deck := w.context[Deck]() or { return true }
	if !deck.dirty {
		return true
	}
	return match common.ask_unsaved(mut app, w, 'Unsaved slides') {
		.save { deck.save(false, mut app) }
		.discard { true }
		.cancel { false }
	}
}

fn (mut deck Deck) insert_slide(body string, notes string, at int, mut app vtk.App) {
	index := vtk.clamp(at, 0, deck.slides.len)
	deck.slides.insert(index, Slide{
		id:    deck.next_id
		body:  body
		notes: notes
	})
	deck.next_id++
	deck.current = index
	deck.dirty = true
	deck.rebuild_thumbnails(mut app)
	deck.select(index, mut app)
}

fn (mut deck Deck) clone_slide(mut app vtk.App) {
	if deck.current < 0 || deck.current >= deck.slides.len {
		return
	}
	slide := deck.slides[deck.current]
	deck.insert_slide(slide.body, slide.notes, deck.current + 1, mut app)
	app.notify('Cloned slide', 1200)
}

fn (mut deck Deck) delete_slide(mut app vtk.App) {
	if deck.slides.len <= 1 {
		app.notify('A deck needs at least one slide', 1800)
		return
	}
	if deck.current < 0 || deck.current >= deck.slides.len {
		return
	}
	if !app.confirm_for(deck.window, 'Delete slide', 'Delete slide ${deck.current + 1}?') {
		return
	}
	deck.slides.delete(deck.current)
	deck.current = vtk.clamp(deck.current, 0, deck.slides.len - 1)
	deck.dirty = true
	deck.rebuild_thumbnails(mut app)
	deck.select(deck.current, mut app)
}

fn (mut deck Deck) move(delta int, mut app vtk.App) {
	target := deck.current + delta
	if deck.current < 0 || target < 0 || target >= deck.slides.len {
		return
	}
	slide := deck.slides[deck.current]
	deck.slides.delete(deck.current)
	deck.slides.insert(target, slide)
	deck.current = target
	deck.dirty = true
	deck.rebuild_thumbnails(mut app)
	deck.refresh()
	app.invalidate()
}

fn insert_text(mut deck Deck, text string, mut app vtk.App) {
	if deck.editor.is_readonly() {
		app.notify('Switch to an editable mode first', 1800)
		return
	}
	deck.editor.replace_selection(text)
	deck.editor.invalidate()
	deck.reveal_editor(mut app)
	app.invalidate()
}

fn insert_block(mut deck Deck, text string, mut app vtk.App) {
	a, _ := deck.editor.selection()
	before := if a == 0 { '' } else { deck.editor.text()[a - 1..a] }
	prefix := if before == '' || before == '\n' { '' } else { '\n' }
	insert_text(mut deck, prefix + text + '\n', mut app)
}

fn wrap_selection(mut deck Deck, prefix string, suffix string, mut app vtk.App) {
	deck.reveal_editor(mut app)
	a, b := deck.editor.selection()
	if a == b {
		app.notify('Select text first', 1500)
		app.set_focus(deck.editor)
		return
	}
	text := deck.editor.text()[a..b]
	deck.editor.replace_range(a, b, prefix + text + suffix)
	deck.editor.cursor = a + prefix.len + text.len
	app.set_focus(deck.editor)
	app.invalidate()
}

fn choose_font(mut deck Deck, mut app vtk.App) {
	deck.reveal_editor(mut app)
	a, b := deck.editor.selection()
	if a == b {
		app.notify('Select text to restyle', 1600)
		app.set_focus(deck.editor)
		return
	}
	style := common.pick_font_style(mut app, deck.window) or { return }
	if style == .underline {
		wrap_selection(mut deck, '<u>', '</u>', mut app)
	} else if style == .strikethrough {
		wrap_selection(mut deck, '~~', '~~', mut app)
	} else {
		text := deck.editor.text()[a..b]
		deck.editor.replace_range(a, b, vtk.font_convert(text, style))
		deck.editor.cursor = a + vtk.font_convert(text, style).len
		app.set_focus(deck.editor)
		app.invalidate()
	}
}

fn stored_image_path(deck &Deck, path string) string {
	if deck.path == '' {
		return path
	}
	directory := os.dir(os.abs_path(deck.path))
	absolute := os.abs_path(path)
	prefix := directory + os.path_separator
	if absolute.starts_with(prefix) {
		return absolute[prefix.len..]
	}
	return path
}

fn insert_image(mut deck Deck, mut app vtk.App) {
	directory := if deck.path == '' { os.getwd() } else { os.dir(deck.path) }
	path := app.file_pick_for(deck.window, directory) or { return }
	alt := app.prompt_for(deck.window, 'Image caption', 'Caption (optional):', '') or { '' }
	stored := stored_image_path(deck, path)
	insert_block(mut deck, '![${alt}](${stored})', mut app)
}

fn insert_chart(mut deck Deck, kind string, mut app vtk.App) {
	block := '```chart ${kind}|Chart title\n|A|B|C\nSeries 1|10|20|15\nSeries 2|8|14|18\n```'
	insert_block(mut deck, block, mut app)
}

fn insert_shape(mut deck Deck, kind string, mut app vtk.App) {
	label, initial := match kind {
		'rect' { 'Rectangle: x y width height (percent)', '10 10 40 30' }
		'line' { 'Line: x1 y1 x2 y2 (percent)', '10 80 90 80' }
		else { 'Circle: center x, center y, radius (percent)', '75 25 10' }
	}
	spec := app.prompt_for(deck.window, 'Insert shape', '${label}:', initial) or { return }
	fields := spec.trim_space().fields()
	if fields.len < 3 {
		app.notify('Enter shape coordinates', 1800)
		return
	}
	rgb := app.color_pick(deck.window, 'Shape color', 0x59adff) or { return }
	color := '#${rgb:06x}'
	directive := match kind {
		'rect' {
			if fields.len < 4 { return }
			'rect ${fields[0]} ${fields[1]} ${fields[2]} ${fields[3]} ${color}'
		}
		'line' {
			if fields.len < 4 { return }
			'line ${fields[0]} ${fields[1]} ${fields[2]} ${fields[3]} ${color}'
		}
		else { 'circle ${fields[0]} ${fields[1]} ${fields[2]} ${color}' }
	}
	insert_block(mut deck, '```slide\n${directive}\n```', mut app)
}

fn new_slide_dialog(mut deck Deck, mut app vtk.App) {
	picker := &TemplatePicker{}
	mut body := vtk.box(true)
	mut heading := vtk.label('Choose a template for the new slide:')
	body.add(mut heading)
	mut grid := vtk.grid()
	items := templates()
	for i, item in items {
		mut button := vtk.button(item.name)
		button.set_context(picker)
		button.data = i64(i)
		button.changed = template_pick
		button.col = i % 2
		button.row = i / 2
		grid.add(mut button)
	}
	body.add(mut grid)
	mut row := vtk.button_bar()
	mut cancel := vtk.button('Cancel')
	cancel.changed = template_cancel
	row.add(mut cancel)
	body.add(mut row)
	mut window := app.dialog('New slide', mut body)
	app.modal_for(mut window, deck.window)
	picked := picker.picked
	app.destroy_ctl(mut window)
	if picked >= 0 && picked < items.len {
		deck.insert_slide(items[picked].body, '', deck.current + 1, mut app)
	}
}

fn template_pick(mut c vtk.Ctl, mut app vtk.App) {
	mut picker := c.context[TemplatePicker]() or { return }
	picker.picked = int(c.data)
	mut window := c.owner_window() or { return }
	app.close(mut window)
}

fn template_cancel(mut c vtk.Ctl, mut app vtk.App) {
	mut window := c.owner_window() or { return }
	app.close(mut window)
}

fn settings_ok(mut c vtk.Ctl, mut app vtk.App) {
	mut dialog := c.context[SettingsDialog]() or { return }
	dialog.deck.transition = SlideTransition.from(dialog.radio.get_value()) or { return }
	save_prefs(dialog.deck)
	dialog.deck.refresh()
	app.close(mut dialog.window)
}

fn settings_cancel(mut c vtk.Ctl, mut app vtk.App) {
	mut dialog := c.context[SettingsDialog]() or { return }
	app.close(mut dialog.window)
}

fn settings_dialog(mut deck Deck, mut app vtk.App) {
	mut body := vtk.box(true)
	mut heading := vtk.label('Presentation transition')
	body.add(mut heading)
	mut radio := vtk.radio()
	for name in transition_names() {
		radio.add_item(name)
	}
	radio.set_value(int(deck.transition))
	body.add(mut radio)
	mut hint := vtk.label('Current: ${transition_label(deck.transition)}. Used when moving between slides in presentation mode.')
	body.add(mut hint)
	mut row := vtk.button_bar()
	mut ok := vtk.button(' OK ')
	mut cancel := vtk.button('Cancel')
	row.add(mut ok)
	row.add(mut cancel)
	body.add(mut row)
	mut window := app.dialog('Slides settings', mut body)
	dialog := &SettingsDialog{
		deck:   &deck
		window: window
		radio:  radio
	}
	ok.set_context(dialog)
	ok.changed = settings_ok
	cancel.set_context(dialog)
	cancel.changed = settings_cancel
	app.set_default_button(mut window, ok)
	app.set_focus(radio)
	app.modal_for(mut window, deck.window)
	app.destroy_ctl(mut window)
}

fn (mut deck Deck) toggle_sidebar(mut app vtk.App) {
	deck.sidebar_visible = !deck.sidebar_visible
	deck.sidebar_pane.hidden = !deck.sidebar_visible
	if !deck.sidebar_visible {
		deck.focus_slide(mut app)
	}
	deck.refresh()
	app.invalidate()
}

fn (mut deck Deck) toggle_notes(mut app vtk.App) {
	deck.notes_visible = !deck.notes_visible
	deck.notes_sep.hidden = !deck.notes_visible
	deck.notes.hidden = !deck.notes_visible
	if !deck.notes_visible {
		deck.focus_slide(mut app)
	} else {
		app.set_focus(deck.notes)
	}
	deck.refresh()
	app.invalidate()
}

fn (deck &Deck) focus_slide(mut app vtk.App) {
	app.set_focus(if deck.editor.hidden { deck.canvas } else { deck.editor })
}

fn (mut deck Deck) set_slide_view(mode ?vtk.MarkdownMode, mut app vtk.App) {
	deck.editor.hidden = mode == none
	deck.canvas.hidden = !deck.editor.hidden
	if edit := mode { deck.editor.set_markdown_mode(edit) }
	deck.refresh()
	deck.focus_slide(mut app)
	app.invalidate()
}

fn (mut deck Deck) toggle_editor(mode vtk.MarkdownMode, mut app vtk.App) {
	if !deck.editor.hidden && deck.editor.markdown_mode() == mode {
		deck.set_slide_view(none, mut app)
	} else {
		deck.set_slide_view(mode, mut app)
	}
}

fn (mut deck Deck) reveal_editor(mut app vtk.App) {
	if deck.editor.hidden { deck.set_slide_view(vtk.MarkdownMode.edit, mut app) }
	app.set_focus(deck.editor)
}

fn slide_key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut deck := c.context[Deck]() or { return false }
	if c == deck.canvas && !e.ctrl && !e.alt {
		if e.key == int(vtk.Key.enter) {
			deck.set_slide_view(vtk.MarkdownMode.edit, mut app)
			return true
		}
		if e.key in [int(vtk.Key.up), int(vtk.Key.down), int(vtk.Key.page_up), int(vtk.Key.page_down)] {
			step := if e.key in [int(vtk.Key.up), int(vtk.Key.page_up)] { -1 } else { 1 }
			deck.select(deck.current + step, mut app)
			return true
		}
	}
	if c == deck.editor {
		if e.key == int(vtk.Key.escape) {
			deck.set_slide_view(none, mut app)
			return true
		}
		if e.ctrl && !e.alt {
			match e.key {
				`b` { deck.action(.bold, mut app); return true }
				`i` { deck.action(.italic, mut app); return true }
				`k` { deck.action(.code, mut app); return true }
				else {}
			}
		}
	}
	if e.key == int(vtk.Key.f5) {
		deck.action(if e.shift { .present_start } else { .present }, mut app)
		return true
	}
	if e.key == int(vtk.Key.f9) {
		deck.action(.toggle_sidebar, mut app)
		return true
	}
	if !e.ctrl || e.alt {
		return false
	}
	action := match e.key {
		`n` {
			if e.shift { SlideAction.toggle_notes } else { SlideAction.new_slide }
		}
		`o` { SlideAction.open }
		`s` {
			if e.shift { SlideAction.save_as } else { SlideAction.save }
		}
		`q` { SlideAction.quit }
		`d` {
			if e.shift { SlideAction.delete_slide } else { SlideAction.clone_slide }
		}
		`e` { SlideAction.source }
		`,` { SlideAction.settings }
		`z` { if e.shift { SlideAction.redo } else { SlideAction.undo } }
		`y` { SlideAction.redo }
		else { return false }
	}
	deck.action(action, mut app)
	return true
}

fn menu_item(mut menu vtk.Ctl, deck &Deck, title string, action SlideAction, options vtk.MenuItemOptions) {
	mut item := menu.menu_item(title, deck_action, options)
	item.set_context(deck)
	item.data = i64(action)
}

fn add_action_button(mut parent vtk.Ctl, deck &Deck, title string, action SlideAction) {
	mut button := vtk.toolbutton(title)
	button.set_context(deck)
	button.data = i64(action)
	button.changed = deck_action
	parent.add(mut button)
}

fn open_insert_menu(mut c vtk.Ctl, mut app vtk.App) {
	menu := c.link or { return }
	area := c.rect()
	app.open_menu(menu, area.x, area.y + area.h)
}

fn deck_action(mut c vtk.Ctl, mut app vtk.App) {
	mut deck := c.context[Deck]() or { return }
	cmd := SlideAction.from(c.data) or { return }
	deck.action(cmd, mut app)
}

fn open_recent_deck(mut window vtk.Ctl, path string, mut app vtk.App) {
	mut deck := window.context[Deck]() or { return }
	deck.open(path, mut app)
}

fn (mut deck Deck) action(action SlideAction, mut app vtk.App) {
	match action {
		.new_slide { new_slide_dialog(mut deck, mut app) }
		.open { deck.open(none, mut app) }
		.save { deck.save(false, mut app) }
		.save_as { deck.save(true, mut app) }
		.quit {
			app.close(mut deck.window)
			return
		}
		.clone_slide { deck.clone_slide(mut app) }
		.delete_slide { deck.delete_slide(mut app) }
		.move_up { deck.move(-1, mut app) }
		.move_down { deck.move(1, mut app) }
		.toggle_sidebar { deck.toggle_sidebar(mut app) }
		.toggle_notes { deck.toggle_notes(mut app) }
		.source { deck.toggle_editor(.source, mut app) }
		.edit_text { deck.toggle_editor(.edit, mut app) }
		.settings { settings_dialog(mut deck, mut app) }
		.present { present_slide(mut deck, deck.current, mut app) }
		.present_start { present_slide(mut deck, 0, mut app) }
		.bold { wrap_selection(mut deck, '**', '**', mut app) }
		.italic { wrap_selection(mut deck, '*', '*', mut app) }
		.code { wrap_selection(mut deck, '`', '`', mut app) }
		.strike { wrap_selection(mut deck, '~~', '~~', mut app) }
		.font { choose_font(mut deck, mut app) }
		.image { insert_image(mut deck, mut app) }
		.chart_columns { insert_chart(mut deck, 'columns', mut app) }
		.chart_bars { insert_chart(mut deck, 'bars', mut app) }
		.chart_lines { insert_chart(mut deck, 'lines', mut app) }
		.shape_rect { insert_shape(mut deck, 'rect', mut app) }
		.shape_line { insert_shape(mut deck, 'line', mut app) }
		.shape_circle { insert_shape(mut deck, 'circle', mut app) }
		.table {
			insert_block(mut deck, '| Column | Column | Column |\n|---|---|---|\n| Cell | Cell | Cell |',
				mut app)
		}
		.bullet { insert_block(mut deck, '- New point', mut app) }
		.heading { insert_block(mut deck, '## New heading', mut app) }
		.undo {
			deck.editor.undo()
			app.invalidate()
		}
		.redo {
			deck.editor.redo()
			app.invalidate()
		}
		.about { app.about_app_for(deck.window, app_info) }
		.help {
			app.msgbox_for(deck.window, 'VTK Slides',
				'Edit slides as Markdown. **bold**, *italic*, `code`, lists, tables and images are rendered in previews and presentations.\n\nShape blocks:\n```slide\nrect 10 10 40 30 #59adff\nline 10 80 90 80 #ffd114\ncircle 75 25 10 #79c942\n```\n\nCoordinates are percentages of the slide. Shapes accept #rrggbb or named colors.\n\nChart blocks:\n```chart columns|Revenue\n|Q1|Q2|Q3|Q4\nRevenue|12|18|15|24\nPlan|10|14|18|20\n```\n\nImages are Markdown image links: ![caption](image.png). PNG and JPEG are decoded.\n\nDecks save as Markdown separated by <!-- slide -->. Speaker notes live below the slide editor and are saved in hidden HTML comments, so they never appear in previews or presentations. File > Settings chooses the presentation transition: none, slide (direction follows next/previous), or fade out/in. F5 presents, F9 toggles the sidebar, Ctrl-E shows source, Ctrl-Shift-N toggles notes.')
		}
	}
	deck.refresh()
	app.invalidate()
}

fn new_deck_state(window &vtk.Ctl) &Deck {
	return &Deck{
		window: window
		sidebar_pane: vtk.box(true)
		sidebar: vtk.scroll()
		sidebar_list: vtk.box(true)
		canvas: vtk.canvas(1, 1, paint_workspace)
		editor: vtk.markdown('')
		notes_sep: vtk.label('Speaker notes')
		notes: vtk.multiline('')
		status: vtk.statusbar('')
	}
}

fn new_deck(mut app vtk.App, path string) {
	transition := load_prefs()
	slides := if path == '' {
		demo_deck()
	} else {
		text := os.read_file(path) or {
			app.notify(err.msg(), 3000)
			return
		}
		parse_deck(text)
	}
	width, height := app.size()
	mut deck := new_deck_state(app.window('VTK Slides', if width > 20 { width } else { 100 },
		if height > 10 { height - 1 } else { 30 }, application_id: application_id))
	deck.slides = slides
	deck.path = path
	deck.transition = transition
	for slide in slides {
		deck.next_id = math.max(deck.next_id, slide.id + 1)
	}
	deck.window.set_context(deck)
	deck.window.closing = closing
	deck.window.keyfn = slide_key
	mut body := vtk.box(true)
	mut toolbar := vtk.toolbar()
	add_action_button(mut toolbar, deck, '+ New slide', .new_slide)
	add_action_button(mut toolbar, deck, 'Edit text', .edit_text)
	mut insert_button := vtk.toolbutton('Insert')
	insert_button.changed = open_insert_menu
	toolbar.add(mut insert_button)
	add_action_button(mut toolbar, deck, 'Present', .present)
	add_action_button(mut toolbar, deck, 'Notes', .toggle_notes)
	add_action_button(mut toolbar, deck, 'Source', .source)
	body.add(mut toolbar)
	mut split := vtk.split(false, default_sidebar_share)
	split.resizable = true
	deck.sidebar_pane.min_w = 14
	deck.sidebar.scrollbar = true
	deck.sidebar.add(mut deck.sidebar_list)
	deck.sidebar_pane.add(mut deck.sidebar)
	split.add(mut deck.sidebar_pane)
	deck.editor.set_context(deck)
	deck.editor.changed = editor_changed
	deck.editor.keyfn = slide_key
	deck.editor.hidden = true
	deck.editor.scrollbar = true
	deck.editor.md.hide_status = true
	deck.editor.set_wrap_mode(.word)
	deck.editor.set_markdown_mode(.edit)
	mut editor_pane := vtk.box(true)
	deck.canvas.expand = true
	deck.canvas.focusable = true
	deck.canvas.set_context(deck)
	deck.canvas.keyfn = slide_key
	editor_pane.add(mut deck.canvas)
	deck.notes_sep.hidden = true
	editor_pane.add(mut deck.editor)
	editor_pane.add(mut deck.notes_sep)
	deck.notes.set_context(deck)
	deck.notes.changed = notes_changed
	deck.notes.hidden = true
	deck.notes.expand = false
	deck.notes.min_h = 4
	deck.notes.scrollbar = true
	deck.notes.set_wrap_mode(.word)
	deck.notes.padding = vtk.Insets{ left: 1, right: 1 }
	editor_pane.add(mut deck.notes)
	split.add(mut editor_pane)
	body.add(mut split)
	body.add(mut deck.status)
	deck.window.add(mut body)
	mut file := deck.window.add_menu('File')
	menu_item(mut file, deck, 'New slide', .new_slide, shortcut: 'Ctrl-N')
	menu_item(mut file, deck, 'Open...', .open, shortcut: 'Ctrl-O')
	file.add_recent_files(recent_scope, open_recent_deck)
	menu_item(mut file, deck, 'Save', .save, shortcut: 'Ctrl-S')
	menu_item(mut file, deck, 'Save as...', .save_as, shortcut: 'Ctrl-Shift-S')
	file.menu_separator()
	menu_item(mut file, deck, 'Settings...', .settings, shortcut: 'Ctrl-,')
	file.menu_separator()
	menu_item(mut file, deck, 'Present', .present, shortcut: 'F5')
	menu_item(mut file, deck, 'Present from start', .present_start)
	file.menu_separator()
	menu_item(mut file, deck, 'Quit', .quit, shortcut: 'Ctrl-Q')
	mut edit := deck.window.add_menu('Edit')
	menu_item(mut edit, deck, 'Undo', .undo, shortcut: 'Ctrl-Z')
	menu_item(mut edit, deck, 'Redo', .redo, shortcut: 'Ctrl-Y')
	edit.menu_separator()
	menu_item(mut edit, deck, 'Clone slide', .clone_slide, shortcut: 'Ctrl-D')
	menu_item(mut edit, deck, 'Delete slide', .delete_slide, shortcut: 'Ctrl-Shift-D')
	menu_item(mut edit, deck, 'Move slide up', .move_up)
	menu_item(mut edit, deck, 'Move slide down', .move_down)
	mut view := deck.window.add_menu('View')
	menu_item(mut view, deck, 'Sidebar', .toggle_sidebar, shortcut: 'F9')
	menu_item(mut view, deck, 'Speaker notes', .toggle_notes, shortcut: 'Ctrl-Shift-N')
	menu_item(mut view, deck, 'Edit text / Slide', .edit_text)
	menu_item(mut view, deck, 'Source / Slide', .source, shortcut: 'Ctrl-E')
	view.menu_separator()
	menu_item(mut view, deck, 'Present', .present, shortcut: 'F5')
	mut insert := deck.window.add_menu('Insert')
	insert_button.link = insert
	menu_item(mut insert, deck, 'Image...', .image)
	menu_item(mut insert, deck, 'Table', .table)
	menu_item(mut insert, deck, 'Bullet list', .bullet)
	menu_item(mut insert, deck, 'Heading', .heading)
	insert.menu_separator()
	mut charts := insert.add_menu('Chart')
	menu_item(mut charts, deck, 'Columns', .chart_columns)
	menu_item(mut charts, deck, 'Bars', .chart_bars)
	menu_item(mut charts, deck, 'Lines', .chart_lines)
	mut shapes := insert.add_menu('Shape')
	menu_item(mut shapes, deck, 'Rectangle...', .shape_rect)
	menu_item(mut shapes, deck, 'Line...', .shape_line)
	menu_item(mut shapes, deck, 'Circle...', .shape_circle)
	mut format := deck.window.add_menu('Format')
	menu_item(mut format, deck, 'Bold', .bold, shortcut: 'Ctrl-B')
	menu_item(mut format, deck, 'Italic', .italic, shortcut: 'Ctrl-I')
	menu_item(mut format, deck, 'Code', .code, shortcut: 'Ctrl-K')
	menu_item(mut format, deck, 'Strikethrough', .strike)
	menu_item(mut format, deck, 'Font...', .font)
	mut slide_menu := deck.window.add_menu('Slide')
	menu_item(mut slide_menu, deck, 'New slide...', .new_slide, shortcut: 'Ctrl-N')
	menu_item(mut slide_menu, deck, 'Clone slide', .clone_slide)
	menu_item(mut slide_menu, deck, 'Delete slide', .delete_slide)
	menu_item(mut slide_menu, deck, 'Move up', .move_up)
	menu_item(mut slide_menu, deck, 'Move down', .move_down)
	slide_menu.menu_separator()
	menu_item(mut slide_menu, deck, 'Present from here', .present, shortcut: 'F5')
	menu_item(mut slide_menu, deck, 'Present from start', .present_start)
	mut help := deck.window.add_menu('Help')
	menu_item(mut help, deck, 'Markdown and shapes', .help)
	help.menu_separator()
	menu_item(mut help, deck, 'About', .about)
	deck.rebuild_thumbnails(mut app)
	deck.select(0, mut app)
	app.maximize(mut deck.window)
	deck.refresh()
	deck.focus_slide(mut app)
	app.remember_recent_file(recent_scope, path)
}

pub fn launch(mut app vtk.App) {
	new_deck(mut app, '')
}

pub fn open_file(mut app vtk.App, path string) { new_deck(mut app, path) }

pub fn run_args(args []string) {
	if common.forward_launch('slides', args) { return }
	mut app := vtk.new_app()
	app.ctrl_c = .copy
	app.native_clipboard = true
	launch_cli := fn [args] (mut app vtk.App) {
		new_deck(mut app, common.LaunchRequest{ args: args }.first_path() or { '' })
	}
	common.run(mut app, launch_cli)
}

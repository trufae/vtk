module slides

import encoding.base64
import os
import strconv
import vtk
import vtk.app.programs.common

const slide_separator = '<!-- slide -->'

const slide_separator_written = '\n\n<!-- slide -->\n\n'

const hidden_slide_marker = '<!-- vtk:hidden-slide -->'

const notes_open = '<!-- vtk:speaker-notes -->'

const notes_close = '<!-- /vtk:speaker-notes -->'

const encoded_text_prefix = '<!-- vtk:escaped-text '

struct Slide {
mut:
	id    int
	body  string
	notes string
	hidden bool
}

@[heap]
struct Deck {
mut:
	window              &vtk.Ctl @[required]
	sidebar_pane        &vtk.Ctl @[required]
	sidebar             &vtk.Ctl @[required]
	sidebar_list        &vtk.Ctl @[required]
	canvas              &vtk.Ctl @[required]
	editor              &vtk.Ctl @[required]
	notes               &vtk.Ctl @[required]
	notes_sep           &vtk.Ctl @[required]
	status              &vtk.Ctl @[required]
	visibility_item     ?&vtk.Ctl
	slides              []Slide
	thumbnails          []&vtk.Ctl
	path                string
	saved_file_text     string
	declined_file_text  ?string
	reload_hook         int
	dirty               bool
	undo_stack          []DeckEdit
	redo_stack          []DeckEdit
	next_revision       int
	saved_revision      int
	last_text_edit      i64
	selected_object     int = -1
	object_drag         ?ObjectDrag
	workspace           WorkspaceLayout
	image_preview       ?ObjectEdit
	current             int
	next_id             int = 1
	sidebar_visible     bool = true
	notes_visible       bool
	prefs               SlidePrefs
	transition_active   bool
	transition_from     int
	transition_to       int
	transition_step     int
	transition_hook     int
	cube_faces          CubeFaces
	drag_id             int = -1
	drag_from           int = -1
	drag_to             int = -1
	images              ImageCache
	presentation        ?&vtk.Ctl
	presentation_index  int
	presenter_view      bool
	presenter_notes_top int
	presentation_blank  bool
	presentation_started i64
	presentation_clock  int
}

struct SlidePrefs {
mut:
	transition      SlideTransition
	auto_fit_titles bool
}

fn prefs_file() string {
	return os.join_path(os.home_dir(), '.vtk-slides.ini')
}

fn load_prefs() SlidePrefs {
	text := os.read_file(prefs_file()) or { return SlidePrefs{} }
	return parse_prefs(text)
}

fn pref_value(lines []string, key string) string {
	for line in lines {
		name, value := line.split_once('=') or { continue }
		if name.trim_space() == key { return value.trim_space() }
	}
	return ''
}

fn parse_prefs(text string) SlidePrefs {
	lines := text.split_into_lines()
	value := strconv.atoi(pref_value(lines, 'transition')) or { 0 }
	return SlidePrefs{
		transition:      SlideTransition.from(value) or { SlideTransition.none }
		auto_fit_titles: pref_value(lines, 'auto_fit_titles') == '1'
	}
}

fn (prefs SlidePrefs) text() string {
	return 'transition = ${int(prefs.transition)}\nauto_fit_titles = ${int(prefs.auto_fit_titles)}\n'
}

fn plain_title(body string) string {
	_, content := split_slide_style(body)
	mut fence := DeckFence{}
	for line in content.split_into_lines() {
		mut trim := line.trim_space()
		if trim == '' || fence.code_line(trim) {
			continue
		}
		if trim.starts_with('#') {
			trim = trim.trim_left('#').trim_space()
		}
		title := vtk.markdown_plain(trim).trim_space()
		if title != '' {
			return if title.runes().len > 48 { title.runes()[..48].string() + '…' } else { title }
		}
	}
	return 'Untitled slide'
}

fn find_slide(deck &Deck, id int) int {
	for i, slide in deck.slides {
		if slide.id == id {
			return i
		}
	}
	return -1
}

fn (deck &Deck) text() string {
	mut parts := []string{cap: deck.slides.len}
	for slide in deck.slides {
		mut body := deck_field(slide.body, false)
		if slide.hidden { body = '${hidden_slide_marker}\n\n${body}' }
		notes := deck_field(slide.notes, true)
		if notes == '' {
			parts << body
		} else {
			parts << '${body}\n\n${notes_open}\n${notes}\n${notes_close}'
		}
	}
	return parts.join(slide_separator_written) + '\n'
}

fn fence_length(line string, marker u8) int {
	mut length := 0
	for length < line.len && line[length] == marker { length++ }
	return length
}

struct DeckFence {
mut:
	marker u8
	width  int
}

// Returns true for the opening, contents, and closing line of a code fence.
fn (mut fence DeckFence) code_line(trimmed string) bool {
	if fence.marker != 0 {
		length := fence_length(trimmed, fence.marker)
		if length >= fence.width && trimmed[length..].trim_space() == '' { fence.marker = 0 }
		return true
	}
	if trimmed.len == 0 || trimmed[0] !in [u8(`\``), u8(`~`)] { return false }
	length := fence_length(trimmed, trimmed[0])
	if length < 3 { return false }
	fence.marker = trimmed[0]
	fence.width = length
	return true
}

// Escape only text that could be mistaken for deck structure.
fn deck_field(text string, speaker_notes bool) string {
	body := text.trim('\n')
	mut fence := DeckFence{}
	for line in body.split_into_lines() {
		trimmed := line.trim_space()
		if !speaker_notes && fence.code_line(trimmed) { continue }
		if trimmed.starts_with(encoded_text_prefix) || (speaker_notes && trimmed == notes_close)
			|| (!speaker_notes && trimmed in [slide_separator, notes_open, hidden_slide_marker]) {
			return encoded_text_prefix + base64.encode_str(body) + ' -->'
		}
	}
	return if fence.marker != 0 { encoded_text_prefix + base64.encode_str(body) + ' -->' } else { body }
}

fn read_deck_field(lines []string) string {
	text := lines.join('\n').trim('\n')
	if text.starts_with(encoded_text_prefix) && text.ends_with(' -->') && !text.contains('\n') {
		encoded := text[encoded_text_prefix.len..text.len - 4]
		decoded := base64.decode_str(encoded)
		if base64.encode_str(decoded) == encoded { return decoded }
	}
	return text
}

fn parse_deck(text string) []Slide {
	mut slides := []Slide{}
	mut body := []string{}
	mut notes := []string{}
	mut in_notes := false
	mut hidden := false
	mut fence := DeckFence{}
	for line in text.replace('\r\n', '\n').split('\n') {
		trimmed := line.trim_space()
		if in_notes {
			if trimmed == notes_close { in_notes = false } else { notes << line }
		} else if fence.code_line(trimmed) {
			body << line
		} else if trimmed == slide_separator {
			slides << Slide{id: slides.len + 1, body: read_deck_field(body), notes: read_deck_field(notes), hidden: hidden}
			body = []
			notes = []
			hidden = false
		} else if trimmed == notes_open {
			in_notes = true
		} else if trimmed == hidden_slide_marker {
			hidden = true
		} else {
			body << line
		}
	}
	if in_notes {
		body << notes_open
		body << notes
		notes = []
	}
	slides << Slide{id: slides.len + 1, body: read_deck_field(body), notes: read_deck_field(notes), hidden: hidden}
	return slides
}

fn demo_deck() []Slide {
	mut slides := []Slide{}
	slides << Slide{
		id:    1
		body:  '# VTK Slides\n\nA terminal presentation tool built with **VTK**.\n\nPress **F5** to present.'
		notes: 'Welcome. These notes stay in the speaker view and are hidden while presenting.'
	}
	slides << Slide{
		id:    2
		body:  '# Features\n\n- Edit each slide in **Markdown**\n- Reorder, clone and delete slides\n- Draw rectangles and lines with colors\n- Insert images and charts\n\n```slide\nrect 62 10 30 30 #59adff\nline 8 84 92 84 #ffd114\n```'
		notes: 'Mention that shapes accept #rrggbb colors, and that charts and images also live inside Markdown.'
	}
	slides << Slide{
		id:    3
		body:  '# Quarterly results\n\n```chart columns|Revenue\n|Q1|Q2|Q3|Q4\nRevenue|12|18|15|24\nPlan|10|14|18|20\n```'
		notes: 'Walk through the two series. The chart is rendered from a fenced chart block.'
	}
	return slides
}

fn (deck &Deck) base_dir() string {
	return if deck.path == '' { os.getwd() } else { os.dir(deck.path) }
}

fn read_deck_file(path string) !string {
	stat := os.stat(path)!
	if stat.get_filetype() != .regular { return error('Not a regular deck file: ${path}') }
	return os.read_file(path)
}

fn (mut deck Deck) watch_file(text string, mut app vtk.App) {
	deck.saved_file_text = text
	deck.declined_file_text = none
	if deck.reload_hook == 0 {
		deck.reload_hook = app.every(1000, fn [mut deck] (mut app vtk.App) {
			deck.check_for_reload(mut app)
		})
	}
}

fn deck_destroyed(mut window vtk.Ctl, mut app vtk.App) {
	mut deck := window.context[Deck]() or { return }
	if deck.reload_hook != 0 {
		app.cancel_hook(deck.reload_hook)
		deck.reload_hook = 0
	}
}

fn (mut deck Deck) check_for_reload(mut app vtk.App) {
	focus := app.focused_ctl() or { return }
	if focus.owner_window() != ?&vtk.Ctl(deck.window) { return }
	path := deck.path
	text := read_deck_file(path) or { return }
	if text == deck.saved_file_text {
		deck.declined_file_text = none
		return
	}
	if deck.declined_file_text == ?string(text) { return }
	filename := os.file_name(path)
	prompt := '${filename} changed on disk.' + if deck.dirty { '\nReloading will discard unsaved changes.' } else { '' }
	choice := app.choice_for(deck.window, 'Reload slides?', ['Keep editing', 'Reload'], 2, prompt: prompt)
	if deck.window.is_closed() || deck.path != path { return }
	if choice != 1 {
		deck.declined_file_text = text
		return
	}
	latest := read_deck_file(path) or {
		app.notify(err.msg(), 3000)
		return
	}
	deck.load_text(latest, deck.current, mut app)
}

fn (mut deck Deck) save(save_as bool, mut app vtk.App) bool {
	mut path := deck.path
	if path == '' || save_as {
		path = app.file_save_for(deck.window, 'Save slides',
			if path == '' { 'slides.md' } else { path }) or { return false }
	}
	if path == '' { return false }
	if os.abs_path(path) == os.abs_path(deck.path) {
		if text := read_deck_file(path) {
			if text != deck.saved_file_text && !app.confirm_for(deck.window, 'Overwrite slides?',
				'This deck changed on disk. Overwrite the disk version?') {
				return false
			}
		}
	} else if !common.confirm_replace(mut app, deck.window, path) {
		return false
	}
	text := deck.text()
	vtk.save_atomic(path, text) or {
		app.notify(err.msg(), 3000)
		return false
	}
	deck.path = path
	deck.watch_file(text, mut app)
	deck.saved_revision = deck.revision()
	deck.last_text_edit = 0
	deck.dirty = false
	deck.refresh()
	app.notify('Saved ${path}', 1500)
	return true
}

fn (mut deck Deck) open(recent ?string, mut app vtk.App) {
	if deck.dirty && !app.confirm_for(deck.window, 'Unsaved slides',
		'Discard unsaved changes and open another deck?') {
		return
	}
	path := recent or {
		directory := if deck.path == '' { os.getwd() } else { os.dir(deck.path) }
		app.file_pick_for(deck.window, directory) or { return }
	}
	text := read_deck_file(path) or {
		app.notify(err.msg(), 3000)
		return
	}
	deck.path = path
	deck.load_text(text, 0, mut app)
	app.remember_recent_file(recent_scope, path)
	app.notify('Opened ${path}', 1500)
}

fn (mut deck Deck) load_text(text string, index int, mut app vtk.App) {
	deck.slides = parse_deck(text)
	deck.next_id = deck.slides.len + 1
	deck.watch_file(text, mut app)
	deck.reset_history()
	deck.sync_presentation(mut app)
	deck.rebuild_thumbnails(mut app)
	deck.select(index, mut app)
}

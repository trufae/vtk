// VTK Files is a file manager for the VTK desktop. It offers Windows Explorer
// style list, icon and column views, sorting, Shift/Ctrl multi-selection and
// drag and drop between windows, the desktop and the host terminal.
module files

import math
import os
import time
import vtk
import vtk.app.programs.common
import vtk.app.programs.pics

struct SortEntry {
	label string
	by    SortBy
}

const sort_entries = [SortEntry{'Name', .name}, SortEntry{'Size', .size}, SortEntry{'Type', .kind},
	SortEntry{'Modified', .date}]

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Files'
	icon:        'F'
	icon_art:    ' ___    \n|   \\___\n|      |\n|______|'
	description: 'Browse and manage files'
	category:    'utilities'
	author:      'pancake'
}
const title_prefix = app_info.name + ' - '

// Shared state is heap allocated once and referenced by every Files window, so
// any window can read the drag state without module globals.
struct Shared {
mut:
	app            &vtk.App @[required]
	favorites_path string @[required]
	favorites      []vtk.FileFavorite
	panes          []&Pane
	drag           Drag
}

@[heap]
struct Pane {
mut:
	id          int
	shared      &Shared @[required]
	win         &vtk.Ctl @[required]
	canvas      &vtk.Ctl @[required]
	status      &vtk.Ctl @[required]
	path_field  &vtk.Ctl @[required]
	favorites_menu ?&vtk.Ctl
	path        string
	issue       string
	scan_capped bool
	entries     []Entry
	thumbnails  pics.Thumbnails
	selected    map[string]i64 // Selected paths and their sizes in bytes.
	cursor      int = -1
	cursor_path string
	anchor      int = -1
	anchor_path string
	view        View
	sort        SortBy
	descending  bool
	show_hidden bool
	history     []string
	ahead       []string
	cols        []Column
	pressing    bool
	press_empty bool
	press_x     int
	press_y     int
	marquee     ?vtk.Rect
	last_click  i64
	last_path   string
	typed       string
	typed_at    i64
}

// pane_from resolves the window or control that owns a Pane.
fn pane_from(c &vtk.Ctl) ?&Pane {
	return c.context[Pane]()
}

// ---------------------------------------------------------------------------
// Pane state
// ---------------------------------------------------------------------------

fn (mut p Pane) refresh() {
	p.thumbnails.clear(mut p.shared.app)
	p.issue = ''
	p.entries, p.scan_capped = read_entries(p.path, p.show_hidden) or {
		p.issue = err.msg()
		[]Entry{}, false
	}
	mut keep := map[string]i64{}
	for e in p.entries {
		if e.path in p.selected { keep[e.path] = e.size }
	}
	p.selected = keep
	p.sort_listing()
	if p.cursor < 0 && p.entries.len > 0 {
		p.cursor = 0
		p.cursor_path = p.entries[0].path
	}
	if p.cursor < 0 { p.cursor_path = '' }
	if p.view == .columns { p.build_columns() }
	p.path_field.set_text(p.path)
	p.path_field.cursor = 0
	p.win.set_text(title_prefix + os.base(p.path))
	p.ensure_visible()
	p.update_status()
	p.canvas.invalidate()
}

fn (mut p Pane) navigate(path string, remember bool) bool {
	target := os.real_path(path)
	if !os.is_dir(target) {
		p.status.set_text('Not a folder: ${path}')
		return false
	}
	if target == p.path {
		p.refresh()
		return true
	}
	if remember {
		p.history << p.path
		p.ahead = []string{}
	}
	p.path = target
	p.selected = map[string]i64{}
	p.cursor = -1
	p.cursor_path = ''
	p.anchor = -1
	p.anchor_path = ''
	p.canvas.top = 0
	p.refresh()
	return true
}

fn (mut p Pane) ensure_visible() {
	grid := p.entry_grid()
	row := math.max(0, p.cursor) / grid.cols
	top := vtk.clamp(p.canvas.top, row - math.max(1, grid.rows) + 1, row)
	p.canvas.top = vtk.clamp(top, 0, grid.row_count(p.entries.len) - grid.rows)
}

fn (mut p Pane) update_status() {
	mut parts := []string{}
	if p.scan_capped {
		parts << 'Scan capped at ${scan_limit} names'
	} else if p.view == .columns && p.cols.any(it.scan_capped) {
		parts << 'Column scan capped at ${scan_limit} names'
	}
	if p.issue != '' {
		parts << p.issue
	} else {
		parts << '${p.entries.len} items'
		mut total := i64(0)
		for _, size in p.selected { total += size }
		if p.selected.len > 0 { parts << '${p.selected.len} selected (${size_text(total)})' }
		parts << match p.view {
			.list { 'List' }
			.icons { 'Icons' }
			.columns { 'Columns' }
		}
		parts << 'Sort: ${p.sort} ${if p.descending { 'desc' } else { 'asc' }}'
	}
	p.status.set_text(parts.join(' · '))
}

fn (mut p Pane) select_only(index int) {
	p.selected = map[string]i64{}
	if index >= 0 && index < p.entries.len {
		e := p.entries[index]
		p.selected[e.path] = e.size
		p.anchor = index
		p.anchor_path = e.path
	}
}

fn (mut p Pane) range_to(index int) {
	from := if p.anchor >= 0 { p.anchor } else { index }
	lo, hi := if from <= index { from, index } else { index, from }
	p.selected = map[string]i64{}
	for i in math.max(0, lo) .. math.min(hi + 1, p.entries.len) {
		e := p.entries[i]
		p.selected[e.path] = e.size
	}
}

fn (mut p Pane) toggle(index int) {
	if index < 0 || index >= p.entries.len { return }
	e := p.entries[index]
	if e.path in p.selected { p.selected.delete(e.path) } else { p.selected[e.path] = e.size }
	p.anchor = index
	p.anchor_path = e.path
}

fn (mut p Pane) chosen_paths() []string {
	mut paths := []string{}
	for e in p.entries {
		if e.path in p.selected { paths << e.path }
	}
	if paths.len == 0 {
		if p.cursor >= 0 && p.cursor < p.entries.len { paths << p.entries[p.cursor].path }
	}
	return paths
}

fn (mut p Pane) cursor_entry() ?Entry {
	if p.cursor < 0 || p.cursor >= p.entries.len { return none }
	return p.entries[p.cursor]
}

fn (mut p Pane) set_cursor(index int, extend bool) {
	if p.entries.len == 0 { return }
	next := vtk.clamp(index, 0, p.entries.len - 1)
	p.cursor = next
	p.cursor_path = p.entries[next].path
	if extend {
		if p.anchor_path == '' {
			p.anchor = next
			p.anchor_path = p.entries[next].path
		}
		p.range_to(next)
	} else {
		p.select_only(next)
	}
	p.ensure_visible()
	p.update_status()
	p.canvas.invalidate_paint()
}

fn (mut p Pane) move_cursor(delta int, extend bool) {
	if p.entries.len == 0 { return }
	base := if p.cursor < 0 { 0 } else { p.cursor + delta }
	p.set_cursor(base, extend)
}

// ---------------------------------------------------------------------------
// Mouse
// ---------------------------------------------------------------------------

fn (mut p Pane) press(e vtk.Event, mut app vtk.App) {
	column, index := hit_entry(p, e.x, e.y)
	p.pressing = true
	p.press_x = e.x
	p.press_y = e.y
	p.press_empty = index < 0
	p.marquee = none
	if p.press_empty {
		if !e.ctrl && !e.shift {
			p.selected = map[string]i64{}
			p.anchor = -1
			p.anchor_path = ''
			p.update_status()
			p.canvas.invalidate_paint()
		}
		return
	}
	entry := entry_at(p, column, index) or { return }
	now := time.ticks()
	double := now - p.last_click < 400 && p.last_path == entry.path
	p.last_click = now
	p.last_path = entry.path
	if double {
		p.last_path = ''
		p.pressing = false
		p.open(mut app, entry)
		return
	}
	if column >= 0 && column < p.cols.len - 1 {
		// Ancestor column: jump to that folder.
		dir := if entry.dir { entry.path } else { p.cols[column].path }
		p.navigate(dir, true)
		p.pressing = false
		return
	}
	if column >= 0 {
		p.selected = {entry.path: entry.size}
		p.anchor = -1
		p.anchor_path = entry.path
		p.update_status()
		p.canvas.invalidate_paint()
		return
	}
	if e.ctrl {
		p.toggle(index)
		p.cursor = index
		p.cursor_path = entry.path
	} else if e.shift && p.anchor >= 0 {
		p.range_to(index)
		p.cursor = index
		p.cursor_path = entry.path
	} else if entry.path !in p.selected {
		p.select_only(index)
		p.cursor = index
		p.cursor_path = entry.path
	} else {
		p.cursor = index
		p.cursor_path = entry.path
	}
	p.ensure_visible()
	p.update_status()
	p.canvas.invalidate_paint()
}

fn pane_mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut p := pane_from(c) or { return false }
	if e.button in [.wheel_up, .wheel_down, .wheel_left, .wheel_right] { return false }
	if !c.has_mouse_capture() {
		p.pressing = false
		p.marquee = none
		cancel_drag(mut app, mut p.shared)
		if e.pressed && !e.motion && e.button == .left {
			p.press(e, mut app)
			return true
		}
		return false
	}
	if p.shared.drag.active {
		if !e.pressed && !e.motion && e.button in [.left, .none] {
			finish_drag(mut app, mut p.shared, e)
		} else {
			update_drag(mut app, mut p.shared, e)
		}
		return true
	}
	if p.pressing {
		if e.motion {
			p.drag_motion(e, mut app)
		} else if !e.pressed && !e.motion {
			p.pressing = false
			p.marquee = none
		}
	}
	return true
}

// ---------------------------------------------------------------------------
// Opening, renaming, deleting
// ---------------------------------------------------------------------------

fn (mut p Pane) open(mut app vtk.App, e Entry) {
	if e.dir {
		if p.shared.raise_folder(mut app, e.path) == none { p.navigate(e.path, true) }
		return
	}
	open_with(mut app, p.win, e)
}

fn (mut p Pane) activate(mut app vtk.App) {
	if entry := p.cursor_entry() { p.open(mut app, entry) }
}

fn (mut p Pane) rename_cursor(mut app vtk.App) {
	entry := p.cursor_entry() or { return }
	name := app.prompt_for(none, 'Rename', 'New name for ${entry.name}', entry.name) or { return }
	if name == '' || name == entry.name { return }
	target := os.join_path(p.path, name)
	if os.exists(target) {
		app.msgbox_for(none, 'Rename', '${name} already exists')
		return
	}
	os.mv(entry.path, target) or {
		app.msgbox_for(none, 'Rename', err.msg())
		return
	}
	p.cursor_path = target
	p.refresh()
}

fn (mut p Pane) delete_selection(mut app vtk.App) {
	paths := p.chosen_paths()
	if paths.len == 0 { return }
	question := if paths.len == 1 {
		'Delete ${os.base(paths[0])}?'
	} else {
		'Delete ${paths.len} items?'
	}
	if !app.confirm_for(none, 'Delete', question) { return }
	mut failed := ''
	for path in paths {
		if os.is_dir(path) {
			os.rmdir_all(path) or { failed = err.msg() }
		} else {
			os.rm(path) or { failed = err.msg() }
		}
	}
	if failed != '' { app.msgbox_for(none, 'Delete', failed) }
	p.selected = map[string]i64{}
	p.refresh()
}

fn (mut p Pane) new_folder(mut app vtk.App) {
	name := app.prompt_for(none, 'New folder', 'Folder name', 'untitled') or { return }
	if name == '' { return }
	path := os.join_path(p.path, name)
	os.mkdir(path) or {
		app.msgbox_for(none, 'New folder', err.msg())
		return
	}
	p.cursor_path = path
	p.refresh()
}

// ---------------------------------------------------------------------------
// Keyboard
// ---------------------------------------------------------------------------

fn pane_key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut p := pane_from(c) or { return false }
	if e.kind == .paste {
		return p.import_text(mut app, e.text)
	}
	if e.kind != .key { return false }
	key := if e.ctrl || e.alt || e.shift {
		e.key
	} else {
		match e.key {
			`h` { int(vtk.Key.left) }
			`j` { int(vtk.Key.down) }
			`k` { int(vtk.Key.up) }
			`l` { int(vtk.Key.right) }
			else { e.key }
		}
	}
	if p.shared.drag.active && key == int(vtk.Key.escape) {
		cancel_drag(mut app, mut p.shared)
		return true
	}
	if key == int(vtk.Key.escape) {
		if p.selected.len > 0 {
			p.selected = map[string]i64{}
			p.update_status()
			p.canvas.invalidate_paint()
			return true
		}
		return false
	}
	if e.ctrl {
		match key {
			`a` { return p.perform(.select_all, mut app) }
			`h` { return p.perform(.toggle_hidden, mut app) }
			`n` { return p.perform(.new_window, mut app) }
			`q` { return p.perform(.close_window, mut app) }
			`r` { return p.perform(.refresh, mut app) }
			`l` { return p.perform(.focus_location, mut app) }
			`v` { return p.perform(.import_files, mut app) }
			else {}
		}
	}
	if (e.alt || (e.ctrl && !e.shift)) && key in [int(vtk.Key.left), int(vtk.Key.right)] {
		if key == int(vtk.Key.left) { p.go_back() } else { p.go_forward() }
		return true
	}
	match key {
		int(vtk.Key.up), int(vtk.Key.down) {
			step := p.entry_grid().cols
			p.move_cursor(if key == int(vtk.Key.up) { -step } else { step }, e.shift)
			return true
		}
		int(vtk.Key.left) {
			if p.view == .icons && !e.shift {
				p.move_cursor(-1, false)
			} else {
				p.go_up()
			}
			return true
		}
		int(vtk.Key.right) {
			if p.view == .icons && !e.shift {
				p.move_cursor(1, false)
			} else {
				p.activate(mut app)
			}
			return true
		}
		int(vtk.Key.home) {
			p.set_cursor(0, e.shift)
			return true
		}
		int(vtk.Key.end) {
			p.set_cursor(p.entries.len - 1, e.shift)
			return true
		}
		int(vtk.Key.page_up), int(vtk.Key.page_down) {
			grid := p.entry_grid()
			step := grid.cols * math.max(1, grid.rows)
			p.move_cursor(if key == int(vtk.Key.page_up) { -step } else { step }, e.shift)
			return true
		}
		int(vtk.Key.enter) {
			p.activate(mut app)
			return true
		}
		int(vtk.Key.backspace) {
			p.go_up()
			return true
		}
		int(vtk.Key.delete) { return p.perform(.delete_items, mut app) }
		int(vtk.Key.space) {
			if p.cursor >= 0 {
				p.toggle(p.cursor)
				p.update_status()
				p.canvas.invalidate_paint()
			}
			return true
		}
		int(vtk.Key.f2) { return p.perform(.rename, mut app) }
		int(vtk.Key.f3) {
			p.cycle_view()
			return true
		}
		int(vtk.Key.f5) { return p.perform(.refresh, mut app) }
		else {
			if !e.ctrl && !e.alt && key >= 32 && key < 127 {
				p.type_ahead(rune(key).str())
				return true
			}
		}
	}
	return false
}

fn (mut p Pane) type_ahead(text string) {
	if time.ticks() - p.typed_at > 900 { p.typed = '' }
	p.typed += text.to_lower()
	p.typed_at = time.ticks()
	for i, entry in p.entries {
		if entry.name.to_lower().starts_with(p.typed) {
			p.set_cursor(i, false)
			p.scroll_cursor()
			return
		}
	}
}

fn (mut p Pane) scroll_cursor() {
	p.ensure_visible()
	p.canvas.invalidate_paint()
}

fn (mut p Pane) cycle_view() {
	view := match p.view {
		.list { View.icons }
		.icons { View.columns }
		.columns { View.list }
	}
	set_view(mut p, view)
}

fn (mut p Pane) go_up() {
	parent := os.dir(p.path)
	if parent != p.path { p.navigate(parent, true) }
}

fn (mut p Pane) go_back() {
	if p.history.len == 0 { return }
	previous := p.history.pop()
	p.ahead << p.path
	p.navigate(previous, false)
}

fn (mut p Pane) go_forward() {
	if p.ahead.len == 0 { return }
	next := p.ahead.pop()
	p.history << p.path
	p.navigate(next, false)
}

// ---------------------------------------------------------------------------
// Menus and window creation
// ---------------------------------------------------------------------------

enum FilesAction {
	new_window
	new_folder
	open_item
	close_window
	select_all
	copy_paths
	copy_to_desktop
	import_files
	rename
	delete_items
	list
	icons
	columns
	toggle_hidden
	refresh
	back
	forward
	up
	home
	focus_location
	add_favorite
	manage_favorites
	help
	about
}

fn set_view(mut p Pane, view View) {
	p.view = view
	p.canvas.top = 0
	p.canvas.scrollbar = view != .columns
	if view == .columns { p.build_columns() }
	p.update_status()
	p.canvas.invalidate()
}

fn (mut p Pane) perform(action FilesAction, mut app vtk.App) bool {
	match action {
		.new_window { new_files_window(mut app, p.shared, p.path) }
		.new_folder { p.new_folder(mut app) }
		.open_item { p.activate(mut app) }
		.close_window { app.close(mut p.win) }
		.select_all {
			p.selected = map[string]i64{}
			for entry in p.entries { p.selected[entry.path] = entry.size }
			p.update_status()
			p.canvas.invalidate_paint()
		}
		.copy_paths {
			paths := p.chosen_paths()
			app.clipboard_set(paths.join('\n'))
			if paths.len > 0 { app.notify('Copied ${paths.len} path(s)', 1500) }
		}
		.copy_to_desktop {
			desktop := app.desktop_surface.directory
			if desktop != '' { transfer(mut app, p.shared, p.chosen_paths(), desktop, true) }
		}
		.import_files { return p.import_text(mut app, app.clipboard_text()) }
		.rename { p.rename_cursor(mut app) }
		.delete_items { p.delete_selection(mut app) }
		.list { set_view(mut p, .list) }
		.icons { set_view(mut p, .icons) }
		.columns { set_view(mut p, .columns) }
		.toggle_hidden {
			p.show_hidden = !p.show_hidden
			p.refresh()
		}
		.refresh {
			p.shared.reload_favorites(mut app)
			p.refresh()
		}
		.back { p.go_back() }
		.forward { p.go_forward() }
		.up { p.go_up() }
		.home { p.navigate(os.home_dir(), true) }
		.focus_location { app.set_focus(p.path_field) }
		.add_favorite { p.add_favorite(mut app) }
		.manage_favorites { p.manage_favorites(mut app) }
		.help {
			app.msgbox_for(p.win, 'Using Files', 'Ctrl-L focuses the location field.\n'
				+ 'Press Enter or click Go to navigate.\n'
				+ 'Use h/j/k/l or the arrow keys to browse files.\n'
				+ 'Ctrl-Left and Ctrl-Right browse location history.\n'
				+ 'F3 cycles the layout. F5 refreshes.\n'
				+ 'Shift-click selects a range.\n'
				+ 'Ctrl-Shift-click toggles an item.\n'
				+ 'Right-click or Ctrl-click opens item and folder actions.\n'
				+ 'Drag files between folders.\n'
				+ 'Hold Ctrl to copy or Shift to move.')
		}
		.about { app.about_app_for(p.win, app_info) }
	}
	return true
}

fn menu_action(mut c vtk.Ctl, mut app vtk.App) {
	mut p := pane_from(c) or { return }
	action := FilesAction.from(c.data) or { return }
	p.perform(action, mut app)
}

fn window_key(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	if e.key != int(vtk.Key.f1) { return false }
	mut p := pane_from(c) or { return false }
	return p.perform(.help, mut app)
}

fn menu_item(mut menu vtk.Ctl, p &Pane, label string, action FilesAction, options vtk.MenuItemOptions) {
	mut item := menu.menu_item(label, menu_action, options)
	item.set_context(p)
	item.data = i64(action)
}

fn pane_context_menu(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut p := pane_from(c) or { return false }
	column, index := hit_entry(p, e.x, e.y)
	mut menu := vtk.context_menu()
	p.last_path = ''
	app.set_focus(c)
	if entry := entry_at(p, column, index) {
		if column >= 0 && column < p.cols.len - 1 {
			menu.menu_item('Open', fn [mut p, entry] (mut _ vtk.Ctl, mut app vtk.App) { p.open(mut app, entry) })
			menu.menu_item('Copy path', fn [entry] (mut _ vtk.Ctl, mut app vtk.App) { app.clipboard_set(entry.path) })
		} else {
			if entry.path !in p.selected { p.select_only(index) }
			p.cursor = index
			p.cursor_path = entry.path
			p.update_status()
			menu_item(mut menu, p, 'Open', .open_item, shortcut: 'Enter')
			menu_item(mut menu, p, 'Copy paths', .copy_paths)
			menu_item(mut menu, p, 'Rename...', .rename, shortcut: 'F2')
			menu_item(mut menu, p, 'Delete...', .delete_items, shortcut: 'Del')
			if app.desktop_surface.directory != '' {
				menu_item(mut menu, p, 'Copy to Desktop', .copy_to_desktop)
			}
		}
	} else {
		menu_item(mut menu, p, 'New folder...', .new_folder)
		menu_item(mut menu, p, 'Paste files', .import_files, shortcut: 'Ctrl-V')
		menu_item(mut menu, p, 'Refresh', .refresh, shortcut: 'F5')
	}
	c.set_menu(mut menu)
	return true
}

fn add_menus(mut win vtk.Ctl, mut p Pane) {
	mut file := win.add_menu('File')
	menu_item(mut file, p, 'New window', .new_window, shortcut: 'Ctrl-N')
	menu_item(mut file, p, 'New folder...', .new_folder)
	menu_item(mut file, p, 'Open', .open_item, shortcut: 'Enter')
	file.add_recent_files('files', open_recent_file)
	file.menu_separator()
	menu_item(mut file, p, 'Close window', .close_window, shortcut: 'Ctrl-Q')

	mut edit := win.add_menu('Edit')
	menu_item(mut edit, p, 'Select all', .select_all, shortcut: 'Ctrl-A')
	menu_item(mut edit, p, 'Copy paths', .copy_paths)
	menu_item(mut edit, p, 'Paste files', .import_files, shortcut: 'Ctrl-V')
	edit.menu_separator()
	menu_item(mut edit, p, 'Rename...', .rename, shortcut: 'F2')
	menu_item(mut edit, p, 'Delete...', .delete_items, shortcut: 'Del')

	mut view := win.add_menu('View')
	menu_item(mut view, p, 'List', .list)
	menu_item(mut view, p, 'Icons', .icons)
	menu_item(mut view, p, 'Columns', .columns)
	mut sort := view.add_menu('Sort by')
	for entry in sort_entries {
		mut item := sort.menu_item(entry.label, choose_sort)
		item.data = i64(entry.by)
		item.set_context(p)
	}
	view.menu_separator()
	menu_item(mut view, p, 'Show / hide hidden files', .toggle_hidden, shortcut: 'Ctrl-H')
	menu_item(mut view, p, 'Refresh', .refresh, shortcut: 'F5')
	mut navigate := view.add_menu('Navigate')
	menu_item(mut navigate, p, 'Back', .back, shortcut: 'Ctrl-Left')
	menu_item(mut navigate, p, 'Forward', .forward, shortcut: 'Ctrl-Right')
	menu_item(mut navigate, p, 'Up', .up, shortcut: 'Backspace')
	menu_item(mut navigate, p, 'Home folder', .home)
	menu_item(mut navigate, p, 'Edit location', .focus_location, shortcut: 'Ctrl-L')

	p.favorites_menu = win.add_menu('Favorites')
	mut help := win.add_menu('Help')
	menu_item(mut help, p, 'Using Files', .help, shortcut: 'F1')
	menu_item(mut help, p, 'About', .about)
}

fn choose_sort(mut c vtk.Ctl, mut _ vtk.App) {
	mut p := pane_from(c) or { return }
	by := SortBy.from(c.data) or { return }
	if p.sort == by {
		p.descending = !p.descending
	} else {
		p.sort = by
		p.descending = false
	}
	p.sort_listing()
	if p.view == .columns { p.sort_columns() }
	p.ensure_visible()
	p.update_status()
	p.canvas.invalidate_paint()
}

fn path_submitted(mut c vtk.Ctl, mut app vtk.App) {
	mut p := pane_from(c) or { return }
	text := os.expand_tilde_to_home(p.path_field.text())
	if text == '' {
		app.set_focus(p.path_field)
		return
	}
	target := if os.is_abs_path(text) { text } else { os.join_path(p.path, text) }
	file := os.is_file(target)
	if !p.navigate(if file { os.dir(target) } else { target }, true) {
		app.set_focus(p.path_field)
		return
	}
	if file {
		index := p.index_of(os.join_path(p.path, os.base(target)))
		if index >= 0 { p.set_cursor(index, false) }
	}
	app.set_focus(p.canvas)
}

fn copy_focused_selection(mut app vtk.App) {
	if f := app.focused_ctl() {
		if f.kind == .canvas {
			if mut p := pane_from(f) {
				p.perform(.copy_paths, mut app)
				return
			}
		}
	}
	app.copy_focus()
}

fn window_destroyed(mut c vtk.Ctl, mut app vtk.App) {
	mut p := pane_from(c) or { return }
	p.thumbnails.clear(mut app)
	mut sh := p.shared
	if sh.drag.active && sh.drag.origin == p.id {
		sh.drag = Drag{}
	}
	for i, other in sh.panes {
		if other.id == p.id {
			sh.panes.delete(i)
			break
		}
	}
}

fn next_id(sh &Shared) int {
	mut highest := -1
	for p in sh.panes { highest = math.max(highest, p.id) }
	return highest + 1
}

fn new_files_window(mut app vtk.App, shared &Shared, path string) &Pane {
	if app.desktop_surface.directory == '' { app.overlay = draw_overlay }
	resolved := os.real_path(path)
	start := if os.is_dir(resolved) { resolved } else { os.home_dir() }
	mut win := app.window('Files', 84, 24, application_id: 'vtk.files')
	win.destroy = window_destroyed
	app.set_size_limits(mut win, 40, 8, 0, 0)

	mut field := vtk.entry(start, 0)
	mut go_button := vtk.button('Go')
	mut status := vtk.statusbar('')
	mut canvas := vtk.canvas(20, 10, paint_pane)
	mut p := &Pane{
		id:         next_id(shared)
		shared:     shared
		win:        win
		canvas:     canvas
		status:     status
		path_field: field
		path:       start
		sort:       .name
		view:       .list
	}
	win.set_context(p)
	win.keyfn = window_key
	add_menus(mut win, mut p)
	field.set_context(p)
	field.submit = path_submitted
	go_button.set_context(p)
	go_button.changed = path_submitted

	canvas.expand = true
	canvas.focusable = true
	canvas.mouse_capture = true
	canvas.scrollbar = true
	canvas.canvas_rows = pane_rows
	canvas.set_context(p)
	canvas.mousefn = pane_mouse
	canvas.prepare_context_menu = pane_context_menu
	canvas.keyfn = pane_key

	mut location := vtk.toolbar()
	location.add(mut field)
	location.add(mut go_button)

	mut body := vtk.box(true)
	body.add(mut location)
	body.add(mut canvas)
	body.add(mut status)
	win.add(mut body)
	app.set_default_focus(mut win, canvas)
	p.shared.panes << p
	p.shared.reload_favorites(mut app)
	p.refresh()
	app.set_focus(canvas)
	return p
}

fn existing_shared(app &vtk.App) ?&Shared {
	for w in app.window_list() {
		if w.is_closed() { continue }
		if p := pane_from(w) { return p.shared }
	}
	return none
}

fn shared_for(mut app vtk.App) &Shared {
	return existing_shared(app) or { &Shared{ app: app, favorites_path: vtk.file_favorites_path() } }
}

// refresh_folders updates Files and desktop icons after another app changes a file.
pub fn refresh_folders(mut app vtk.App, source string, destination string) {
	if shared_state := existing_shared(app) {
		for pane in shared_state.panes {
			if pane.path == source || pane.path == destination { pane.refresh() }
		}
	}
	if app.desktop_surface.directory in [source, destination] {
		if refresh := app.desktop_surface.refresh { refresh(mut app) }
	}
}

fn folder_window(panes []&Pane, path string) ?&Pane {
	for p in panes {
		if p.path == path && !p.win.is_closed() { return p }
	}
	return none
}

fn (sh &Shared) raise_folder(mut app vtk.App, path string) ?&Pane {
	mut p := folder_window(sh.panes, os.real_path(path)) or { return none }
	app.raise(mut p.win)
	return p
}

fn show_folder(mut app vtk.App, path string) &Pane {
	sh := shared_for(mut app)
	return sh.raise_folder(mut app, path) or { new_files_window(mut app, sh, path) }
}

pub fn launch(mut app vtk.App) {
	launch_request(mut app, common.LaunchRequest{})
}

pub fn launch_request(mut app vtk.App, request common.LaunchRequest) {
	mut pane := if path := request.first_path() { show_folder(mut app, path) } else {
		new_files_window(mut app, shared_for(mut app), os.home_dir())
	}
	if '--icons' in request.args { set_view(mut pane, .icons) }
	if '--columns' in request.args { set_view(mut pane, .columns) }
}

pub fn run_args(args []string) {
	if common.forward_launch('files', args) { return }
	mut app := vtk.new_app()
	app.start_programs = true
	app.ctrl_c = .callback
	app.ctrl_c_handler = copy_focused_selection
	app.native_clipboard = true
	common.run(mut app, fn [args] (mut app vtk.App) {
		launch_request(mut app, common.LaunchRequest{ args: args })
		app.notify('Ctrl-N opens another Files window. Drag to move or hold Ctrl to copy. Paste file paths to import them.', 7000)
	})
}

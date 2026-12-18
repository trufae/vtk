module vtk

import os

pub struct FileFilter {
pub:
	label      string
	extensions []string
}

@[params]
pub struct FilePickOptions {
pub:
	filters      []FileFilter
	folders_only bool // Enter folders to browse, then choose the path shown in the field.
}

@[heap]
struct FilePicker {
	saving       bool
	folders_only bool
	favorites    []FileFavorite
mut:
	window    &Ctl @[required]
	field     &Ctl @[required]
	list      &Ctl @[required]
	directory string
	filename  string
	result    string
	names     []string
	suffixes  []string
}

fn file_picker_path(directory string, input string) string {
	path := expand_file_home(input)
	return os.abs_path(if os.is_abs_path(path) { path } else { os.join_path(directory, path) })
}

fn file_picker_parent(path string) string {
	// On Windows, os.dir drops the separator at a drive root.
	return os.norm_path(os.join_path(path, '..'))
}

fn (mut pick FilePicker) fill(path string) ! {
	directory := os.abs_path(path)
	mut names := os.ls(directory)!
	names.sort()
	if pick.saving && pick.field.text() != '' {
		typed := file_picker_path(pick.directory, pick.field.text())
		if !os.is_dir(typed) { pick.filename = os.base(typed) }
	}
	pick.directory = directory
	pick.names = names
	pick.field.set_text(if pick.saving && pick.filename != '' {
		os.join_path(directory, pick.filename)
	} else if pick.saving && !directory.ends_with(os.path_separator) {
		directory + os.path_separator
	} else {
		directory
	})
	if pick.saving { pick.field.cursor = pick.field.text().len }
	pick.show_files('')
}

fn (mut pick FilePicker) show_files(selection string) {
	pick.list.clear()
	pick.list.top = 0
	pick.list.tree_add(none, '..')
	for name in pick.names {
		if pick.folders_only && !os.is_dir(os.join_path(pick.directory, name)) { continue }
		if pick.suffixes.len > 0 {
			lower := name.to_lower()
			if !pick.suffixes.any(lower.ends_with(it)) && !os.is_dir(os.join_path(pick.directory, name)) {
				continue
			}
		}
		node := pick.list.tree_add(none, name) or { continue }
		if name == selection { pick.list.tree_select(node) }
	}
	selected := pick.list.tree_selection() or { return }
	if selection !in ['', '..'] && selected.text() != selection
		&& pick.field.text() == os.join_path(pick.directory, selection) {
		pick.field.set_text(pick.directory)
	}
}

fn (mut pick FilePicker) extension_filter(filters []FileFilter) ?&Ctl {
	mut types := combo()
	mut groups := [][]string{cap: filters.len + 1}
	for filter in filters {
		extensions := filter.extensions.map(it.trim_space().to_lower().trim_left('*.')).filter(it != '')
		if extensions.len == 0 { continue }
		groups << extensions.map('.' + it)
		types.add_item(filter.label)
	}
	if groups.len == 0 { return none }
	types.add_item('All files')
	groups << []string{}
	types.set_value(0, notify: false)
	pick.suffixes = groups[0]
	types.changed = fn [mut pick, groups] (mut choice Ctl, mut _ App) {
		pick.suffixes = groups[choice.get_value()] or { return }
		selection := if node := pick.list.tree_selection() { node.text() } else { '' }
		pick.show_files(selection)
	}
	mut row := box(false)
	row.add(mut label('File type'))
	row.add(mut types)
	return row
}

fn file_select(mut list Ctl, mut _ App) {
	mut pick := list.context[FilePicker]() or { return }
	node := list.selected_node or { return }
	path := os.join_path(pick.directory, node.caption)
	if !pick.saving || !os.is_dir(path) { pick.field.set_text(path) }
}

fn file_picker_mouse_row(list &Ctl, e Event) ?&Ctl {
	if e.button != .left || !e.pressed || e.motion || !list.content_rect().contains(e.x, e.y) { return none }
	if list.scrollbar && e.x == list.x + list.w - 1 { return none }
	line := list.tree_line_at(e.y) or { return none }
	return line.row.node
}

// Clicking the selected row opens it: folders are entered, files are accepted.
fn file_list_click(mut list Ctl, e Event, mut app App) bool {
	node := file_picker_mouse_row(&list, e) or { return false }
	if !same_ctl(list.selected_node, node) { return false }
	file_accept(mut list, mut app)
	return true
}

fn file_accept(mut c Ctl, mut app App) {
	mut pick := c.context[FilePicker]() or { return }
	path := if c.kind == .tree {
		node := c.selected_node or { return }
		os.join_path(pick.directory, node.caption)
	} else {
		if pick.field.text() == '' { return }
		file_picker_path(pick.directory, pick.field.text())
	}
	is_dir := os.is_dir(path)
	if pick.folders_only && !is_dir {
		app.notify('Choose an existing folder', 2500)
		return
	}
	if is_dir && (!pick.folders_only || c.kind == .tree) {
		pick.fill(path) or { app.notify(err.msg(), 2500) }
		return
	}
	if pick.saving {
		parent := file_picker_parent(path)
		if !os.is_dir(parent) {
			app.notify('Folder does not exist: ${parent}', 2500)
			return
		}
	}
	pick.result = path
	app.close(mut pick.window)
}

fn file_favorite_submit(mut list Ctl, mut app App) {
	mut pick := list.context[FilePicker]() or { return }
	node := list.selected_node or { return }
	pick.fill(pick.favorites[int(node.data)].expanded_path()) or { app.notify(err.msg(), 2500) }
}

fn file_favorite_click(mut list Ctl, e Event, mut app App) bool {
	node := file_picker_mouse_row(&list, e) or { return false }
	list.tree_select(node)
	list.scroll_hold = false
	app.set_focus(&list)
	file_favorite_submit(mut list, mut app)
	return true
}

// file_pick_for browses from directory and returns the selected path.
// Filters narrow the file list by extension. The first filter is selected initially.
pub fn (mut app App) file_pick_for(owner ?&Ctl, directory string, options FilePickOptions) ?string {
	title := if options.folders_only { 'Choose folder' } else { 'Open file' }
	return app.pick_file(owner, title, file_picker_path(os.getwd(), directory), '', false,
		options)
}

// file_save_for takes an optional initial file path and returns a destination.
// The caller handles writing and any confirmation before replacing a file.
pub fn (mut app App) file_save_for(owner ?&Ctl, title string, initial string) ?string {
	path := file_picker_path(os.getwd(), initial)
	directory := if os.is_dir(path) { path } else { file_picker_parent(path) }
	return app.pick_file(owner, title, directory, path, true)
}

fn (mut app App) pick_file(owner ?&Ctl, title string, directory string, initial string, saving bool, options FilePickOptions) ?string {
	if !app.can_own_dialog(owner) { return none }
	favorites := load_file_favorites(file_favorites_path()) or {
		app.notify(err.msg(), 3500)
		default_file_favorites()
	}
	mut pick := app.new_file_picker(title, directory, initial, saving, favorites, options)
	app.modal_for(mut pick.window, owner)
	result := pick.result
	app.destroy_ctl(mut pick.window)
	if result == '' { return none }
	return result
}

fn (mut app App) new_file_picker(title string, directory string, initial string, saving bool, favorites []FileFavorite, options FilePickOptions) &FilePicker {
	mut pick := &FilePicker{
		saving: saving
		folders_only: options.folders_only
		favorites: favorites
		window: app.window(title, 64, 18)
		field: entry(initial, 0)
		list: tree()
		directory: directory
	}
	mut body := box(true)
	mut address := toolbar()
	mut path_label := label('Path')
	pick.field.set_context(pick)
	pick.field.submit = file_accept
	address.add(mut path_label)
	address.add(mut pick.field)
	body.add(mut address)

	mut sidebar := tree()
	sidebar.set_context(pick)
	sidebar.submit = file_favorite_submit
	sidebar.mousefn = file_favorite_click
	for i, favorite in favorites {
		mut node := sidebar.tree_add(none, favorite.name) or { continue }
		node.data = i64(i)
	}
	mut places := group('Favorites')
	places.add(mut sidebar)

	pick.list.set_context(pick)
	pick.list.changed = file_select
	pick.list.submit = file_accept
	pick.list.mousefn = file_list_click
	mut files := group(if pick.folders_only { 'Folders' } else { 'Files' })
	files.add(mut pick.list)
	mut browser := split(false, 0)
	browser.add(mut places)
	browser.add(mut files)
	body.add(mut browser)

	if !saving && !pick.folders_only && options.filters.len > 0 {
		if mut filter := pick.extension_filter(options.filters) { body.add(mut filter) }
	}

	mut row := button_bar()
	mut accept := button(if saving { 'Save' } else if pick.folders_only { 'Choose' } else { 'Open' })
	accept.set_context(pick)
	accept.changed = file_accept
	mut cancel := dialog_button('Cancel', false)
	row.add(mut accept)
	row.add(mut cancel)
	body.add(mut row)
	pick.window.dismissable = true
	pick.window.controls = window_close
	pick.window.add(mut body)
	pick.fill(directory) or { app.notify(err.msg(), 2500) }
	app.set_focus(if saving { pick.field } else { pick.list })
	return pick
}

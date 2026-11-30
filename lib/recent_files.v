module vtk

import json2
import os

const recent_files_limit = 5
const recent_files_section = '[recent]'
const all_recent_files = 'files'

pub type RecentFileOpen = fn (mut Ctl, string, mut App)

@[heap]
struct RecentFileMenu {
	scope string
	open  RecentFileOpen @[required]
}

// add_recent_files adds a lazily refreshed submenu to a File menu. Scope keys
// keep each editor's recent documents separate. Files uses the combined list.
pub fn (mut file Ctl) add_recent_files(scope string, open RecentFileOpen) {
	mut menu := file.add_menu('Open Recent')
	menu.set_context(&RecentFileMenu{scope: scope, open: open})
	menu.prepare_submenu = prepare_recent_files
}

fn recent_file_lists(text string) map[string][]string {
	lines := text.split('\n')
	start, end := ini_section(lines, recent_files_section)
	mut lists := map[string][]string{}
	if start < 0 { return lists }
	for line in lines[start + 1..end] {
		key, value := line.split_once('=') or { continue }
		scope := key.trim_space()
		if !valid_recent_scope(scope) { continue }
		paths := json2.decode[[]string](value.trim_space()) or { continue }
		mut recent := []string{cap: recent_files_limit}
		for path in paths {
			if os.is_abs_path(path) && !path.contains('\x00') && path !in recent {
				recent << path
				if recent.len == recent_files_limit { break }
			}
		}
		lists[scope] = recent
	}
	return lists
}

fn valid_recent_scope(scope string) bool {
	return scope != '' && scope.bytes().all((it >= `a` && it <= `z`) || (it >= `0` && it <= `9`) || it in [`_`, `-`])
}

fn (app &App) recent_files(scope string) ![]string {
	return recent_file_lists(read_optional_ini(app.settings_filename())!)[scope]
}

fn recent_with_path(paths []string, path string) []string {
	mut recent := [path]
	for previous in paths {
		if previous == path { continue }
		recent << previous
		if recent.len == recent_files_limit { break }
	}
	return recent
}

fn (app &App) change_recent_files(scope string, path ?string) ! {
	if !valid_recent_scope(scope) { return error('Invalid recent files scope.') }
	config := app.settings_filename()
	mut guard := lock_ini(config)!
	defer { guard.release() }
	text := read_optional_ini(config)!
	mut lists := recent_file_lists(text)
	if opened := path {
		lists[scope] = recent_with_path(lists[scope], opened)
		if scope != all_recent_files {
			lists[all_recent_files] = recent_with_path(lists[all_recent_files], opened)
		}
	} else {
		lists.delete(scope)
	}
	mut scopes := lists.keys()
	scopes.sort()
	mut entries := []string{cap: scopes.len}
	for name in scopes {
		if lists[name].len > 0 { entries << '${name} = ${json2.encode(lists[name])}' }
	}
	updated := replace_ini_section(text, recent_files_section, entries)
	if updated != text { save_atomic(config, updated)! }
}

// remember_recent_file records a successful open, most recent first.
pub fn (mut app App) remember_recent_file(scope string, path string) {
	if path == '' { return }
	app.change_recent_files(scope, os.abs_path(path)) or {
		app.notify('Cannot save recent files: ${err.msg()}', 3000)
	}
}

fn prepare_recent_files(mut menu Ctl, mut app App) {
	config := menu.context[RecentFileMenu]() or { return }
	for mut item in menu.children() { app.destroy_ctl(mut item) }
	paths := app.recent_files(config.scope) or {
		app.notify('Cannot read recent files: ${err.msg()}', 3000)
		[]string{}
	}
	for path in paths {
		name := os.file_name(path)
		title := if paths.count(os.file_name(it) == name) > 1 { '${name} (${os.dir(path)})' } else { name }
		open := config.open
		menu.menu_item(title.replace('\r', ' ').replace('\n', ' '), fn [path, open] (mut item Ctl, mut app App) {
			mut window := item.owner_window() or { return }
			open(mut window, path, mut app)
		})
	}
	if paths.len == 0 {
		mut empty := menu.menu_item('No recent files', fn (mut _ Ctl, mut _ App) {})
		empty.disabled = true
	}
	menu.menu_separator()
	scope := config.scope
	mut clear := menu.menu_item('Clear Recent Files', fn [scope] (mut _ Ctl, mut app App) {
		app.change_recent_files(scope, none) or {
			app.notify('Cannot clear recent files: ${err.msg()}', 3000)
		}
	})
	clear.disabled = paths.len == 0
}

module spread

import json2
import os
import time
import vtk

struct RecoveryCopy {
	source string
	saved_at string
	workbook SavedBook
}

fn recovery_directory() string {
	root := os.config_dir() or { return '' }
	return os.join_path(root, 'vtk', 'sheets-recovery')
}

fn recovery_files(dir string) []string {
	if dir == '' { return [] }
	mut files := os.ls(dir) or { return [] }
	files = files.filter(it.ends_with('.recovery') && os.is_file(os.join_path(dir, it)))
	files.sort(a > b)
	return files.map(os.join_path(dir, it))
}

fn (mut view BookView) enable_recovery(mut app vtk.App) {
	$if vtk_snapshot ? { return }
	dir := recovery_directory()
	if dir == '' { return }
	view.recovery_path = os.join_path(dir, '${time.now().unix_micro()}-${os.getpid()}.recovery')
	view.recovery_hook = app.every(1500, fn [mut view] (mut app vtk.App) {
		if !view.recovery_pending { return }
		view.checkpoint() or {
			if !view.recovery_failed { app.notify('Workbook recovery: ${err.msg()}', 3500) }
			view.recovery_failed = true
			return
		}
		view.recovery_failed = false
	})
	if recovery_files(dir).len > 0 {
		app.notify('Recovery copies are available under File → Recover workbook', 4500)
	}
}

fn (mut view BookView) checkpoint() ! {
	if view.recovery_path == '' { return }
	if !view.modified {
		view.clear_checkpoint()!
		return
	}
	os.mkdir_all(os.dir(view.recovery_path))!
	checkpoint := RecoveryCopy{source: view.book.path, saved_at: time.now().format_ss(), workbook: view.book.save_data()}
	vtk.save_atomic(view.recovery_path, json2.encode(checkpoint))!
	view.recovery_pending = false
}

fn (mut view BookView) clear_checkpoint() ! {
	if view.recovery_path != '' && os.exists(view.recovery_path) { os.rm(view.recovery_path)! }
	view.recovery_pending = false
	view.recovery_failed = false
}

fn destroy_workbook_window(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[BookView]() or { return }
	if view.recovery_hook != 0 {
		app.cancel_hook(view.recovery_hook)
		view.recovery_hook = 0
	}
}

fn clean_workbook_checkpoint(mut c vtk.Ctl, mut app vtk.App) {
	mut view := c.context[BookView]() or { return }
	view.clear_checkpoint() or { app.notify(err.msg(), 3500) }
	destroy_workbook_window(mut c, mut app)
}

fn read_recovery(path string) !RecoveryCopy {
	return json2.decode[RecoveryCopy](os.read_file(path)!)!
}

fn (checkpoint &RecoveryCopy) restore() !Book {
	mut book := book_from_data(checkpoint.workbook, '')!
	book.saved = ''
	return book
}

fn (mut view BookView) recover_workbook(remove bool, mut app vtk.App) {
	mut choices := []string{}
	mut paths := []string{}
	dir := if view.recovery_path != '' { os.dir(view.recovery_path) } else { recovery_directory() }
	for path in recovery_files(dir) {
		if path == view.recovery_path { continue }
		checkpoint := read_recovery(path) or { continue }
		name := if checkpoint.source != '' { os.file_name(checkpoint.source) } else { 'Untitled workbook' }
		paths << path
		choices << '${name}   ${checkpoint.saved_at}'
	}
	if paths.len == 0 { app.notify('No other recovery copies found', 3000); return }
	title := if remove { 'Remove recovery copy' } else { 'Recover workbook' }
	index := app.list_choice_for(view.window, title, choices, 0)
	if index < 0 || index >= paths.len { return }
	path := paths[index]
	if remove {
		if app.confirm_for(view.window, title, 'Remove the recovery copy of ${choices[index]}?') {
			os.rm(path) or { app.notify(err.msg(), 3500) }
		}
		return
	}
	checkpoint := read_recovery(path) or { app.notify(err.msg(), 3500); return }
	book := checkpoint.restore() or { app.notify(err.msg(), 3500); return }
	if !view.may_replace_workbook(mut app) { return }
	view.replace_book(book, mut app)
	view.checkpoint() or { app.notify(err.msg(), 3500) }
	app.notify('Recovered as an untitled workbook. Save it to keep your changes.', 4500)
}

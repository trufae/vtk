module main

import arena
import dl

#include "vtk.h"

fn C.vtk_app_new() voidptr
fn C.vtk_app_free(app voidptr) bool
fn C.vtk_app_init(app voidptr, headless bool) bool
fn C.vtk_app_step(app voidptr, timeout_ms i32) bool
fn C.vtk_app_copy_snapshot(app voidptr, buffer &char, capacity uint) uint
fn C.vtk_app_window(app voidptr, title &char, width i32, height i32) voidptr
fn C.vtk_label(parent voidptr, text &char) voidptr
fn C.vtk_control_copy_text(control voidptr, buffer &char, capacity uint) uint

type PluginOpen = fn (voidptr, i32, &&char, &char)

fn check_plugin(path string, title string) ! {
	filename := $if windows { path.replace('/', '\\') } $else { path }
	library := dl.open_opt(filename, dl.rtld_now | dl.rtld_local)!
	defer { dl.close(library) }
	open := PluginOpen(dl.sym_opt(library, 'vtk_plugin_open_v1')!)
	app := C.vtk_app_new()
	defer {
		if !C.vtk_app_free(app) { panic('could not free plugin app') }
	}
	if !C.vtk_app_init(app, true) { return error('could not initialize plugin app') }
	open(app, 0, unsafe { nil }, c'.')
	if !C.vtk_app_step(app, 0) { return error('plugin app stopped before rendering') }
	size := C.vtk_app_copy_snapshot(app, unsafe { nil }, 0)
	text := []char{len: int(size + 1)}
	snapshot := unsafe {
		C.vtk_app_copy_snapshot(app, &text[0], size + 1)
		cstring_to_vstring(&text[0])
	}
	if !snapshot.contains(title) || snapshot.contains('Shell 1') {
		return error('expected ${title} in the rendered frame')
	}
}

fn main() {
	mut memory := arena.new()
	memory.push()
	defer {
		memory.pop()
		memory.free()
	}

	app := C.vtk_app_new()
	window := C.vtk_app_window(app, c'VTK from V', 40, 12)
	label := C.vtk_label(window, c'Hello')
	mut text := [6]char{}
	if C.vtk_control_copy_text(label, &text[0], text.len) != 5
		|| unsafe { cstring_to_vstring(&text[0]) } != 'Hello' {
		panic('could not read back the label text')
	}
	if !C.vtk_app_free(app) { panic('could not free the app') }

	args := arguments()
	if args.len > 1 {
		titles := {
			'vtk-calc':        'VTK Calc'
			'vtk-clock':       'VTK Clock'
			'vtk-fedi':        'VTK Fedi'
			'vtk-files':       'Files'
			'vtk-gemini':      'Gemini'
			'vtk-irc':         'IRC'
			'vtk-manpages':    'Manpages'
			'vtk-minesweeper': 'Minesweeper'
			'vtk-music':       'VTK Music'
			'vtk-paint':       'Paint'
			'vtk-pics':        'Pictures'
			'vtk-slides':      'VTK Slides'
			'vtk-spreadsheet': 'VTK Sheets'
			'vtk-word':        'VTK Word'
		}
		if args.len - 1 != titles.len { panic('expected ${titles.len} plugins') }
		for path in args[1..] {
			name := path.all_after_last('/').all_after_last('\\').all_before('.')
			title := titles[name] or { panic(path) }
			check_plugin(path, title) or { panic('${path}: ${err}') }
		}
	}
}

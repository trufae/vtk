module main

import dl
import os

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
	library := dl.open_opt(os.abs_path(path), dl.rtld_now | dl.rtld_local)!
	defer { dl.close(library) }
	open := PluginOpen(dl.sym_opt(library, 'vtk_plugin_open_v1')!)
	app := C.vtk_app_new()
	defer { assert C.vtk_app_free(app) }
	assert C.vtk_app_init(app, true)
	directory := os.getwd()
	open(app, 0, unsafe { nil }, &char(directory.str))
	assert C.vtk_app_step(app, 0)
	size := C.vtk_app_copy_snapshot(app, unsafe { nil }, 0)
	text := []char{len: int(size + 1)}
	snapshot := unsafe {
		C.vtk_app_copy_snapshot(app, &text[0], size + 1)
		cstring_to_vstring(&text[0])
	}
	assert snapshot.contains(title)
	assert !snapshot.contains('Shell 1')
}

fn main() {
	app := C.vtk_app_new()
	window := C.vtk_app_window(app, c'VTK from V', 40, 12)
	label := C.vtk_label(window, c'Hello')
	mut text := [6]char{}
	assert C.vtk_control_copy_text(label, &text[0], text.len) == 5
	assert unsafe { cstring_to_vstring(&text[0]) } == 'Hello'
	assert C.vtk_app_free(app)

	if os.args.len > 1 {
		titles := {
			'vtk-calc':        'VTK Calc'
			'vtk-clock':       'VTK Clock'
			'vtk-files':       'Files'
			'vtk-gemini':      'Gemini'
			'vtk-irc':         'IRC'
			'vtk-manpages':    'Manpages'
			'vtk-paint':       'Paint'
			'vtk-slides':      'VTK Slides'
			'vtk-spreadsheet': 'VTK Sheets'
			'vtk-word':        'VTK Word'
		}
		assert os.args.len - 1 == titles.len
		for path in os.args[1..] {
			title := titles[os.file_name(path).all_before('.')] or { panic(path) }
			check_plugin(path, title) or { panic('${path}: ${err}') }
		}
	}
}

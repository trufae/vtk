module main

#include "vtk.h"

fn C.vtk_app_new() voidptr
fn C.vtk_app_free(app voidptr) bool
fn C.vtk_app_window(app voidptr, title &char, width i32, height i32) voidptr
fn C.vtk_label(parent voidptr, text &char) voidptr
fn C.vtk_control_copy_text(control voidptr, buffer &char, capacity uint) uint

fn main() {
	app := C.vtk_app_new()
	window := C.vtk_app_window(app, c'VTK from V', 40, 12)
	label := C.vtk_label(window, c'Hello')
	mut text := [6]char{}
	assert C.vtk_control_copy_text(label, &text[0], text.len) == 5
	assert unsafe { cstring_to_vstring(&text[0]) } == 'Hello'
	assert C.vtk_app_free(app)
}

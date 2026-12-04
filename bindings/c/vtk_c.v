@[has_globals]
module vtk_c

import vtk

@[heap]
struct CApp {
mut:
	app         &vtk.App @[required]
	borrowed    bool
	in_loop     bool
	initialized bool
}

// A caller can store the handle in malloc'd memory that V's GC doesn't scan.
// Keep live apps rooted until the caller releases them.
__global (
	c_apps           = map[uint]&CApp{}
	c_callback_depth int
)

fn copy_c_string(text &char) string {
	return if isnil(text) { '' } else { unsafe { cstring_to_vstring(text) } }
}

@[export: 'vtk_app_new']
fn app_new() &CApp {
	handle := &CApp{ app: vtk.new_app() }
	c_apps[uint(handle)] = handle
	return handle
}

@[export: 'vtk_app_free']
fn app_free(mut handle CApp) bool {
	if isnil(&handle) {
		return true
	}
	if handle.borrowed || handle.in_loop || c_callback_depth > 0 {
		return false
	}
	handle.app.fini()
	c_apps.delete(uint(&handle))
	return true
}

@[export: 'vtk_app_run']
fn app_run(mut handle CApp) bool {
	if handle.borrowed || handle.in_loop || c_callback_depth > 0 || !handle.app.is_running() {
		return false
	}
	handle.in_loop = true
	defer { handle.in_loop = false }
	handle.app.run() or { return false }
	return true
}

@[export: 'vtk_app_quit']
fn app_quit(mut handle CApp) {
	if !handle.borrowed { handle.app.quit() }
}

@[export: 'vtk_app_notify']
fn app_notify(mut handle CApp, text &char, timeout_ms i32) {
	handle.app.notify(copy_c_string(text), int(timeout_ms))
}

@[export: 'vtk_app_window']
fn app_window(mut handle CApp, title &char, width i32, height i32) &vtk.Ctl {
	return handle.app.window(copy_c_string(title), int(width), int(height))
}

@[export: 'vtk_window_close']
fn window_close(mut handle CApp, mut window vtk.Ctl) bool {
	return handle.app.close(mut window)
}

@[export: 'vtk_box']
fn add_box(mut parent vtk.Ctl, vertical bool) &vtk.Ctl {
	mut control := vtk.box(vertical)
	parent.add(mut control)
	return control
}

@[export: 'vtk_label']
fn add_label(mut parent vtk.Ctl, text &char) &vtk.Ctl {
	mut control := vtk.label(copy_c_string(text))
	parent.add(mut control)
	return control
}

@[export: 'vtk_button']
fn add_button(mut parent vtk.Ctl, text &char) &vtk.Ctl {
	mut control := vtk.button(copy_c_string(text))
	parent.add(mut control)
	return control
}

@[export: 'vtk_entry']
fn add_entry(mut parent vtk.Ctl, text &char, byte_limit i32) &vtk.Ctl {
	mut control := vtk.entry(copy_c_string(text), int(byte_limit))
	parent.add(mut control)
	return control
}

@[export: 'vtk_checkbox']
fn add_checkbox(mut parent vtk.Ctl, text &char, checked bool) &vtk.Ctl {
	mut control := vtk.checkbox(copy_c_string(text), checked)
	parent.add(mut control)
	return control
}

@[export: 'vtk_control_set_text']
fn control_set_text(mut control vtk.Ctl, text &char) {
	control.set_text(copy_c_string(text))
}

@[export: 'vtk_control_copy_text']
fn control_copy_text(control &vtk.Ctl, buffer &char, capacity uint) uint {
	return copy_to_c(control.get_text(), buffer, capacity)
}

fn copy_to_c(text string, buffer &char, capacity uint) uint {
	if !isnil(buffer) && capacity > 0 {
		count := if uint(text.len) < capacity { text.len } else { int(capacity - 1) }
		unsafe {
			if count > 0 {
				vmemcpy(buffer, text.str, count)
			}
			buffer[count] = 0
		}
	}
	return uint(text.len)
}

@[export: 'vtk_control_checked']
fn control_checked(control &vtk.Ctl) bool {
	return control.kind == .checkbox && control.get_value() != 0
}

@[export: 'vtk_control_set_checked']
fn control_set_checked(mut control vtk.Ctl, checked bool) {
	if control.kind == .checkbox {
		control.set_value(int(checked))
	}
}

type CChange = fn (control &vtk.Ctl, userdata voidptr)

fn change_callback(callback CChange, userdata voidptr) ?vtk.Callback {
	if isnil(callback) {
		return none
	}
	return fn [callback, userdata] (mut ctl vtk.Ctl, mut _ vtk.App) {
		c_callback_depth++
		defer { c_callback_depth-- }
		callback(&ctl, userdata)
	}
}

@[export: 'vtk_control_on_change']
fn control_on_change(mut control vtk.Ctl, callback CChange, userdata voidptr) {
	control.changed = change_callback(callback, userdata)
}

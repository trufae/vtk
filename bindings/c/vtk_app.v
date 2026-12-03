module vtk_c

import vtk

@[export: 'vtk_app_init']
fn app_init(mut handle CApp, headless bool) bool {
	if handle.borrowed || !handle.app.is_running() {
		return false
	}
	if !handle.initialized && headless {
		handle.app.rendering = vtk.RenderOptions{ backend: .memory }
	}
	handle.app.init() or { return false }
	handle.initialized = true
	return true
}

@[export: 'vtk_app_step']
fn app_step(mut handle CApp, timeout_ms i32) bool {
	if handle.borrowed || !handle.initialized || handle.in_loop || c_callback_depth > 0 {
		return false
	}
	handle.in_loop = true
	defer { handle.in_loop = false }
	return handle.app.step(int(timeout_ms))
}

type DestroyCallback = fn (voidptr)

@[export: 'vtk_window_on_destroy']
fn window_on_destroy(mut window vtk.Ctl, callback DestroyCallback, userdata voidptr) {
	window.destroy = if isnil(callback) {
		none
	} else {
		fn [callback, userdata] (mut _ vtk.Ctl, mut _ vtk.App) {
			c_callback_depth++
			defer { c_callback_depth-- }
			callback(userdata)
		}
	}
}

@[export: 'vtk_app_copy_snapshot']
fn app_copy_snapshot(handle &CApp, buffer &char, capacity uint) uint {
	return copy_to_c(handle.app.snapshot(), buffer, capacity)
}

@[export: 'vtk_app_set_theme']
fn app_set_theme(mut handle CApp, preset i32) bool {
	theme := vtk.Preset.from(int(preset)) or { return false }
	handle.app.theme = vtk.theme_preset(theme)
	handle.app.invalidate()
	return true
}

@[export: 'vtk_app_set_mouse_motion']
fn app_set_mouse_motion(mut handle CApp, enabled bool) {
	handle.app.set_mouse_motion(enabled)
}

@[export: 'vtk_app_set_focus']
fn app_set_focus(mut handle CApp, control &vtk.Ctl) {
	handle.app.set_focus(control)
}

@[export: 'vtk_window_maximize']
fn window_maximize(mut handle CApp, mut window vtk.Ctl) {
	handle.app.maximize(mut window)
}

@[export: 'vtk_app_set_desktop']
fn app_set_desktop(mut handle CApp, enabled bool) {
	if !handle.borrowed && !handle.initialized && !handle.in_loop {
		handle.app.desktop = enabled
	}
}

@[export: 'vtk_window_set_fullscreen']
fn window_set_fullscreen(mut handle CApp, mut window vtk.Ctl, enabled bool) bool {
	return handle.app.set_fullscreen(mut window, enabled)
}

type CTimer = fn (voidptr)

@[export: 'vtk_app_every']
fn app_every(mut handle CApp, interval_ms i32, callback CTimer, userdata voidptr) i32 {
	if isnil(callback) || interval_ms <= 0 { return 0 }
	return i32(handle.app.every(int(interval_ms), fn [callback, userdata] (mut _ vtk.App) {
		c_callback_depth++
		defer { c_callback_depth-- }
		callback(userdata)
	}))
}

@[export: 'vtk_app_cancel_timer']
fn app_cancel_timer(mut handle CApp, id i32) {
	handle.app.cancel_hook(int(id))
}

module vtk_c

import vtk

struct CEvent {
	kind    i32
	key     i32
	text    &char
	ctrl    bool
	alt     bool
	shift   bool
	x       i32
	y       i32
	button  i32
	pressed bool
	motion  bool
	width   i32
	height  i32
}

fn c_event(event vtk.Event) CEvent {
	return CEvent{
		kind:    i32(event.kind)
		key:     i32(event.key)
		text:    unsafe { &char(event.text.str) }
		ctrl:    event.ctrl
		alt:     event.alt
		shift:   event.shift
		x:       i32(event.x)
		y:       i32(event.y)
		button:  i32(event.button)
		pressed: event.pressed
		motion:  event.motion
		width:   i32(event.width)
		height:  i32(event.height)
	}
}

fn (event &CEvent) event() ?vtk.Event {
	kind := vtk.EventKind.from(int(event.kind)) or { return none }
	button := vtk.MouseButton.from(int(event.button)) or { return none }
	return vtk.Event{
		kind:    kind
		key:     int(event.key)
		text:    copy_c_string(event.text)
		ctrl:    event.ctrl
		alt:     event.alt
		shift:   event.shift
		x:       int(event.x)
		y:       int(event.y)
		button:  button
		pressed: event.pressed
		motion:  event.motion
		width:   int(event.width)
		height:  int(event.height)
	}
}

type CInput = fn (control &vtk.Ctl, event &CEvent, userdata voidptr) bool

fn input_callback(callback CInput, userdata voidptr) ?vtk.KeyCallback {
	if isnil(callback) {
		return none
	}
	return fn [callback, userdata] (mut ctl vtk.Ctl, event vtk.Event, mut _ vtk.App) bool {
		c_callback_depth++
		defer { c_callback_depth-- }
		converted := c_event(event)
		return callback(&ctl, &converted, userdata)
	}
}

@[export: 'vtk_control_on_key']
fn control_on_key(mut control vtk.Ctl, callback CInput, userdata voidptr) {
	control.keyfn = input_callback(callback, userdata)
}

struct CKeyboardEvent {
	event CEvent
	action i32
	key_id i32
}

type CKeyboard = fn (&vtk.Ctl, &CKeyboardEvent, voidptr) bool

@[export: 'vtk_control_on_keyboard']
fn control_on_keyboard(mut control vtk.Ctl, callback CKeyboard, userdata voidptr) {
	if isnil(callback) {
		control.keyboardfn = none
		return
	}
	control.keyboardfn = fn [callback, userdata] (mut ctl vtk.Ctl, event vtk.Event, mut _ vtk.App) bool {
		c_callback_depth++
		defer { c_callback_depth-- }
		converted := CKeyboardEvent{ c_event(event), i32(event.key_action), i32(event.key_id()) }
		return callback(&ctl, &converted, userdata)
	}
}

@[export: 'vtk_app_key_releases_available']
fn app_key_releases_available(handle &CApp) bool {
	return handle.app.key_releases_available()
}

@[export: 'vtk_control_on_mouse']
fn control_on_mouse(mut control vtk.Ctl, callback CInput, userdata voidptr) {
	control.mousefn = input_callback(callback, userdata)
}

@[export: 'vtk_control_set_mouse_capture']
fn control_set_mouse_capture(mut control vtk.Ctl, enabled bool) {
	control.mouse_capture = enabled
}

@[export: 'vtk_control_has_mouse_capture']
fn control_has_mouse_capture(control &vtk.Ctl) bool {
	return control.has_mouse_capture()
}

type CClose = fn (control &vtk.Ctl, userdata voidptr) bool

@[export: 'vtk_window_on_close']
fn window_on_close(mut window vtk.Ctl, callback CClose, userdata voidptr) {
	if isnil(callback) {
		window.closing = none
		return
	}
	window.closing = fn [callback, userdata] (mut ctl vtk.Ctl, mut _ vtk.App) bool {
		c_callback_depth++
		defer { c_callback_depth-- }
		return callback(&ctl, userdata)
	}
}

@[export: 'vtk_app_dispatch']
fn app_dispatch(mut handle CApp, event &CEvent) {
	if !isnil(event) {
		converted := event.event() or { return }
		handle.app.dispatch(converted)
	}
}

@[export: 'vtk_app_wheel_delta']
fn app_wheel_delta(handle &CApp, event &CEvent) i32 {
	if isnil(event) {
		return 0
	}
	converted := event.event() or { return 0 }
	return i32(handle.app.wheel_delta(converted))
}

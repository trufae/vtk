module vtk_c

import vtk

type CBarWidgetClick = fn (&CApp, &CEvent, voidptr)
type CBarWidgetConfigure = fn (&CApp, &vtk.Ctl, voidptr)

struct CBarWidgetOptions {
	label            &char
	text             &char
	default_disabled bool
	on_click         CBarWidgetClick = unsafe { nil }
	on_configure     CBarWidgetConfigure = unsafe { nil }
	userdata         voidptr
}

fn bar_widget_click(handle &CApp, callback CBarWidgetClick, userdata voidptr) ?fn (vtk.Event, mut vtk.App) {
	if isnil(callback) { return none }
	return fn [handle, callback, userdata] (event vtk.Event, mut _ vtk.App) {
		c_callback_depth++
		defer { c_callback_depth-- }
		converted := c_event(event)
		callback(handle, &converted, userdata)
	}
}

fn bar_widget_configure(handle &CApp, callback CBarWidgetConfigure, userdata voidptr) ?fn (&vtk.Ctl, mut vtk.App) {
	if isnil(callback) { return none }
	return fn [handle, callback, userdata] (owner &vtk.Ctl, mut _ vtk.App) {
		c_callback_depth++
		defer { c_callback_depth-- }
		callback(handle, owner, userdata)
	}
}

@[export: 'vtk_app_register_bar_widget']
fn app_register_bar_widget(mut handle CApp, id &char, options &CBarWidgetOptions) bool {
	if isnil(options) { return false }
	handle.app.register_bar_widget(copy_c_string(id),
		label: copy_c_string(options.label)
		text: copy_c_string(options.text)
		default_disabled: options.default_disabled
		on_click: bar_widget_click(&handle, options.on_click, options.userdata)
		on_configure: bar_widget_configure(&handle, options.on_configure, options.userdata)
	) or { return false }
	return true
}

@[export: 'vtk_app_unregister_bar_widget']
fn app_unregister_bar_widget(mut handle CApp, id &char) bool {
	return handle.app.unregister_bar_widget(copy_c_string(id))
}

@[export: 'vtk_app_set_bar_widget_text']
fn app_set_bar_widget_text(mut handle CApp, id &char, text &char) bool {
	return handle.app.set_bar_widget_text(copy_c_string(id), copy_c_string(text))
}

@[export: 'vtk_app_bar_widget_enabled']
fn app_bar_widget_enabled(handle &CApp, id &char, enabled &bool) bool {
	value := handle.app.bar_widget_enabled(copy_c_string(id)) or { return false }
	if !isnil(enabled) { unsafe { *enabled = value } }
	return true
}

@[export: 'vtk_app_set_bar_widget_enabled']
fn app_set_bar_widget_enabled(mut handle CApp, id &char, enabled bool) bool {
	return handle.app.set_bar_widget_enabled(copy_c_string(id), enabled)
}

@[export: 'vtk_app_set_bar_widget_click']
fn app_set_bar_widget_click(mut handle CApp, id &char, callback CBarWidgetClick, userdata voidptr) bool {
	return handle.app.set_bar_widget_click(copy_c_string(id), bar_widget_click(&handle, callback,
		userdata))
}

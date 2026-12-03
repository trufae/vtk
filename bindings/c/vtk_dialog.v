module vtk_c

import vtk

fn c_owner(owner &vtk.Ctl) ?&vtk.Ctl {
	if isnil(owner) {
		return none
	}
	return owner
}

@[export: 'vtk_dialog_message']
fn dialog_message(mut handle CApp, owner &vtk.Ctl, title &char, message &char) {
	handle.app.msgbox_for(c_owner(owner), copy_c_string(title), copy_c_string(message))
}

@[export: 'vtk_dialog_confirm']
fn dialog_confirm(mut handle CApp, owner &vtk.Ctl, title &char, message &char) bool {
	return handle.app.confirm_for(c_owner(owner), copy_c_string(title), copy_c_string(message))
}

@[export: 'vtk_dialog_prompt']
fn dialog_prompt(mut handle CApp, owner &vtk.Ctl, title &char, message &char, initial &char,
	buffer &char, capacity uint) i64 {
	text := handle.app.prompt_for(c_owner(owner), copy_c_string(title), copy_c_string(message),
		copy_c_string(initial)) or { return -1 }
	return i64(copy_to_c(text, buffer, capacity))
}

fn copy_c_items(items &&char, count i32) []string {
	if count <= 0 || isnil(items) {
		return []
	}
	mut copied := []string{cap: int(count)}
	for i in 0 .. int(count) {
		copied << copy_c_string(unsafe { items[i] })
	}
	return copied
}

@[export: 'vtk_dialog_choice']
fn dialog_choice(mut handle CApp, owner &vtk.Ctl, title &char, items &&char, count i32,
	columns i32) i32 {
	return i32(handle.app.choice_for(c_owner(owner), copy_c_string(title), copy_c_items(items,
		count), int(columns)))
}

@[export: 'vtk_dialog_list_choice']
fn dialog_list_choice(mut handle CApp, owner &vtk.Ctl, title &char, items &&char, count i32,
	selected i32) i32 {
	return i32(handle.app.list_choice_for(c_owner(owner), copy_c_string(title), copy_c_items(items,
		count), int(selected)))
}

@[export: 'vtk_dialog_color']
fn dialog_color(mut handle CApp, owner &vtk.Ctl, title &char, rgb i32) i32 {
	return i32(handle.app.color_pick(c_owner(owner), copy_c_string(title), int(rgb)) or { -1 })
}

@[export: 'vtk_dialog_open_file']
fn dialog_open_file(mut handle CApp, owner &vtk.Ctl, directory &char, buffer &char,
	capacity uint) i64 {
	path := handle.app.file_pick_for(c_owner(owner), copy_c_string(directory)) or { return -1 }
	return i64(copy_to_c(path, buffer, capacity))
}

@[export: 'vtk_dialog_save_file']
fn dialog_save_file(mut handle CApp, owner &vtk.Ctl, title &char, initial &char, buffer &char,
	capacity uint) i64 {
	path := handle.app.file_save_for(c_owner(owner), copy_c_string(title), copy_c_string(initial)) or {
		return -1
	}
	return i64(copy_to_c(path, buffer, capacity))
}

@[export: 'vtk_app_set_clipboard_text']
fn app_set_clipboard_text(mut handle CApp, text &char) {
	handle.app.clipboard_set(copy_c_string(text))
}

@[export: 'vtk_app_copy_clipboard_text']
fn app_copy_clipboard_text(handle &CApp, buffer &char, capacity uint) uint {
	return copy_to_c(handle.app.clipboard_text(), buffer, capacity)
}

@[export: 'vtk_app_set_copy_shortcut']
fn app_set_copy_shortcut(mut handle CApp, enabled bool) {
	handle.app.ctrl_c = if enabled { .copy } else { .quit }
}

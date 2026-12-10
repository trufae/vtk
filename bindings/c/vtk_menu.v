module vtk_c

import vtk

@[export: 'vtk_control_add_context_menu']
fn control_add_context_menu(mut control vtk.Ctl) &vtk.Ctl {
	mut menu := vtk.context_menu()
	control.set_menu(mut menu)
	return control.context_menu() or { unsafe { nil } }
}

@[export: 'vtk_control_on_context_menu']
fn control_on_context_menu(mut control vtk.Ctl, callback CInput, userdata voidptr) {
	control.prepare_context_menu = input_callback(callback, userdata)
}

@[export: 'vtk_add_menu']
fn add_menu(mut parent vtk.Ctl, title &char) &vtk.Ctl {
	return parent.add_menu(copy_c_string(title))
}

@[export: 'vtk_menu_item']
fn menu_item(mut menu vtk.Ctl, title &char, shortcut &char, callback CChange, userdata voidptr) &vtk.Ctl {
	return menu.menu_item(copy_c_string(title), change_callback(callback, userdata),
		shortcut: copy_c_string(shortcut)
	)
}

@[export: 'vtk_menu_separator']
fn menu_separator(mut menu vtk.Ctl) {
	menu.menu_separator()
}

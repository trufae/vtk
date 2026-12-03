module vtk_c

import vtk

@[export: 'vtk_add_menu']
fn add_menu(mut parent vtk.Ctl, title &char) &vtk.Ctl {
	return parent.add_menu(copy_c_string(title))
}

@[export: 'vtk_menu_item']
fn menu_item(mut menu vtk.Ctl, title &char, shortcut &char, callback CChange, userdata voidptr) &vtk.Ctl {
	mut item := menu.menu_item(copy_c_string(title), fn (mut _ vtk.Ctl, mut _ vtk.App) {},
		shortcut: copy_c_string(shortcut)
	)
	control_on_change(mut item, callback, userdata)
	return item
}

@[export: 'vtk_menu_separator']
fn menu_separator(mut menu vtk.Ctl) {
	menu.menu_separator()
}

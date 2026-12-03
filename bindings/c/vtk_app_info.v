module vtk_c

import vtk

struct CAppInfo {
	name        &char
	version     &char
	icon        &char
	description &char
	category    &char
	author      &char
	copyright   &char
	licenses    &char
}

fn (info &CAppInfo) app_info() vtk.AppInfo {
	return vtk.AppInfo{
		name:        copy_c_string(info.name)
		version:     copy_c_string(info.version)
		icon:        copy_c_string(info.icon)
		description: copy_c_string(info.description)
		category:    copy_c_string(info.category)
		author:      copy_c_string(info.author)
		copyright:   copy_c_string(info.copyright)
		licenses:    copy_c_string(info.licenses)
	}
}

@[export: 'vtk_app_info_query']
fn app_info_query(info &CAppInfo, argc i32, argv &&char) bool {
	if argc != 1 || isnil(info) || isnil(argv) { return false }
	return info.app_info().print_query([copy_c_string(unsafe { argv[0] })])
}

@[export: 'vtk_dialog_about']
fn dialog_about(mut handle CApp, owner &vtk.Ctl, info &CAppInfo) {
	if isnil(info) { return }
	handle.app.about_app_for(c_owner(owner), info.app_info())
}

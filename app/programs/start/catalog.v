module start

import os
import v.vmod
import vtk

fn project_version() string {
	manifest := vmod.decode(@VMOD_FILE) or { return '' }
	return manifest.version
}

const version = project_version()

pub const desktop_info = vtk.AppInfo{
	name:        'VTK Desktop'
	version:     version
	icon:        '▣'
	description: 'Start the VTK desktop'
}

pub const menu_info = vtk.AppInfo{
	name:        'VTK Menu'
	version:     version
	icon:        '≡'
	description: 'List the applications in the VTK Start menu'
}

pub const apps = {
	'calc':        vtk.AppInfo{
		name:        'Calc'
		version:     version
		icon:        '▦'
		description: 'Do arithmetic and scientific calculations'
		category:    'utilities'
	}
	'clock':       vtk.AppInfo{
		name:        'Clock'
		version:     version
		icon:        '◷'
		description: 'View the time and date'
		category:    'utilities'
	}
	'files':       vtk.AppInfo{
		name:        'Files'
		version:     version
		icon:        '▣'
		description: 'Browse and manage files'
		category:    'utilities'
	}
	'paint':       vtk.AppInfo{
		name:        'Paint'
		version:     version
		icon:        '▧'
		description: 'Draw and edit artwork'
		category:    'graphics'
	}
	'slides':      vtk.AppInfo{
		name:        'Slides'
		version:     version
		icon:        '▱'
		description: 'Create and present slide decks'
		category:    'office'
	}
	'spreadsheet': vtk.AppInfo{
		name:        'Spread'
		version:     version
		icon:        '⊞'
		description: 'Edit spreadsheets and charts'
		category:    'office'
	}
	'word':        vtk.AppInfo{
		name:        'Word'
		version:     version
		icon:        '▤'
		description: 'Edit Markdown and plain-text documents'
		category:    'office'
	}
}

pub struct Program {
pub:
	info    vtk.AppInfo
	command []string
	bundled string
}

pub struct Catalog {
pub:
	programs []Program
	custom   bool
}

fn program_id(filename string) string {
	mut name := filename
	$if windows {
		name = name.to_lower().trim_string_right('.exe')
	}
	return if name.starts_with('vtk-') { name[4..] } else { '' }
}

fn bundled_id(command string) string {
	filename := os.file_name(command)
	if filename != command && os.real_path(os.dir(command)) != os.real_path(os.dir(os.executable())) {
		return ''
	}
	id := program_id(filename)
	return if id in apps { id } else { '' }
}

fn parse_programs(text string) ?[]Program {
	mut found := false
	mut programs := []Program{}
	for line in text.split_into_lines() {
		entry := line.trim_space()
		if entry.starts_with('[') && entry.ends_with(']') {
			if found { break }
			found = entry == '[programs]'
			continue
		}
		if !found || entry.starts_with('#') || entry.starts_with(';') { continue }
		parts := entry.split_nth('=', 2)
		if parts.len != 2 || parts[0].trim_space() == '' { continue }
		command := os.split_args(parts[1]) or { continue }
		if command.len > 0 && command[0] != '' {
			programs << Program{
				info:    vtk.AppInfo{ name: parts[0].trim_space() }
				command: command
				bundled: bundled_id(command[0])
			}
		}
	}
	return if found { programs } else { none }
}

pub fn load_home() Catalog {
	home := os.home_dir()
	return load(os.join_path(home, '.vtk-desktop.ini'), os.join_path(home, '.vtk-menu.ini'),
		os.getenv('PATH'))
}

pub fn load(config_path string, cache_path string, path_list string) Catalog {
	mut programs := []Program{}
	if os.exists(config_path) {
		if text := os.read_file(config_path) {
			if custom := parse_programs(text) {
				return Catalog{ programs: custom, custom: true }
			}
		}
	} else {
		programs = discover_programs(path_list, cache_path)
	}
	for id, info in apps {
		programs << Program{ info: info, command: ['vtk-${id}'], bundled: id }
	}
	programs.sort_with_compare(compare_programs)
	return Catalog{ programs: programs }
}

fn category_rank(info vtk.AppInfo) int {
	return match info.category {
		'office' { 0 }
		'graphics' { 1 }
		'utilities' { 2 }
		else { 3 }
	}
}

fn compare_programs(a &Program, b &Program) int {
	category := category_rank(a.info) - category_rank(b.info)
	if category != 0 { return category }
	name := compare_strings(a.info.name.to_lower(), b.info.name.to_lower())
	return if name != 0 { name } else { compare_strings(a.command[0], b.command[0]) }
}

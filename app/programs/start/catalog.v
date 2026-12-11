module start

import os
import vtk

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
	desktop_folder string
}

// id is the executable name used for app icon overrides in the desktop.
pub fn (program Program) id() string {
	return program_id(os.file_name(program.command[0] or { return '' }))
}

fn program_id(filename string) string {
	mut name := filename
	$if windows {
		name = name.to_lower().trim_string_right('.exe')
	}
	return if name.starts_with('vtk-') { name[4..] } else { '' }
}

fn config_section(text string, name string) ?[]string {
	lines := text.split_into_lines()
	mut start := -1
	for i, line in lines {
		entry := line.trim_space()
		if entry.starts_with('[') && entry.ends_with(']') {
			if start >= 0 { return lines[start..i] }
			if entry == '[${name}]' { start = i + 1 }
		}
	}
	return if start >= 0 { lines[start..] } else { none }
}

fn parse_programs(text string) ?[]Program {
	mut programs := []Program{}
	for line in config_section(text, 'programs') or { return none } {
		entry := line.trim_space()
		if entry.starts_with('#') || entry.starts_with(';') { continue }
		parts := entry.split_nth('=', 2)
		if parts.len != 2 || parts[0].trim_space() == '' { continue }
		command := os.split_args(parts[1]) or { continue }
		if command.len > 0 && command[0] != '' {
			bundled := $if vtk_shared_desktop ? { '' } $else { bundled_id(command[0]) }
			programs << Program{
				info:    vtk.AppInfo{ name: parts[0].trim_space() }
				command: command
				bundled: bundled
			}
		}
	}
	return programs
}

fn parse_desktop_folder(text string, config_path string) ?string {
	for line in config_section(text, 'desktop') or { return none } {
		key, value := line.split_once('=') or { continue }
		if key.trim_space() != 'folder' || value.trim_space() == '' { continue }
		folder := os.expand_tilde_to_home(value.trim_space())
		return if os.is_abs_path(folder) { folder } else { os.join_path(os.dir(config_path), folder) }
	}
	return none
}

pub fn load_home() Catalog {
	home := os.home_dir()
	return load(os.join_path(home, '.vtk-desktop.ini'), os.join_path(home, '.vtk-menu.ini'),
		os.getenv('PATH'))
}

pub fn load(config_path string, cache_path string, path_list string) Catalog {
	mut programs := []Program{}
	mut desktop_folder := os.join_path(os.home_dir(), 'Desktop')
	mut desktop_configured := false
	has_config := os.exists(config_path)
	if has_config {
		if text := os.read_file(config_path) {
			if folder := parse_desktop_folder(text, config_path) {
				desktop_folder = folder
				desktop_configured = true
			}
			if custom := parse_programs(text) {
				return Catalog{ programs: custom, custom: true, desktop_folder: desktop_folder }
			}
		}
	}
	path_only := $if vtk_shared_desktop ? { true } $else { false }
	if path_only || !has_config || desktop_configured {
		programs = discover_programs(path_list, cache_path)
	}
	$if !vtk_shared_desktop ? {
		for id, info in apps {
			programs << Program{ info: info, command: ['vtk-${id}'], bundled: id }
		}
	}
	programs.sort_with_compare(compare_programs)
	return Catalog{ programs: programs, desktop_folder: desktop_folder }
}

fn category_rank(info vtk.AppInfo) int {
	return match info.category {
		'office' { 0 }
		'graphics' { 1 }
		'utilities' { 2 }
		'network' { 3 }
		'games' { 4 }
		'multimedia' { 5 }
		else { 6 }
	}
}

fn compare_programs(a &Program, b &Program) int {
	category := category_rank(a.info) - category_rank(b.info)
	if category != 0 { return category }
	name := compare_strings(a.info.name.to_lower(), b.info.name.to_lower())
	return if name != 0 { name } else { compare_strings(a.command[0], b.command[0]) }
}

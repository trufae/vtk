module start

import json2
import os
import vtk

const cache_header = '[menu]\nformat=1'
const app_section = '\n\n[app]\n'

$if windows {
	pub const plugin_suffix = '.vtk-plugin.dll'
} $else $if macos {
	pub const plugin_suffix = '.vtk-plugin.dylib'
} $else {
	pub const plugin_suffix = '.vtk-plugin.so'
}

fn read_cache(path string) !map[string]vtk.AppInfo {
	text := os.read_file(path)!
	sections := text.split(app_section)
	if sections[0].trim_space() != cache_header { return error('Invalid VTK menu cache') }
	mut entries := map[string]vtk.AppInfo{}
	for section in sections[1..] {
		parts := section.split_nth('\n', 2)
		if parts.len != 2 || !parts[0].starts_with('path=') {
			return error('Invalid app cache entry')
		}
		executable := json2.decode[string](parts[0][5..])!
		entries[executable] = vtk.parse_app_info(parts[1])!
	}
	return entries
}

fn candidates(path_list string) []string {
	if path_list == '' { return [] }
	mut seen := map[string]bool{}
	mut paths := []string{}
	for path in path_list.split(os.path_delimiter) {
		directory := if path == '' { '.' } else { path }
		for filename in os.ls(directory) or { continue } {
			$if windows {
				if !filename.to_lower().ends_with('.exe') { continue }
			} $else {
				if filename.ends_with(plugin_suffix) { continue }
			}
			id := program_id(filename)
			if id == '' || id in seen || id in ['desktop', 'menu', 'start']
				|| id.replace('-', ' ').trim_space() == '' || id.bytes().any(it < 32 || it == 127) {
				continue
			}
			$if !vtk_shared_desktop ? {
				if id in apps { continue }
			}
			executable := os.join_path(directory, filename)
			if !os.is_file(executable) || !os.is_executable(executable) { continue }
			seen[id] = true
			paths << os.abs_path(executable)
		}
	}
	paths.sort()
	return paths
}

fn read_info(executable string) vtk.AppInfo {
	metadata := executable + '.vtk-app'
	if os.is_file(metadata) && os.file_size(metadata) <= 8192 {
		if text := os.read_file(metadata) {
			if info := vtk.parse_app_info(text) { return info }
		}
	}
	name := program_id(os.file_name(executable)).replace('-', ' ').trim_space().title()
	return vtk.AppInfo{ name: name }
}

fn discover_programs(path_list string, cache_path string) []Program {
	mut changed := false
	cached := read_cache(cache_path) or {
		changed = true
		map[string]vtk.AppInfo{}
	}
	paths := candidates(path_list)
	mut programs := []Program{cap: paths.len}
	for path in paths {
		info := read_info(path)
		changed = changed || cached[path] != info
		programs << Program{ info: info, command: [path] }
	}
	if changed || cached.len != paths.len {
		mut sections := []string{cap: programs.len + 1}
		sections << cache_header
		for program in programs {
			sections << 'path=${json2.encode(program.command[0])}\n${program.info.encode().trim_right('\n')}'
		}
		vtk.save_atomic(cache_path, sections.join(app_section) + '\n') or {}
	}
	return programs
}

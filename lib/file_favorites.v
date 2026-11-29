module vtk

import json2
import os

pub struct FileFavorite {
pub:
	name string
	path string
}

pub fn file_favorites_path() string {
	return os.join_path(os.home_dir(), '.vtk-files.ini')
}

pub fn (favorite FileFavorite) expanded_path() string {
	return expand_file_home(favorite.path)
}

fn expand_file_home(path string) string {
	if path == '~' { return os.home_dir() }
	// Accept portable ~/ paths even on Windows.
	if path.starts_with('~/') {
		return os.join_path(os.home_dir(), path[2..])
	}
	return os.expand_tilde_to_home(path)
}

fn default_file_favorites() []FileFavorite {
	root := $if windows {
		(os.getenv_opt('SystemDrive') or { 'C:' }) + os.path_separator
	} $else {
		'/'
	}
	return [
		FileFavorite{'Home', '~'},
		FileFavorite{'Root', root},
		FileFavorite{'Desktop', '~/Desktop'},
		FileFavorite{'Documents', '~/Documents'},
		FileFavorite{'Downloads', '~/Downloads'},
		FileFavorite{'Pictures', '~/Pictures'},
	]
}

fn file_favorites_text(path string) !string {
	return os.read_file(path) or {
		if os.exists(path) || os.is_link(path) { return err }
		''
	}
}

fn file_favorites_section(lines []string) (int, int) {
	mut start := -1
	for i, line in lines {
		header := line.trim_space()
		if !header.starts_with('[') || !header.ends_with(']') { continue }
		if start >= 0 { return start, i }
		if header == '[favorites]' { start = i }
	}
	return start, lines.len
}

fn validate_file_favorites(favorites []FileFavorite) ! {
	mut names := map[string]bool{}
	for favorite in favorites {
		name := favorite.name
		if name == '' || name != name.trim_space() || name[0] in [`[`, `#`, `;`]
			|| name.bytes().any(it < 32 || it == 127 || it == `=`) {
			return error('Use a name without "=" or control characters that does not start with "[", "#" or ";".')
		}
		if names[name] { return error('Favorite "${name}" already exists.') }
		names[name] = true
		if favorite.path.contains('\x00') || !os.is_abs_path(favorite.expanded_path()) {
			return error('Use an absolute folder path or a home path starting with ~ for "${name}".')
		}
	}
}

// load_file_favorites reads locations in file order. An empty section clears
// the list. A missing section uses the built-in locations.
pub fn load_file_favorites(path string) ![]FileFavorite {
	lines := file_favorites_text(path)!.split('\n')
	start, end := file_favorites_section(lines)
	if start < 0 { return default_file_favorites() }
	mut favorites := []FileFavorite{}
	for line in lines[start + 1..end] {
		trimmed := line.trim_space()
		if trimmed == '' || trimmed[0] in [`#`, `;`] { continue }
		name, raw := trimmed.split_once('=') or { return error('Expected Name = path in ${path}.') }
		value := raw.trim_space()
		folder := if value.starts_with('"') { json2.decode[string](value)! } else { value }
		favorites << FileFavorite{name.trim_space(), folder}
	}
	validate_file_favorites(favorites)!
	return favorites
}

// save_file_favorites replaces the favorites section without changing other sections.
pub fn save_file_favorites(path string, favorites []FileFavorite) ! {
	validate_file_favorites(favorites)!
	lines := file_favorites_text(path)!.split('\n')
	start, end := file_favorites_section(lines)
	mut text := lines[..if start < 0 { end } else { start }].join('\n').trim_right('\r\n')
	if text != '' { text += '\n\n' }
	text += '[favorites]\n'
	if start >= 0 {
		for line in lines[start + 1..end] {
			comment := line.trim_space()
			if comment != '' && comment[0] in [`#`, `;`] { text += line + '\n' }
		}
	}
	for favorite in favorites {
		folder := favorite.path
		value := if folder != folder.trim_space() || folder.contains('\n') || folder.contains('\r') {
			json2.encode(folder)
		} else {
			folder
		}
		text += '${favorite.name} = ${value}\n'
	}
	if end < lines.len { text += '\n' + lines[end..].join('\n') }
	save_atomic(path, text)!
}

module vtk

import encoding.base64
import os
import v.vmod

const project_manifest = vmod.decode(@VMOD_FILE) or { vmod.Manifest{ version: 'unknown' } }

pub const version = project_manifest.version

pub struct AppInfo {
pub:
	name        string
	version     string
	icon        string
	icon_art    string // Optional 8x4 printable ASCII artwork.
	description string
	category    string
	author      string
	copyright   string
	licenses    string
}

// bundled_app_info supplies the metadata shared by VTK's bundled apps.
pub const bundled_app_info = AppInfo{
	version:  version
	licenses: project_manifest.license
}

// run_program handles the metadata query before calling the application's entry point.
pub fn run_program(args []string, info AppInfo, run fn ([]string)) {
	if !info.print_query(args) {
		run(args)
	}
}

// print_query prints metadata for an explicit --app-info invocation.
pub fn (info AppInfo) print_query(args []string) bool {
	if args.len != 1 || args[0] != '--app-info' { return false }
	print(info.encode())
	return true
}

pub fn (info AppInfo) encode() string {
	mut text := 'format=1\nname=${info.name}\nversion=${info.version}\nicon=${app_icon(info.icon)}\ndesc=${info.description}\ncategory=${info.category}\n'
	if art := parse_ascii_icon(info.icon_art) {
		if art.wide() { text += 'icon8x4=${base64.encode_str(art.text())}\n' }
	}
	if info.author != '' { text += 'author=${info.author}\n' }
	if info.copyright != '' { text += 'copyright=${info.copyright}\n' }
	if info.licenses != '' { text += 'licenses=${info.licenses}\n' }
	return text
}

fn decode_icon_art(value string) string {
	max_encoded := 4 * (((icon_width + 2) * icon_height + 2) / 3)
	if value == '' || value.len > max_encoded { return '' }
	decoded := base64.decode_strict(value) or { return '' }
	art := parse_ascii_icon(decoded.bytestr()) or { return '' }
	return if art.wide() { art.text() } else { '' }
}

fn app_icon(value string) string {
	icon := value.trim_space()
	return if icon.graphemes().len == 1 && grapheme_width(icon) > 0 { icon } else { '' }
}

pub fn parse_app_info(text string) !AppInfo {
	mut fields := map[string]string{}
	for line in text.split_into_lines() {
		if line.trim_space() == '' { continue }
		parts := line.split_nth('=', 2)
		if parts.len != 2 || parts[0] in fields || parts[1].bytes().any(it < 32 || it == 127) {
			return error('Invalid VTK app metadata')
		}
		fields[parts[0]] = parts[1].trim_space()
	}
	if fields['format'] != '1' || fields['name'] == '' {
		return error('Expected VTK app metadata format 1 and a name')
	}
	return AppInfo{
		name:        fields['name']
		version:     fields['version']
		icon:        app_icon(fields['icon'])
		icon_art:    decode_icon_art(fields['icon8x4'])
		description: fields['desc']
		category:    fields['category']
		author:      fields['author']
		copyright:   fields['copyright']
		licenses:    fields['licenses']
	}
}

// read_app_info reads an executable's metadata sidecar without running it.
pub fn read_app_info(executable string) ?AppInfo {
	path := executable + '.vtk-app'
	if !os.is_file(path) || os.file_size(path) > 8192 { return none }
	text := os.read_file(path) or { return none }
	return parse_app_info(text) or { none }
}

pub fn (info AppInfo) category_label() string {
	return match info.category {
		'office' { 'Office' }
		'graphics' { 'Graphics' }
		'multimedia' { 'Multimedia' }
		'utilities' { 'Utilities' }
		'network' { 'Network' }
		'games' { 'Games' }
		else { 'Other' }
	}
}

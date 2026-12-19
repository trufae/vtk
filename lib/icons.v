module vtk

import os

pub const icon_width = 8
pub const icon_height = 4
pub const icon_extension = '.vtkicon'
const icon_row_stride = icon_width + 1
const default_icon_style = 'outline'
const icon_style_ids = ['compact', default_icon_style]
const icon_style_labels = ['Compact (1 character)', 'Outline (8x4)']

pub struct AsciiIcon {
	cells       string
	transparent bool
}

// parse_ascii_icon accepts a printable ASCII character or four rows of up to
// eight printable ASCII columns. Short rows are padded, preserving alignment.
pub fn parse_ascii_icon(text string) !AsciiIcon {
	rows := text.replace('\r\n', '\n').trim_string_right('\n').split('\n')
	if rows.len == 1 && rows[0].len == 1 && rows[0][0] >= 32 && rows[0][0] <= 126 {
		return AsciiIcon{cells: rows[0]}
	}
	if rows.len != icon_height { return error('An ASCII icon must be 1x1 or 8x4') }
	mut padded := []string{cap: icon_height}
	for row in rows {
		if row.len > icon_width || row.bytes().any(it < 32 || it > 126) {
			return error('Icon rows must fit in eight printable ASCII columns')
		}
		padded << row + ' '.repeat(icon_width - row.len)
	}
	return AsciiIcon{cells: padded.join('\n')}
}

pub fn (icon AsciiIcon) text() string { return icon.cells }

pub fn (icon AsciiIcon) wide() bool { return icon.cells.len == icon_height * icon_row_stride - 1 }

pub fn (icon AsciiIcon) draw(mut screen Screen, x int, y int, fg int, bg int, attr int) {
	if icon.transparent {
		for i, ch in icon.cells {
			if ch == ` ` || ch == `\n` { continue }
			col, row := x + i % icon_row_stride, y + i / icon_row_stride
			if row >= screen.paint_y && row < screen.paint_end && col >= 0 && col < screen.width
				&& screen.clip.contains(col, row) {
				screen.put(col, row, rune(ch), fg, screen.cells[row * screen.width + col].bg, attr)
			}
		}
		return
	}
	if !icon.wide() {
		screen.text(x, y, icon.cells, fg, bg, attr)
		return
	}
	for row in 0 .. icon_height {
		start := row * icon_row_stride
		screen.text(x, y + row, icon.cells[start..start + icon_width], fg, bg, attr)
	}
}

pub enum FileIcon {
	folder
	file
	text
	image
	audio
	video
	archive
	binary
	pdf
	open_folder
}

const compact_file_icons = ['+', '-', '=', '#', '~', '>', '%', '*', 'P', '/']
const open_folder_icon = ' __     \n|  \\____\n| ,----/\n|/____/ '
const outline_file_icons = [
	' ___    \n|   \\___\n|      |\n|______|',
	' ____   \n|    \\  \n|     | \n|_____| ',
	' ____   \n| == \\  \n| === | \n|_____| ',
	' ______ \n| o    |\n| /\\/\\ |\n|______|',
	'   __   \n  |  |  \n o| o|  \n        ',
	' ______ \n|  |\\  |\n|  |/  |\n|______|',
	' ______ \n|  =   |\n|  =   |\n|______|',
	' ____   \n| 01 \\  \n| 101 | \n|_____| ',
	' ____   \n|    \\  \n| PDF | \n|_____| ',
	open_folder_icon,
]

fn valid_icon_id(id string) bool {
	return id.len > 0 && id.len <= 80 && !id.bytes().any(it !in [`-`, `_`] && !(it >= `a`
		&& it <= `z`) && !(it >= `0` && it <= `9`))
}

// Icon packs live alongside vtk.ini, in .vtk/icons/<pack name>.
fn (app &App) icon_packs_dir() string {
	return os.join_path(os.dir(app.settings_filename()), '.vtk', 'icons')
}

fn (app &App) icon_styles() []string {
	mut styles := icon_style_ids.clone()
	root := app.icon_packs_dir()
	mut names := os.ls(root) or { return styles }
	names.sort()
	for name in names {
		if valid_icon_id(name) && os.is_dir(os.join_path(root, name)) { styles << 'pack:${name}' }
	}
	return styles
}

fn (mut app App) set_icon_style(style string) {
	if style in icon_style_ids || (style.starts_with('pack:') && valid_icon_id(style[5..])) {
		app.icon_style = style
	} else {
		app.icon_style = default_icon_style
	}
	app.reload_icon_pack()
}

// reload_icon_pack refreshes the active custom icons after a file changes.
pub fn (mut app App) reload_icon_pack() {
	app.icon_pack = map[string]AsciiIcon{}
	if app.icon_style.starts_with('pack:') {
		root := os.join_path(app.icon_packs_dir(), app.icon_style[5..])
		for filename in os.ls(root) or { []string{} } {
			if !filename.ends_with(icon_extension) { continue }
			key := filename.trim_string_right(icon_extension)
			id, size := key.split_once('.') or { continue }
			if !valid_icon_id(id) || size !in ['1x1', '8x4'] { continue }
			path := os.join_path(root, filename)
			if !os.is_file(path) || os.file_size(path) > 1024 { continue }
			icon := parse_ascii_icon(os.read_file(path) or { continue }) or { continue }
			if icon.wide() == (size == '8x4') { app.icon_pack[key] = icon }
		}
	}
	app.dirty = true
}

// large_icons reports the preferred size on surfaces that can fit either size.
pub fn (app &App) large_icons() bool { return app.icon_style != 'compact' }

@[params]
pub struct FileIconOptions {
pub:
	extension string
}

fn paper_icon(extension string) ?string {
	ext := extension.trim_left('.')
	if ext.len == 0 || ext.len > 6 { return none }
	for ch in ext {
		if ch < 33 || ch > 126 { return none }
	}
	left := (6 - ext.len) / 2
	row := ' '.repeat(left) + ext.to_upper() + ' '.repeat(6 - left - ext.len)
	return ' _____  \n|     \\ \n|${row}|\n|______|'
}

// file_icon returns a themed icon for an entry in a file browser.
pub fn (app &App) file_icon(kind FileIcon, wide bool, options FileIconOptions) AsciiIcon {
	if wide && app.icon_extensions && kind !in [.folder, .open_folder] {
		if art := paper_icon(options.extension) {
			return AsciiIcon{cells: art, transparent: !app.icon_background}
		}
	}
	if app.icon_pack.len > 0 {
		size := if wide { '8x4' } else { '1x1' }
		if icon := app.icon_pack['${kind}.${size}'] {
			return AsciiIcon{ ...icon, transparent: !app.icon_background }
		}
	}
	return AsciiIcon{
		cells: if wide { outline_file_icons[int(kind)] } else { compact_file_icons[int(kind)] }
		transparent: !app.icon_background
	}
}

fn compact_app_icon(glyph string, name string) AsciiIcon {
	if glyph.len == 1 && glyph[0] > 32 && glyph[0] <= 126 { return AsciiIcon{cells: glyph} }
	for ch in name {
		if ch in `A` .. (`Z` + 1) || ch in `a` .. (`z` + 1) || ch in `0` .. (`9` + 1) {
			return AsciiIcon{cells: ch.ascii_str().to_upper()}
		}
	}
	return AsciiIcon{cells: '?'}
}

fn (app &App) app_icon(id string, name string, glyph string, art string, wide bool) AsciiIcon {
	compact := app.icon_pack['app-${id}.1x1'] or { compact_app_icon(glyph, name) }
	mut icon := compact
	if wide {
		icon = app.icon_pack['app-${id}.8x4'] or {
			parsed := parse_ascii_icon(art) or { AsciiIcon{} }
			if parsed.wide() { parsed } else {
				AsciiIcon{cells: ' ______ \n| [${compact.text()}]  |\n|      |\n|______|'}
			}
		}
	}
	return AsciiIcon{ ...icon, transparent: !app.icon_background }
}

// application_icon resolves app artwork using the active icon pack and the
// metadata registered with the desktop.
pub fn (app &App) application_icon(id string, info AppInfo, wide bool) AsciiIcon {
	if info.icon == '' && info.icon_art == '' && id != '' {
		for launcher in app.launchers {
			if launcher.options.icon_id == id {
				return app.app_icon(id, launcher.name, launcher.options.icon, launcher.options.icon_art, wide)
			}
		}
	}
	return app.app_icon(id, info.name, info.icon, info.icon_art, wide)
}

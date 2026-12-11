module paint

import encoding.utf8
import json2
import math
import os
import strconv
import strings
import vtk

const text_signature = '#!vtkdraw'

struct OpenedArt {
	file      DrawingFile
	from_text bool
}

fn open_art(text string, path string) !OpenedArt {
	input := text.trim_string_left('\xef\xbb\xbf')
	if os.file_ext(path).to_lower() == vtk.icon_extension {
		icon := vtk.parse_ascii_icon(input)!
		return OpenedArt{file: decode_text_art(icon.text())!}
	}
	if input.trim_space().starts_with('{') {
		if os.file_ext(path.trim_space()).to_lower() == '.vtkdraw' {
			return OpenedArt{file: decode_drawing(input)!}
		}
		if header := json2.decode[DrawingHeader](input) {
			if header.format == drawing_format {
				return OpenedArt{file: decode_drawing(input)!}
			}
		}
	}
	return OpenedArt{file: decode_text_art(input)!, from_text: true}
}

fn text_header(line string, inferred Page) !Page {
	mut fields := {
		'width': inferred.width
		'height': inferred.height
		'top': 0
		'right': 0
		'bottom': 0
		'left': 0
	}
	for token in line.fields() {
		key, value := token.split_once('=') or { return error('Use key=value in the #!vtkdraw header.') }
		if key in ['format', 'encoding'] { continue }
		if key !in fields { return error('Unknown #!vtkdraw setting ${key}.') }
		fields[key] = strconv.atoi(value) or { return error('${key} must be a whole number.') }
	}
	page := Page{fields['width'], fields['height'], fields['top'], fields['right'], fields['bottom'], fields['left']}
	page.validate()!
	if page.width < inferred.width || page.height < inferred.height {
		return error('The artwork exceeds the width or height declared in its #!vtkdraw header.')
	}
	return page
}

fn decode_text_art(input string) !DrawingFile {
	text := input.trim_string_left('\xef\xbb\xbf').replace('\r\n', '\n').replace('\r', '\n')
	mut body := text
	mut metadata := ''
	if text == text_signature || text.starts_with(text_signature + ' ') || text.starts_with(text_signature + '\t')
		|| text.starts_with(text_signature + '\n') {
		end := text.index_u8(`\n`)
		metadata = text[text_signature.len .. if end >= 0 { end } else { text.len }]
		body = if end >= 0 { text[end + 1..] } else { '' }
	}
	rows := read_art_rows(body, ArtCell{})!
	mut width := 1
	for row in rows { width = math.max(width, row.len) }
	inferred := Page{width: width, height: math.max(1, rows.len)}
	page := text_header(metadata, inferred)!
	strokes := if rows.len > 0 {
		[Stroke{patch: CellPatch{area: vtk.Rect{0, 0, width, rows.len}, rows: rows}}]
	} else {
		[]Stroke{}
	}
	return DrawingFile{page: page, strokes: strokes}
}

fn import_art(mut drawing Drawing, path string) ! {
	file := decode_text_art(os.read_file(path)!)!
	drawing.import_layer(file, path)
}

fn legacy_text(input string) string {
	if utf8.validate_str(input) { return input }
	mut text := strings.new_builder(input.len)
	for byte in input {
		if byte < 128 {
			text.write_u8(byte)
		} else {
			text.write_rune(cp437_high[int(byte) - 128])
		}
	}
	return text.str()
}

struct TextColors {
	base ArtCell
mut:
	fg int
	bg int
	inverted bool
}

fn (colors &TextColors) cell() ArtCell {
	if colors.inverted { return ArtCell{fg: colors.bg, bg: colors.fg} }
	return ArtCell{fg: colors.fg, bg: colors.bg}
}

fn (mut colors TextColors) set_color(channel int, rgb int) {
	if channel == 38 {
		colors.fg = rgb
	} else {
		colors.bg = rgb
	}
}

fn (mut colors TextColors) sgr(parameters string) {
	parts := parameters.split(';')
	mut i := 0
	for i < parts.len {
		part := parts[i]
		i++
		if part.contains(':') {
			sub := part.split(':').map(it.int())
			if sub[0] in [38, 48] && sub.len >= 3 {
				if sub[1] == 5 {
					colors.set_color(sub[0], vtk.color_as_rgb(vtk.color_256(sub[2])))
				} else if sub[1] == 2 && sub.len in [5, 6] {
					n := sub.len
					colors.set_color(sub[0], vtk.color_as_rgb(vtk.color_rgb(sub[n - 3], sub[n - 2], sub[n - 1])))
				}
			}
			continue
		}
		code := part.int()
		match code {
			0 { colors.fg, colors.bg, colors.inverted = colors.base.fg, colors.base.bg, false }
			7 { colors.inverted = true }
			27 { colors.inverted = false }
			30 ... 37 { colors.fg = vtk.color_as_rgb(code - 30) }
			39 { colors.fg = colors.base.fg }
			40 ... 47 { colors.bg = vtk.color_as_rgb(code - 40) }
			49 { colors.bg = colors.base.bg }
			90 ... 97 { colors.fg = vtk.color_as_rgb(code - 90 + 8) }
			100 ... 107 { colors.bg = vtk.color_as_rgb(code - 100 + 8) }
			38, 48 {
				if i >= parts.len { break }
				kind := parts[i].int()
				i++
				if kind == 5 {
					if i >= parts.len { break }
					colors.set_color(code, vtk.color_as_rgb(vtk.color_256(parts[i].int())))
					i++
				} else if kind == 2 {
					if i + 2 >= parts.len { break }
					colors.set_color(code, vtk.color_as_rgb(vtk.color_rgb(parts[i].int(), parts[i + 1].int(), parts[i + 2].int())))
					i += 3
				}
			}
			else {}
		}
	}
}

// Only color state affects the artwork. Other terminal commands are skipped.
fn (mut colors TextColors) escape_end(text string, start int) int {
	if start + 1 >= text.len { return text.len }
	kind := text[start + 1]
	mut i := start + 2
	if kind == `[` {
		for i < text.len && text[i] >= 0x20 && text[i] < 0x40 { i++ }
		if i < text.len && text[i] in 0x40 .. 0x7f {
			if text[i] == `m` { colors.sgr(text[start + 2 .. i]) }
			return i + 1
		}
		return i
	}
	if kind in [`]`, `P`, `^`, `_`, `X`] {
		for i < text.len {
			if kind == `]` && text[i] == 7 { return i + 1 }
			if text[i] == 27 && i + 1 < text.len && text[i + 1] == `\\` { return i + 2 }
			i++
		}
		return i
	}
	for i - 1 < text.len && text[i - 1] in 0x20 .. 0x30 { i++ }
	return math.min(i, text.len)
}

fn append_text_cells(mut row []ArtCell, text string, ink ArtCell) {
	mut ascii := true
	for byte in text {
		if byte >= 128 {
			ascii = false
			break
		}
	}
	if ascii {
		for byte in text { row << ArtCell{...ink, glyph: rune(byte), cluster: ''} }
		return
	}
	for cluster in text.graphemes() {
		glyph, count := utf8.decode_rune_at(cluster, 0)
		if glyph in 0x7f .. 0xa0 { continue }
		width := vtk.text_width(cluster)
		if width !in [1, 2] { continue }
		row << ArtCell{...ink, glyph: glyph, cluster: if count == cluster.len { '' } else { cluster }}
		if width == 2 { row << ArtCell{...ink, glyph: 0, cluster: ''} }
	}
}

fn read_art_rows(input string, base ArtCell) ![][]ArtCell {
	text := legacy_text(input)
	mut colors := TextColors{base: base, fg: base.fg, bg: base.bg}
	mut rows := [][]ArtCell{}
	mut row := []ArtCell{}
	mut at := 0
	mut open_row := false
	for at < text.len {
		byte := text[at]
		open_row = true
		match byte {
			`\r`, `\n` {
				rows << row
				if rows.len > max_page_extent { return error('The artwork has too many rows.') }
				row = []
				open_row = false
				at++
				if byte == `\r` && at < text.len && text[at] == `\n` { at++ }
			}
			`\t` {
				for _ in 0 .. 8 - row.len % 8 { row << colors.cell() }
				at++
			}
			27 { at = colors.escape_end(text, at) }
			else {
				if byte < 32 || byte == 127 {
					at++
					continue
				}
				start := at
				for at < text.len && text[at] >= 32 && text[at] != 127 { at++ }
				append_text_cells(mut row, text[start..at], colors.cell())
			}
		}
		if row.len > max_page_extent { return error('An artwork row exceeds ${max_page_extent} columns.') }
	}
	if open_row { rows << row }
	if rows.len > max_page_extent { return error('The artwork has too many rows.') }
	return rows
}

module paint

import io
import math
import os
import strings
import vtk
import vtk.app.programs.common

enum ExportFormat {
	text
	html
	dos
}

struct ExportOptions {
	format ExportFormat
	ansi   bool
	utf8   bool = true
	header bool
	area   ?vtk.Rect
}

fn encode_icon(file DrawingFile) !string {
	area := file.page.bounds()
	if !(area.w == 1 && area.h == 1) && !(area.w == vtk.icon_width && area.h == vtk.icon_height) {
		return error('Set the page size to 1x1 or 8x4 to save an icon.')
	}
	mut raster := Raster{}
	raster.render(area, file, none)
	mut text := strings.new_builder((area.w + 1) * area.h)
	for i, cell in raster.cells {
		if cell.glyph < 32 || cell.glyph > 126 || cell.cluster != '' {
			return error('Icons use printable ASCII characters only.')
		}
		text.write_u8(u8(cell.glyph))
		if (i + 1) % area.w == 0 { text.write_u8(`\n`) }
	}
	return text.str()
}

fn write_export_chunk(mut out io.Writer, chunk []u8) ! {
	mut offset := 0
	for offset < chunk.len {
		written := out.write(chunk[offset..])!
		if written <= 0 { return error('Short write while exporting art.') }
		offset += written
	}
}

fn write_glyph(mut row strings.Builder, cell ArtCell, options ExportOptions) {
	if cell.glyph == 0 {
		if !options.utf8 { row.write_u8(` `) }
		return
	}
	glyph := if options.utf8 { cell.glyph } else { rune(ascii_glyph(cell.glyph)) }
	if options.format == .html {
		match glyph {
			`&` { row.write_string('&amp;'); return }
			`<` { row.write_string('&lt;'); return }
			`>` { row.write_string('&gt;'); return }
			else {}
		}
	}
	if options.utf8 && cell.cluster != '' {
		row.write_string(cell.cluster)
	} else {
		row.write_rune(glyph)
	}
}

fn write_ansi_color(mut row strings.Builder, color int) {
	row.write_decimal((color >> 16) & 255)
	row.write_u8(`;`)
	row.write_decimal((color >> 8) & 255)
	row.write_u8(`;`)
	row.write_decimal(color & 255)
}

fn export_row(mut row strings.Builder, cells []ArtCell, options ExportOptions) {
	if options.format == .dos {
		mut fg, mut bg, mut attribute := -1, -1, u8(0)
		for x in 0 .. cells.len {
			cell := visible_cell(cells, x)
			if cell.fg != fg || cell.bg != bg {
				attribute = u8(nearest_dos_color(cell.bg) << 4 | nearest_dos_color(cell.fg))
				fg, bg = cell.fg, cell.bg
			}
			row.write_u8(if cell.glyph == 0 { ` ` } else { dos_glyph(cell.glyph) })
			row.write_u8(attribute)
		}
		return
	}
	mut fg, mut bg := default_fg, default_bg
	for x in 0 .. cells.len {
		cell := visible_cell(cells, x)
		if cell.glyph == 0 && options.utf8 { continue }
		changed := cell.fg != fg || cell.bg != bg
		if options.format == .html && changed {
			if fg != default_fg || bg != default_bg { row.write_string('</span>') }
			if cell.fg != default_fg || cell.bg != default_bg {
				row.write_string('<span style="color:#${cell.fg:06x};background-color:#${cell.bg:06x}">')
			}
		} else if options.format == .text && options.ansi && (x == 0 || changed) {
			row.write_string('\x1b[38;2;')
			write_ansi_color(mut row, cell.fg)
			row.write_string(';48;2;')
			write_ansi_color(mut row, cell.bg)
			row.write_u8(`m`)
		}
		write_glyph(mut row, cell, options)
		fg, bg = cell.fg, cell.bg
	}
	if options.format == .html && (fg != default_fg || bg != default_bg) {
		row.write_string('</span>')
	} else if options.format == .text && options.ansi {
		row.write_string('\x1b[0m')
	}
}

fn export_art(mut out io.Writer, file DrawingFile, options ExportOptions) ! {
	area := options.area or { file.page.bounds() }
	if options.format == .html {
		charset := if options.utf8 { 'utf-8' } else { 'us-ascii' }
		header := '<!doctype html>\n<html lang="en">\n<meta charset="${charset}">\n<title>${app_info.name}</title>\n<pre style="font-family:monospace;white-space:pre;color:#${default_fg:06x};background-color:#${default_bg:06x};width:max-content">'
		write_export_chunk(mut out, header.bytes())!
	} else if options.format == .text && options.header {
		page := if options.area == none { file.page } else { Page{width: area.w, height: area.h} }
		format := if options.ansi { 'ansi' } else { 'text' }
		encoding := if options.utf8 { 'utf8' } else { 'ascii' }
		header := '${text_signature} width=${page.width} height=${page.height} top=${page.top} right=${page.right} bottom=${page.bottom} left=${page.left} format=${format} encoding=${encoding}\n'
		write_export_chunk(mut out, header.bytes())!
	}
	mut raster := Raster{}
	mut row := strings.new_builder(area.w * 2)
	// Render in bands so exporting a large page does not allocate a full-page raster.
	end := area.y + area.h
	for y := area.y; y < end; y += raster_band_height {
		height := math.min(raster_band_height, end - y)
		raster.render(vtk.Rect{area.x, y, area.w, height}, file, none)
		for dy in 0 .. height {
			start := dy * area.w
			export_row(mut row, raster.cells[start .. start + area.w], options)
			if options.format == .text || (options.format == .html && y + dy + 1 < end) {
				row.write_u8(`\n`)
			}
			write_export_chunk(mut out, []u8(row))!
			row.go_back_to(0)
		}
	}
	if options.format == .html {
		write_export_chunk(mut out, '</pre>\n</html>\n'.bytes())!
	}
}

@[heap]
struct ExportForm {
mut:
	ansi &vtk.Ctl @[required]
	utf8 &vtk.Ctl @[required]
	header &vtk.Ctl @[required]
	hint &vtk.Ctl @[required]
}

fn export_format_changed(mut c vtk.Ctl, mut _ vtk.App) {
	mut form := c.context[ExportForm]() or { return }
	format := ExportFormat.from(c.get_value()) or { return }
	form.ansi.disabled = format != .text
	form.header.disabled = format != .text
	form.utf8.disabled = format == .dos
	form.hint.set_text(if format == .dos { 'Raw CP437 + VGA color byte per cell.' } else { '' })
}

fn export_options(drawing &Drawing, title string, mut app vtk.App) ?ExportOptions {
	mut body := vtk.box(true)
	add_label(mut body, 'Format')
	mut formats := vtk.combo()
	for label in ['Text', 'HTML', 'DOS video cells'] { formats.add_item(label) }
	formats.set_value(int(ExportFormat.text))
	mut ansi := vtk.checkbox('ANSI colors', false)
	mut utf8_chars := vtk.checkbox('UTF-8 characters', true)
	mut header := vtk.checkbox('Include page header', false)
	mut hint := vtk.label('')
	hint.min_w = 36
	formats.set_context(&ExportForm{ansi: ansi, utf8: utf8_chars, header: header, hint: hint})
	formats.changed = export_format_changed
	body.add(mut formats)
	body.add(mut ansi)
	body.add(mut utf8_chars)
	body.add(mut header)
	body.add(mut hint)
	apply := form_buttons(mut body, accept_form)
	mut window := app.dialog(title, mut body)
	app.set_default_button(mut window, apply)
	app.set_focus(formats)
	accepted := app.modal_for(mut window, drawing.window) == 1
	app.destroy_ctl(mut window)
	if !accepted { return none }
	format := ExportFormat.from(formats.get_value()) or { return none }
	return ExportOptions{format: format, ansi: ansi.get_value() != 0, utf8: utf8_chars.get_value() != 0, header: header.get_value() != 0}
}

fn export_document(drawing &Drawing, active_layer_only bool) DrawingFile {
	file := drawing.document()
	if !active_layer_only { return file }
	return DrawingFile{...file, layers: file.layers.map(Layer{...it, visible: it.id == file.active_layer})}
}

fn export_dialog(drawing &Drawing, scope PaintAction, mut app vtk.App) {
	name, suffix := match scope {
		.export_layer { 'layer', '-layer' }
		.export_selection { 'selection', '-selection' }
		else { 'canvas', '' }
	}
	mut area := ?vtk.Rect(none)
	if scope == .export_selection {
		selection := drawing.selection()
		if selection.w == 0 || selection.h == 0 {
			app.notify('Select an area to export.', 2500)
			return
		}
		area = selection
	}
	title := 'Export ${name}'
	settings := export_options(drawing, title, mut app) or { return }
	options := ExportOptions{...settings, area: area}
	extension := match options.format {
		.html { '.html' }
		.text { if options.ansi { '.ans' } else { '.txt' } }
		.dos { '.bin' }
	}
	path := app.file_save_for(drawing.window, title, drawing.file_stem() + suffix + extension) or { return }
	if path.trim_space() == '' { return }
	if drawing.path != '' && os.real_path(path) == os.real_path(drawing.path) {
		app.msgbox_for(drawing.window, 'Cannot export art', 'Choose a different path from the editable drawing.')
		return
	}
	if !common.confirm_replace(mut app, drawing.window, path) { return }
	file := export_document(drawing, scope == .export_layer)
	vtk.save_atomic_with(path, fn [file, options] (mut out os.File) ! {
		export_art(mut out, file, options)!
	}) or {
		app.msgbox_for(drawing.window, 'Cannot export art', err.msg())
		return
	}
	app.notify('Exported ${path}', 1500)
}

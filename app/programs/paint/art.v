module paint

import encoding.utf8
import json2
import math
import vtk

const drawing_format = 'vtk-drawing'
const drawing_version = 5
const max_legacy_coordinate = 10000
const max_page_extent = max_legacy_coordinate + 5
const default_fg = 0x59adff
const default_bg = 0x0d0f14
const max_tip_size = 5
const max_tip_span = max_tip_size * 2 - 1
const raster_band_height = 64
const default_palette = [0x000000, 0xffffff, 0x808080, 0xc0c0c0, 0xe53935, 0xff8c00, 0xffd114,
	0x79c942, 0x008f48, 0x00c8c8, 0x59adff, 0x2850c8, 0x843dcc, 0xee60a8, 0x8b5028, 0xffc99b]

enum PencilShape {
	round
	square
	diamond
	horizontal
	vertical
}

enum InkMode {
	draw
	paint_fg
	paint_bg
	erase
}

struct Point {
	x int
	y int
}

enum Coverage {
	opaque
	transparent
	foreground
	background
	colors
}

struct ArtCell {
mut:
	glyph rune = ` `
	cluster string @[omitempty]
	fg    int = default_fg
	bg    int = default_bg
	coverage Coverage @[omitempty]
}

struct Page {
	width  int = 72
	height int = 15
	top    int
	right  int
	bottom int
	left   int
}

fn (page Page) bounds() vtk.Rect {
	return vtk.Rect{0, 0, page.width, page.height}
}

fn (page Page) drawable() vtk.Rect {
	return vtk.Rect{page.left, page.top, page.width - page.left - page.right, page.height - page.top - page.bottom}
}

fn (page Page) validate() ! {
	if page.width < 1 || page.width > max_page_extent || page.height < 1 || page.height > max_page_extent {
		return error('Width and height must be between 1 and ${max_page_extent}.')
	}
	if page.left < 0 || page.right < 0 || page.top < 0 || page.bottom < 0
		|| i64(page.left) + page.right >= page.width || i64(page.top) + page.bottom >= page.height {
		return error('Margins must be nonnegative and leave at least one drawable cell.')
	}
}

// Each stroke keeps its original clipping rectangle when page settings change.
struct Stroke {
	layer int @[omitempty]
	mode  InkMode
	ink   ArtCell
	tip   PencilShape
	size  int @[omitempty]
	width int @[omitempty]
	height int @[omitempty]
	clip  vtk.Rect
	filled bool @[omitempty]
	patch ?CellPatch @[omitempty]
mut:
	points []Point @[omitempty]
}

// An empty patch clears its area. Populated patches carry dense rows, imported
// ragged rows, or a uniform color edit.
struct CellPatch {
	area  vtk.Rect
	cells []ArtCell @[omitempty]
	rows  [][]ArtCell @[omitempty]
	fill  ?ArtCell @[omitempty]
	preserve_spaces bool @[omitempty]
}

struct DrawingHeader {
	format  string
	version int
}

struct DrawingFile {
	format  string = drawing_format
	version int = drawing_version
	page    Page
	strokes []Stroke
	palette []int = default_palette
	custom_palettes []NamedPalette @[omitempty]
	layers []Layer = initial_layers
	active_layer int @[omitempty]
}

struct LegacyStroke {
	rgb    int
	shape  PencilShape
	size   int
	erase  bool
	points []Point
}

struct LegacyFile {
	strokes []LegacyStroke
}

fn encode_drawing(file DrawingFile) string {
	return json2.encode(file, prettify: true)
}

fn valid_rgb(rgb int) bool {
	return rgb >= 0 && rgb <= 0xffffff
}

fn (cell ArtCell) valid() bool {
	if !valid_rgb(cell.fg) || !valid_rgb(cell.bg) { return false }
	if cell.cluster == '' {
		return cell.glyph == 0 || (cell.glyph <= 0x10ffff && cell.glyph !in 0xd800 .. 0xe000 && vtk.rune_width(cell.glyph) > 0)
	}
	if !utf8.validate_str(cell.cluster) || cell.cluster.graphemes().len != 1 { return false }
	first, _ := utf8.decode_rune_at(cell.cluster, 0)
	if cell.glyph != first || cell.cluster.runes().any(it < 32 || it in 0x7f .. 0xa0) { return false }
	return cell.columns() in [1, 2]
}

fn (cell ArtCell) columns() int {
	return if cell.cluster != '' { vtk.text_width(cell.cluster) } else { vtk.rune_width(cell.glyph) }
}

fn (cell ArtCell) glyph_text() string {
	return if cell.cluster != '' { cell.cluster } else { cell.glyph.str() }
}

fn (cell ArtCell) blank_glyph() ArtCell {
	return ArtCell{ ...cell, glyph: ` `, cluster: '' }
}

fn (mut cell ArtCell) recolor(rgb int, background bool) {
	if background {
		cell.bg = rgb
	} else {
		cell.fg = rgb
	}
	if cell.coverage == .transparent {
		cell.coverage = if background { .background } else { .foreground }
	} else if (background && cell.coverage == .foreground) || (!background && cell.coverage == .background) {
		cell.coverage = .colors
	}
}

fn (mut cell ArtCell) overlay(top ArtCell) {
	match top.coverage {
		.opaque { cell = top }
		.transparent {}
		.foreground { cell.recolor(top.fg, false) }
		.background { cell.recolor(top.bg, true) }
		.colors {
			cell.recolor(top.fg, false)
			cell.recolor(top.bg, true)
		}
	}
}

// A cropped row or a later edit can leave one half of a wide glyph visible.
fn visible_cell(cells []ArtCell, x int) ArtCell {
	cell := cells[x]
	if cell.glyph == 0 && (x == 0 || cells[x - 1].columns() != 2) {
		return cell.blank_glyph()
	}
	if cell.columns() == 2 && (x + 1 == cells.len || cells[x + 1].glyph != 0) {
		return cell.blank_glyph()
	}
	return cell
}

fn valid_area(area vtk.Rect) bool {
	return area.x >= 0 && area.y >= 0 && area.w > 0 && area.h > 0
		&& i64(area.x) + area.w <= max_page_extent && i64(area.y) + area.h <= max_page_extent
}

fn valid_stroke(size int, points []Point) bool {
	return size >= 1 && size <= max_tip_size && points.len > 0
}

fn (stroke Stroke) tip_span() (int, int) {
	if stroke.size > 0 {
		span := stroke.size * 2 - 1
		return span, span
	}
	return stroke.width, stroke.height
}

fn (stroke Stroke) art_bounds() vtk.Rect {
	if patch := stroke.patch { return patch.area }
	if stroke.points.len == 0 { return vtk.Rect{} }
	mut left, mut right := stroke.points[0].x, stroke.points[0].x
	mut top, mut bottom := stroke.points[0].y, stroke.points[0].y
	for point in stroke.points {
		left, right = math.min(left, point.x), math.max(right, point.x)
		top, bottom = math.min(top, point.y), math.max(bottom, point.y)
	}
	width, height := stroke.tip_span()
	return vtk.Rect{left - (width - 1) / 2, top - (height - 1) / 2,
		right - left + width, bottom - top + height}.intersection(stroke.clip)
}

fn decode_drawing(text string) !DrawingFile {
	header := json2.decode[DrawingHeader](text) or { return error('Invalid VTK drawing JSON.') }
	if header.format != drawing_format { return error('Not a VTK drawing.') }
	match header.version {
		1, 2 { return decode_legacy(text) }
		3, 4, drawing_version {}
		else { return error('Unsupported VTK drawing version ${header.version}.') }
	}
	file := json2.decode[DrawingFile](text) or { return error('Invalid VTK drawing data.') }
	file.page.validate()!
	if file.palette.len != default_palette.len || file.palette.any(!valid_rgb(it)) {
		return error('Invalid color palette.')
	}
	for palette in file.custom_palettes {
		if !palette.valid() { return error('Invalid custom palette.') }
	}
	mut layer_ids := map[int]bool{}
	for layer in file.layers {
		if layer.id < 0 || layer.id in layer_ids || !valid_layer_name(layer.name) { return error('Invalid layer.') }
		layer_ids[layer.id] = true
	}
	if file.active_layer !in layer_ids { return error('Invalid active layer.') }
	for stroke in file.strokes {
		if stroke.layer !in layer_ids { return error('Stroke refers to an unknown layer.') }
		if patch := stroke.patch {
			if !valid_area(patch.area) || (patch.cells.len != 0 && patch.cells.len != patch.area.w * patch.area.h)
				|| patch.cells.any(!it.valid()) || stroke.points.len != 0 || stroke.filled
				|| (patch.preserve_spaces && patch.rows.len == 0)
				|| (patch.rows.len != 0 && (patch.rows.len != patch.area.h || patch.cells.len != 0 || patch.fill != none)) {
				return error('Invalid cell edit.')
			}
			if fill := patch.fill {
				if patch.cells.len != 0 || !fill.valid() || fill.coverage !in [.foreground, .background] {
					return error('Invalid color edit.')
				}
			}
			for row in patch.rows {
				if row.len > patch.area.w || row.any(!it.valid()) { return error('Invalid imported row.') }
			}
			continue
		}
		clip := stroke.clip
		width, height := stroke.tip_span()
		if width < 1 || width > max_tip_span || height < 1 || height > max_tip_span || stroke.points.len == 0
			|| stroke.size < 0 || stroke.size > max_tip_size
			|| !stroke.ink.valid() || stroke.ink.columns() != 1 || stroke.ink.coverage != .opaque || !valid_area(clip) {
			return error('Invalid stroke settings or clipping rectangle.')
		}
		if stroke.points.any(!clip.contains(it.x, it.y)) { return error('Invalid drawing coordinates.') }
		if stroke.filled && (stroke.points.len < 4 || stroke.points[0] != stroke.points.last()) {
			return error('A filled shape needs a closed outline.')
		}
	}
	return DrawingFile{ ...file, version: drawing_version }
}

fn decode_legacy(text string) !DrawingFile {
	file := json2.decode[LegacyFile](text)!
	default_page := Page{}
	mut width, mut height := default_page.width, default_page.height
	for stroke in file.strokes {
		if !valid_rgb(stroke.rgb) || !valid_stroke(stroke.size, stroke.points) {
			return error('Invalid pencil color, size or empty stroke.')
		}
		for point in stroke.points {
			if point.x < 0 || point.y < 0 || point.x > max_legacy_coordinate || point.y > max_legacy_coordinate {
				return error('Invalid drawing coordinates.')
			}
			width = math.max(width, point.x + stroke.size)
			height = math.max(height, point.y + stroke.size)
		}
	}
	page := Page{width: width, height: height}
	strokes := file.strokes.map(Stroke{
		mode: if it.erase { .erase } else { .draw }
		ink: ArtCell{glyph: `█`, fg: it.rgb, bg: it.rgb}
		tip: it.shape
		size: it.size
		clip: page.bounds()
		points: it.points
	})
	return DrawingFile{page: page, strokes: strokes}
}

struct Raster {
mut:
	area  vtk.Rect
	cells []ArtCell
	scratch []ArtCell
	crossings []f64
}

fn reset_cells(mut cells []ArtCell, length int, coverage Coverage) {
	blank := ArtCell{coverage: coverage}
	if cells.len != length {
		cells = []ArtCell{len: length, init: blank}
	} else {
		for mut cell in cells { cell = blank }
	}
}

fn pencil_cell(tip PencilShape, width int, height int, x int, y int) bool {
	// Even diameters have two central cells. Odd diameters retain the original tips.
	rx, ry := math.max(1, (width - 1) / 2), math.max(1, (height - 1) / 2)
	dx := if width % 2 == 0 && x > 0 { x - 1 } else { math.abs(x) }
	dy := if height % 2 == 0 && y > 0 { y - 1 } else { math.abs(y) }
	ax, ay := dx * ry, dy * rx
	return match tip {
		.round { ax * ax + ay * ay <= rx * rx * ry * ry }
		.square { true }
		.diamond { ax + ay <= rx * ry }
		.horizontal { y == 0 }
		.vertical { x == 0 }
	}
}

fn (mut raster Raster) apply_ink(at int, stroke Stroke) {
	match stroke.mode {
		.draw { raster.cells[at] = stroke.ink }
		.paint_fg { raster.cells[at].recolor(stroke.ink.fg, false) }
		.paint_bg { raster.cells[at].recolor(stroke.ink.bg, true) }
		.erase { raster.cells[at] = ArtCell{coverage: .transparent} }
	}
}

fn (mut raster Raster) fill_shape(clip vtk.Rect, stroke Stroke) {
	mut top, mut bottom := stroke.points[0].y, stroke.points[0].y
	for point in stroke.points {
		top = math.min(top, point.y)
		bottom = math.max(bottom, point.y)
	}
	// Pair intersections along each scanline, including the concave parts of a star.
	for y in math.max(top, clip.y) .. math.min(bottom, clip.y + clip.h) {
		raster.crossings.clear()
		for i in 1 .. stroke.points.len {
			a, b := stroke.points[i - 1], stroke.points[i]
			if y < math.min(a.y, b.y) || y >= math.max(a.y, b.y) { continue }
			x := a.x + f64(y - a.y) * (b.x - a.x) / (b.y - a.y)
			raster.crossings << x
		}
		raster.crossings.sort()
		row := (y - raster.area.y) * raster.area.w - raster.area.x
		for i := 0; i + 1 < raster.crossings.len; i += 2 {
			left := math.max(clip.x, int(math.ceil(raster.crossings[i])))
			right := math.min(clip.x + clip.w - 1, int(math.floor(raster.crossings[i + 1])))
			for x in left .. right + 1 { raster.apply_ink(row + x, stroke) }
		}
	}
}

fn (mut raster Raster) stamp(clip vtk.Rect, stroke Stroke, x int, y int) {
	width, height := stroke.tip_span()
	for dy in math.max(-((height - 1) / 2), clip.y - y) .. math.min(height / 2 + 1, clip.y + clip.h - y) {
		for dx in math.max(-((width - 1) / 2), clip.x - x) .. math.min(width / 2 + 1, clip.x + clip.w - x) {
			if !pencil_cell(stroke.tip, width, height, dx, dy) { continue }
			at := (y + dy - raster.area.y) * raster.area.w + x + dx - raster.area.x
			raster.apply_ink(at, stroke)
		}
	}
}

// Use the same cell interpolation for freehand strokes and shape outlines.
fn (mut raster Raster) segment(clip vtk.Rect, stroke Stroke, from Point, to Point) {
	width, height := stroke.tip_span()
	if math.max(from.x, to.x) + width / 2 < clip.x || math.min(from.x, to.x) - width / 2 >= clip.x + clip.w
		|| math.max(from.y, to.y) + height / 2 < clip.y || math.min(from.y, to.y) - height / 2 >= clip.y + clip.h {
		return
	}
	mut x, mut y := from.x, from.y
	dx, dy := math.abs(to.x - x), -math.abs(to.y - y)
	sx, sy := if x < to.x { 1 } else { -1 }, if y < to.y { 1 } else { -1 }
	mut err := dx + dy
	for {
		raster.stamp(clip, stroke, x, y)
		if x == to.x && y == to.y { break }
		e := 2 * err
		if e >= dy {
			err += dy
			x += sx
		}
		if e <= dx {
			err += dx
			y += sy
		}
	}
}

fn (mut raster Raster) stroke(stroke Stroke) {
	if patch := stroke.patch {
		area := raster.area.intersection(patch.area)
		if area.w == 0 || area.h == 0 { return }
		for y in area.y .. area.y + area.h {
			to := (y - raster.area.y) * raster.area.w + area.x - raster.area.x
			from := (y - patch.area.y) * patch.area.w + area.x - patch.area.x
			if patch.rows.len != 0 {
				row := patch.rows[y - patch.area.y]
				x := area.x - patch.area.x
				width := math.min(area.w, row.len - x)
				for i in 0 .. math.max(0, width) {
					if patch.preserve_spaces || row[x + i] != ArtCell{} { raster.cells[to + i].overlay(row[x + i]) }
				}
			} else if fill := patch.fill {
				for i in to .. to + area.w { raster.cells[i].overlay(fill) }
			} else if patch.cells.len == 0 {
				for i in to .. to + area.w { raster.cells[i] = ArtCell{coverage: .transparent} }
			} else {
				for i in 0 .. area.w { raster.cells[to + i].overlay(patch.cells[from + i]) }
			}
		}
		return
	}
	clip := raster.area.intersection(stroke.clip)
	if clip.w == 0 || clip.h == 0 || stroke.points.len == 0 { return }
	if stroke.filled { raster.fill_shape(clip, stroke) }
	raster.segment(clip, stroke, stroke.points[0], stroke.points[0])
	for i in 1 .. stroke.points.len {
		raster.segment(clip, stroke, stroke.points[i - 1], stroke.points[i])
	}
}

fn (mut raster Raster) render_layer(area vtk.Rect, strokes []Stroke, layer int) {
	raster.area = area
	reset_cells(mut raster.cells, area.w * area.h, .transparent)
	for stroke in strokes {
		if stroke.layer == layer { raster.stroke(stroke) }
	}
}

@[params]
struct RenderOptions {
	backdrop Coverage
	active_layer_only bool
}

fn (mut raster Raster) render(area vtk.Rect, file DrawingFile, pending ?Stroke, options RenderOptions) {
	reset_cells(mut raster.scratch, area.w * area.h, options.backdrop)
	for layer in file.layers {
		if !layer.visible || (options.active_layer_only && layer.id != file.active_layer) { continue }
		raster.render_layer(area, file.strokes, layer.id)
		if stroke := pending {
			if stroke.layer == layer.id { raster.stroke(stroke) }
		}
		for i, cell in raster.cells { raster.scratch[i].overlay(cell) }
	}
	raster.area = area
	raster.cells, raster.scratch = raster.scratch, raster.cells
}

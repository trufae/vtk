module files

import math
import os
import time
import vtk
import vtk.app.programs.pics

enum View {
	list
	icons
	columns
}

const header_rows = 2
const tile_width = 14
const compact_tile_height = 4
const large_tile_height = vtk.icon_height + 1
const column_min = 20

struct Column {
	path        string
	scan_capped bool
mut:
	entries []Entry
	cursor  int = -1
}

fn theme_of(p &Pane) vtk.Theme {
	return p.shared.app.theme
}

fn focused(c &vtk.Ctl, p &Pane) bool {
	if f := p.shared.app.focused_ctl() { return f == c }
	return false
}

fn ellipsis(s &vtk.Screen) string {
	return if s.ascii { '~' } else { '…' }
}

fn clip_text(text string, width int, tail string) string {
	if width <= 0 { return '' }
	if vtk.text_width(text) <= width { return text }
	mut out := ''
	mut used := 0
	for r in text.runes() {
		w := vtk.rune_width(r)
		if used + w > width - 1 { break }
		out += r.str()
		used += w
	}
	return out + tail
}

fn size_text(size i64) string {
	if size < 0 { return '' }
	if size < 1000 { return '${size}B' }
	mut value := f64(size)
	mut unit := 0
	units := ['k', 'M', 'G', 'T']
	for value >= 999.95 && unit < 3 {
		value /= 1000.0
		unit++
	}
	scaled := int(value * 10.0 + 0.5)
	if scaled < 100 {
		return '${scaled / 10}.${scaled % 10}${units[unit]}'
	}
	return '${scaled / 10}${units[unit]}'
}

fn entry_kind(e &Entry) vtk.FileIcon {
	if e.dir { return .folder }
	return match e.ext {
		'.txt', '.md', '.markdown', '.v', '.c', '.h', '.json', '.toml', '.ini', '.cfg', '.yaml',
		'.yml',
		'.sh', '.py', '.js', '.ts', '.go', '.rs', '.css', '.html' { .text }
		'.png', '.jpg', '.jpeg', '.gif', '.bmp', '.svg', '.webp', '.ico', '.vtkdraw', '.vtkicon' { .image }
		'.mp3', '.wav', '.flac', '.ogg', '.m4a', '.aiff' { .audio }
		'.mp4', '.mkv', '.mov', '.avi', '.webm' { .video }
		'.zip', '.tar', '.gz', '.bz2', '.xz', '.7z', '.rar' { .archive }
		'.o', '.a', '.so', '.dylib', '.exe', '.bin' { .binary }
		'.pdf' { .pdf }
		else { .file }
	}
}

fn kind_name(e &Entry) string {
	if e.program != none { return 'Program link' }
	return match entry_kind(e) {
		.folder { 'Folder' }
		.text { 'Text' }
		.image { 'Image' }
		.audio { 'Audio' }
		.video { 'Video' }
		.archive { 'Archive' }
		.pdf { 'PDF' }
		else { if e.ext != '' { e.ext[1..].to_upper() } else { 'File' } }
	}
}

fn entry_icon(app &vtk.App, e &Entry, wide bool, panes []&Pane) vtk.AsciiIcon {
	if program := e.program { return app.application_icon(program.id, program.info, wide) }
	if e.dir && panes.len > 0 {
		path := if e.link { os.real_path(e.path) } else { e.path }
		if folder_window(panes, path) != none { return app.file_icon(.open_folder, wide) }
	}
	return app.file_icon(entry_kind(e), wide, extension: e.ext)
}

fn entry_color(e &Entry, kind vtk.FileIcon, t vtk.Theme) int {
	if e.dir { return t.accent }
	if e.link { return vtk.cyan }
	return match kind {
		.image { vtk.magenta }
		.archive { vtk.yellow }
		.binary { vtk.green }
		else { if e.ext == '.sh' { vtk.green } else { t.fg } }
	}
}

fn (p &Pane) column_entries(column int) []Entry {
	return if column == p.cols.len - 1 { p.entries } else { p.cols[column].entries }
}

struct EntryGrid {
	area   vtk.Rect
	cols   int = 1
	rows   int
	cell_w int
	cell_h int = 1
}

fn (p &Pane) entry_grid() EntryGrid {
	r := p.canvas.content_rect()
	if p.view == .icons { return icon_grid(p.shared.app, r) }
	area := r.inset(vtk.Insets{top: if p.view == .columns { 1 } else { header_rows }})
	return EntryGrid{area: area, rows: area.h, cell_w: math.max(1, area.w)}
}

fn icon_grid(app &vtk.App, bounds vtk.Rect) EntryGrid {
	wide := app.large_icons() && bounds.h >= large_tile_height
	height := if wide { large_tile_height } else { compact_tile_height }
	cols, rows := bounds.w / tile_width, bounds.h / height
	return EntryGrid{area: vtk.Rect{bounds.x, bounds.y, cols * tile_width, rows * height},
		cols: math.max(1, cols), rows: rows, cell_w: tile_width, cell_h: height}
}

fn (g &EntryGrid) tile(slot int) vtk.Rect {
	return vtk.Rect{g.area.x + (slot % g.cols) * g.cell_w, g.area.y + (slot / g.cols) * g.cell_h,
		g.cell_w, g.cell_h}
}

fn (g &EntryGrid) row_count(entries int) int {
	return (entries + g.cols - 1) / g.cols
}

fn pane_rows(c &vtk.Ctl) (int, int) {
	p := pane_from(c) or { return 0, 0 }
	if p.issue != '' { return 0, 0 }
	grid := p.entry_grid()
	return grid.row_count(p.entries.len), grid.rows
}

// ---------------------------------------------------------------------------
// Painting
// ---------------------------------------------------------------------------

struct ListColumns {
mut:
	name_x int = 3
	name_w int
	size_x int
	size_w int
	kind_x int
	kind_w int
	date_x int
	date_w int
}

fn list_columns(width int) ListColumns {
	mut c := ListColumns{}
	right := width - 2
	if width >= 56 { c.date_w = 11 }
	if width >= 38 { c.kind_w = 10 }
	if width >= 26 { c.size_w = 8 }
	c.date_x = right - c.date_w
	c.kind_x = c.date_x - c.kind_w - 1
	c.size_x = c.kind_x - c.size_w - 1
	c.name_w = math.max(4, c.size_x - c.name_x - 1)
	return c
}

fn paint_pane(mut c vtk.Ctl, mut s vtk.Screen) {
	mut p := pane_from(c) or { return }
	t := theme_of(p)
	r := c.rect()
	s.fill(r, ` `, t.fg, t.bg)
	if p.issue != '' {
		s.text(r.x + 1, r.y, clip_text(p.issue, math.max(1, r.w - 2), ellipsis(s)), vtk.red, t.bg, 0)
		return
	}
	drag := if p.shared.drag.origin == desktop_drag_origin { p.shared.drag } else {
		active_drag(p.shared.app) or { Drag{} }
	}
	match p.view {
		.list { p.paint_list(mut s, r, t, drag) }
		.icons { p.paint_icons(mut s, t, drag) }
		.columns { p.paint_columns(mut s, r, t, drag) }
	}
	if band := p.marquee {
		if !c.has_mouse_capture() { return }
		if band.w == 1 || band.h == 1 {
			s.fill(band, if band.w == 1 { `│` } else { `─` }, t.accent, t.bg)
		} else {
			s.frame(band, false, t.accent, t.bg)
		}
	}
}

fn (p &Pane) row_style(e Entry, index int, selected bool, has_focus bool, t vtk.Theme, drag Drag) (int, int, int) {
	drop := drag.active && drag.target == p.id && drag.target_col == -1 && drag.target_row == index
	mut fg := if e.dir { t.accent } else { t.fg }
	mut bg := t.bg
	mut attr := if e.dir { vtk.bold } else { 0 }
	if selected {
		bg = if has_focus { t.focus_bg } else { t.sel_bg }
		fg = if has_focus { t.focus_fg } else { t.sel_fg }
	}
	if drag.active && drag.paths.any(it == e.path) {
		fg = t.dim
		attr |= vtk.italic
	}
	if drop {
		bg = t.sel_bg
		fg = t.sel_fg
		attr |= vtk.bold | vtk.reverse
	}
	return fg, bg, attr
}

fn (p &Pane) paint_list(mut s vtk.Screen, r vtk.Rect, t vtk.Theme, drag Drag) {
	grid := p.entry_grid()
	if grid.rows == 0 { return }
	cols := list_columns(r.w)
	has_focus := focused(p.canvas, p)
	arrow := if p.descending { '▾' } else { '▴' }
	head_bg := t.bg
	head_fg := t.dim
	name_attr := if p.sort == .name { vtk.bold | vtk.underline } else { vtk.bold }
	s.text(r.x + cols.name_x, r.y, 'Name', head_fg, head_bg, name_attr)
	if p.sort == .name { s.text(r.x + cols.name_x + 5, r.y, arrow, head_fg, head_bg, 0) }
	if cols.size_w > 0 {
		label := 'Size'
		s.text(r.x + cols.size_x + cols.size_w - label.len, r.y, label, head_fg, head_bg,
			if p.sort == .size { vtk.bold | vtk.underline } else { vtk.bold })
	}
	if cols.kind_w > 0 {
		s.text(r.x + cols.kind_x, r.y, 'Type', head_fg, head_bg,
			if p.sort == .kind { vtk.bold | vtk.underline } else { vtk.bold })
	}
	if cols.date_w > 0 {
		s.text(r.x + cols.date_x, r.y, 'Modified', head_fg, head_bg,
			if p.sort == .date { vtk.bold | vtk.underline } else { vtk.bold })
	}
	s.fill(vtk.Rect{r.x, r.y + 1, r.w, 1}, `─`, t.dim, t.bg)
	for row in 0 .. math.min(grid.rows, p.entries.len - p.canvas.top) {
		index, y := p.canvas.top + row, grid.area.y + row
		e := p.entries[index]
		sel := e.path in p.selected
		fg, bg, attr := p.row_style(e, index, sel, has_focus, t, drag)
		s.fill(vtk.Rect{r.x, y, r.w, 1}, ` `, fg, bg)
		if index == p.cursor {
			s.text(r.x, y, '▸', if sel { fg } else { t.accent }, bg, 0)
		}
		kind := entry_kind(&e)
		entry_icon(p.shared.app, &e, false, p.shared.panes).draw(mut s, r.x + 1, y, if sel { fg } else { entry_color(&e, kind, t) }, bg, 0)
		s.text(r.x + cols.name_x, y, clip_text(e.name, cols.name_w, ellipsis(s)), fg, bg, attr)
		if cols.size_w > 0 && !e.dir {
			label := size_text(e.size)
			s.text(r.x + cols.size_x + cols.size_w - vtk.text_width(label), y, label, fg, bg, 0)
		}
		if cols.kind_w > 0 {
			s.text(r.x + cols.kind_x, y, clip_text(kind_name(&e), cols.kind_w - 1, ellipsis(s)), fg,
				bg, 0)
		}
		if cols.date_w > 0 && e.modified > 0 {
			stamp := time.unix(e.modified).ymmdd()
			s.text(r.x + cols.date_x, y, stamp, fg, bg, 0)
		}
	}
}

fn (mut p Pane) paint_icons(mut s vtk.Screen, t vtk.Theme, drag Drag) {
	grid := p.entry_grid()
	has_focus := focused(p.canvas, p)
	start := p.canvas.top * grid.cols
	for slot in 0 .. math.min(grid.rows * grid.cols, p.entries.len - start) {
		index := start + slot
		e := p.entries[index]
		sel := e.path in p.selected
		fg, bg, attr := p.row_style(e, index, sel, has_focus, t, drag)
		icon_fg := if sel { fg } else { entry_color(&e, entry_kind(&e), t) }
		paint_tile(mut s, grid.tile(slot), e, mut p.shared.app, mut p.thumbnails, p.shared.panes,
			TileStyle{icon_fg, fg, bg, attr, index == p.cursor, true})
	}
}

struct TileStyle {
	icon_fg int
	fg int
	bg int
	attr int
	cursor bool
	fill bool
}

fn paint_tile(mut s vtk.Screen, tile vtk.Rect, e Entry, mut app vtk.App, mut thumbnails pics.Thumbnails, panes []&Pane, style TileStyle) {
	if style.fill { s.fill(tile, ` `, style.fg, style.bg) }
	name := clip_text(e.name, tile.w - 2, ellipsis(s))
	name_x := tile.x + math.max(0, (tile.w - vtk.text_width(name)) / 2)
	name_y := tile.y + tile.h - 1
	if style.cursor { s.put(tile.x, name_y, `>`, style.fg, style.bg, style.attr) }
	s.text(name_x, name_y, name, style.fg, style.bg, style.attr)
	wide := tile.h == large_tile_height
	if wide && app.picture_thumbnails && !e.dir && e.program == none && pics.supports_file(e.path) {
		if photo := thumbnails.picture(e.path, mut app) {
			area := vtk.Rect{tile.x + (tile.w - vtk.icon_width) / 2, tile.y, vtk.icon_width, vtk.icon_height}
			s.draw_image(area, &photo, mode: .mosaic, bg: style.bg)
			return
		}
	}
	icon := entry_icon(app, &e, wide, panes)
	width := if icon.wide() { vtk.icon_width } else { 1 }
	icon_y := if icon.wide() { tile.y } else { tile.y + 1 }
	icon.draw(mut s, tile.x + (tile.w - width) / 2, icon_y, style.icon_fg, style.bg, style.attr)
}

fn (p &Pane) column_layout() (int, int) {
	width := p.canvas.content_rect().w
	if p.cols.len == 0 { return 0, math.max(1, width) }
	fit := math.max(1, width / column_min)
	first := math.max(0, p.cols.len - fit)
	shown := p.cols.len - first
	return first, math.max(1, width / math.max(1, shown))
}

fn column_area(r vtk.Rect, slot int, width int, last bool) vtk.Rect {
	offset := slot * width
	return vtk.Rect{r.x + offset, r.y, if last { r.w - offset } else { width - 1 }, r.h}
}

fn (p &Pane) column_top(column int, rows int) int {
	return if column == p.cols.len - 1 { p.canvas.top } else { math.max(0, p.cols[column].cursor - rows + 1) }
}

fn (p &Pane) paint_columns(mut s vtk.Screen, r vtk.Rect, t vtk.Theme, drag Drag) {
	if p.cols.len == 0 { return }
	first, cw := p.column_layout()
	has_focus := focused(p.canvas, p)
	arrow := if p.descending { '▾' } else { '▴' }
	rows := p.entry_grid().rows
	for i := first; i < p.cols.len; i++ {
		col := p.cols[i]
		entries := p.column_entries(i)
		last := i == p.cols.len - 1
		area := column_area(r, i - first, cw, last)
		x, w := area.x, area.w
		if w < 4 { continue }
		cursor := if last { p.cursor } else { col.cursor }
		top := p.column_top(i, rows)
		s.fill(vtk.Rect{x, r.y, w, 1}, ` `, t.accent, t.bg)
		s.text(x, r.y, clip_text(' ${os.base(col.path)} ' + arrow, w, ellipsis(s)), t.accent,
			t.bg, vtk.bold)
		for row in 0 .. rows {
			index := top + row
			if index >= entries.len { break }
			e := entries[index]
			y := r.y + 1 + row
			sel := if last { e.path in p.selected } else { index == col.cursor }
			drop := drag.active && drag.target == p.id && drag.target_col == i && drag.target_row == index
			fg := if sel || drop {
				if has_focus || drop { t.focus_fg } else { t.sel_fg }
			} else if e.dir {
				t.accent
			} else {
				t.fg
			}
			bg := if drop {
				t.sel_bg
			} else if sel && !last {
				t.sel_bg
			} else if sel {
				if has_focus { t.focus_bg } else { t.sel_bg }
			} else {
				t.bg
			}
			attr := if e.dir { vtk.bold } else { 0 }
			s.fill(vtk.Rect{x, y, w, 1}, ` `, fg, bg)
			kind := entry_kind(&e)
			entry_icon(p.shared.app, &e, false, p.shared.panes).draw(mut s, x, y, if sel || drop { fg } else { entry_color(&e, kind, t) }, bg, 0)
			if index == cursor { s.text(x + 1, y, '▸', fg, bg, 0) }
			s.text(x + 2, y, clip_text(e.name, w - 3, ellipsis(s)), fg, bg, attr)
		}
		if !last {
			s.fill(vtk.Rect{x + w, r.y, 1, r.h}, `│`, t.dim, t.bg)
		}
	}
}

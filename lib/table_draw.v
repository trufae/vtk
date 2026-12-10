module vtk

import math { max, min }

fn (c &Ctl) table_gutter() int {
	return if c.table.row_numbers || c.table.reorderable_rows { max(3, max(0, c.row_count).str().len + 2) } else { 0 }
}

pub fn (c &Ctl) table_column_width(column int) int {
	if column < 0 || column >= c.kids.len { return 0 }
	options := c.table_options(column)
	width := options.width
	actual := if width > 0 { width } else { (c.w - int(c.scrollbar) - c.table_gutter()) / max(1, c.kids.len) }
	return clamp(actual, max(1, options.min_width), if options.max_width > 0 { max(options.min_width, options.max_width) } else { 10000 })
}

pub fn (c &Ctl) table_column_rect(column int) Rect {
	if column < 0 || column >= c.kids.len { return Rect{} }
	mut x := c.x + c.table_gutter() - c.left
	for view in 0 .. c.kids.len {
		col := c.table_column_at(view)
		width := c.table_column_width(col)
		if col == column { return Rect{x, c.y, width, c.h} }
		x += width
	}
	return Rect{}
}

fn (c &Ctl) table_frozen_height() int {
	return clamp(c.table.frozen_rows, 0, min(c.table_view_row_count(), max(0, c.h - 2)))
}

fn (c &Ctl) table_row_at_offset(offset int) int {
	return if offset < c.table_frozen_height() { offset } else { c.top + offset }
}

pub fn (c &Ctl) table_cell_rect(row int, column int) Rect {
	r := c.table_column_rect(column)
	view := c.table_view_row(row)
	frozen := c.table_frozen_height()
	mut offset := view
	if view >= frozen {
		offset -= c.top
		if frozen > 0 && offset < frozen { return Rect{} }
	}
	return if r.w > 0 && view >= 0 { Rect{r.x, c.y + 1 + offset, r.w, 1} } else { Rect{} }
}

// table_cell_at returns source row and column indexes for a visible body cell.
pub fn (c &Ctl) table_cell_at(x int, y int) ?(int, int) {
	if c.kind != .table || y <= c.y || y >= c.y + c.h { return none }
	column := c.table_hit_column(x)
	if column < 0 { return none }
	view_row := c.table_row_at_offset(y - c.y - 1)
	row := c.table_row_at(view_row)
	if row < 0 { return none }
	return row, column
}

fn (c &Ctl) table_hit_column(x int) int {
	if x < c.x + c.table_gutter() || x >= c.x + c.w - int(c.scrollbar) { return -1 }
	for view in 0 .. c.kids.len {
		column := c.table_column_at(view)
		r := c.table_column_rect(column)
		if x >= r.x && x < r.x + r.w { return column }
	}
	return -1
}

fn (mut c Ctl) table_scroll_horizontal(delta int) {
	mut total := 0
	for column in 0 .. c.kids.len { total += c.table_column_width(column) }
	limit := max(0, total - max(1, c.w - int(c.scrollbar) - c.table_gutter()))
	c.left = int(math.clip(i64(c.left) + i64(delta), 0, i64(limit)))
	c.table.left_hold = true
	c.invalidate()
}

fn (mut app App) draw_table(mut c Ctl, fg int, bg int) {
	padding_clip := app.screen.set_clip(c.rect())
	defer { app.screen.restore_clip(padding_clip) }
	c.table_sync()
	if c.kids.len == 0 { return }
	frozen := c.table_frozen_height()
	rows := c.table_view_row_count()
	active_row := c.table_view_row(c.value)
	if active_row >= frozen { c.scroll_into_view(active_row - frozen, c.h - 1 - frozen) }
	c.top = clamp(c.top, 0, rows - max(1, c.h - 1))
	if !c.table.left_hold && c.table.selection in [.cells, .columns] && (!same_ctl(app.drag, c) || c.table.drag == .range) {
		r := c.table_column_rect(c.table.column)
		left, right := c.x + c.table_gutter(), c.x + c.w - int(c.scrollbar)
		if r.w > right - left { c.left = max(0, c.left + r.x - left) }
		else if r.x < left { c.left = max(0, c.left - (left - r.x)) }
		else if r.x + r.w > right { c.left += r.x + r.w - right }
	}
	range := c.table_selection()
	active := same_ctl(app.focus, c) && !c.disabled
	t := app.theme
	line_color := if c.table.accent_headers { color_blend(color_as_rgb(bg), color_as_rgb(fg), 1, 4) } else { t.dim }
	selected_fg, selected_bg := if active { t.focus_fg } else { t.sel_fg }, if active { t.focus_bg } else { t.sel_bg }
	app.fill_ctl(c, fg, bg)
	first := max(0, max(app.screen.paint_y, app.screen.clip.y) - c.y - 1)
	last := min(c.h - 1, min(app.screen.paint_end, app.screen.clip.y + app.screen.clip.h) - c.y - 1)
	for offset in first .. last {
		y := c.table_row_at_offset(offset)
		if y >= rows { break }
		if c.table.selection == .rows && range.x >= 0 && y >= range.y && y <= range.y2 {
			app.screen.fill(Rect{c.x, c.y + offset + 1, c.w, 1}, ` `, selected_fg, selected_bg)
		}
	}
	body := Rect{c.x + c.table_gutter(), c.y, max(0, c.w - int(c.scrollbar) - c.table_gutter()), c.h}
	clip := app.screen.set_clip(body)
	mut left := body.x - c.left
	right := app.screen.clip.x + app.screen.clip.w
	for x in 0 .. c.kids.len {
		if left >= right { break }
		column := c.table_column_at(x)
		width := c.table_column_width(column)
		r := Rect{left, c.y, width, c.h}
		left += width
		if left <= app.screen.clip.x { continue }
		if app.screen.paints(Rect{r.x, c.y, r.w, 1})
			&& !(same_ctl(app.drag, c) && c.table.drag == .header && c.table.drag_moved && c.table.reorderable_columns && c.table.drag_id == column) {
			app.draw_table_header(c, column, r.x, fg, bg)
		}
		for offset in first .. last {
			y := c.table_row_at_offset(offset)
			if y >= rows { break }
			row := c.table_row_at(y)
			style := c.table_cell_style(row, column)
			selected := range.x >= 0 && x >= range.x && x <= range.x2 && y >= range.y && y <= range.y2
			cell_fg := if selected { selected_fg } else if c.disabled { t.dim } else if style.fg >= 0 { style.fg } else { fg }
			cy := c.y + offset + 1
			cell_rect := Rect{r.x, cy, r.w, 1}
			base := if selected { selected_bg } else if style.bg >= 0 { style.bg } else { bg }
			cell_bg := hover_background(base, cell_fg, app.hovers(c, cell_rect))
			app.screen.fill(cell_rect, ` `, cell_fg, cell_bg)
			content_width := max(0, r.w - 1)
			marker_width := min(content_width, text_width(style.marker))
			cell_clip := app.screen.set_clip(Rect{r.x, cy, content_width, 1})
			attr := style.attr | if selected && c.table.selection == .cells && row == c.value && column == c.table.column { bold | underline } else { 0 }
			app.screen.aligned_text(r.x, cy, content_width - marker_width, c.table_cell(row, column).replace('\n', ' ').replace('\r', ''), style.align or { c.table_options(column).align }, cell_fg, cell_bg, attr)
			if marker_width > 0 {
				app.screen.aligned_text(r.x + content_width - marker_width, cy, marker_width, style.marker, .right, cell_fg, cell_bg, bold)
			}
			app.screen.restore_clip(cell_clip)
			if c.table.grid_lines { app.screen.put(r.x + r.w - 1, cy, `│`, line_color, cell_bg, 0) }
		}
	}
	if same_ctl(app.drag, c) && c.table.drag == .header && c.table.drag_moved && c.table.reorderable_columns {
		column := c.table.drag_id
		if column >= 0 && column < c.kids.len {
			x := clamp(app.drag_start.x + app.mouse_x - app.drag_x, body.x, max(body.x, body.x + body.w - c.table_column_width(column)))
			app.draw_table_header(c, column, x, t.focus_fg, t.focus_bg)
		}
	}
	app.screen.restore_clip(clip)
	if mut draft := c.table.draft {
		r := c.table_cell_rect(c.table.draft_row, c.table.draft_column)
		x := max(body.x, r.x)
		width := min(body.x + body.w, r.x + r.w - 1) - x
		if width > 0 && r.y > c.y && r.y < c.y + c.h {
			draft.layout(Rect{x, r.y, width, 1})
			draft.disabled = c.disabled
			app.draw_editor(mut draft, focus_owner: &c)
		}
	}
	if c.table_gutter() > 0 {
		app.screen.fill(Rect{c.x, c.y, c.table_gutter(), c.h}, ` `, t.dim, bg)
		for offset in first .. last {
			y := c.table_row_at_offset(offset)
			if y >= rows { break }
			marked := c.table.accent_headers && range.y >= 0 && y >= range.y && y <= range.y2
			row_bg := if marked { t.sel_bg } else { bg }
			row_fg := if marked { t.sel_fg } else { t.dim }
			app.screen.aligned_text(c.x, c.y + offset + 1, c.table_gutter() - 1, (c.table_row_at(y) + 1).str(), .right, row_fg, row_bg, if marked { bold } else { 0 })
		}
	}
	app.draw_scrollbar(c, rows - frozen, max(1, c.h - 1 - frozen), 1 + frozen)
}

fn (mut app App) draw_table_header(c &Ctl, column int, x int, fg int, background int) {
	width := c.table_column_width(column)
	rect := Rect{x, c.y, width, 1}
	range := c.table_selection()
	view_column := c.table_view_column(column)
	t := app.theme
	selected := c.table.accent_headers && range.x >= 0 && view_column >= range.x && view_column <= range.x2
	text_color := if selected { t.sel_fg } else { fg }
	bg := hover_background(if selected { t.sel_bg } else { background }, text_color, app.hovers(c, rect))
	marked := c.table.sort_column == column && c.table.sort_direction != .none
	text := c.kids[column].text() + if marked {
		if c.table.sort_direction == .ascending { ' ▲' } else { ' ▼' }
	} else { '' }
	app.screen.fill(rect, ` `, text_color, bg)
	clip := app.screen.set_clip(Rect{x, c.y, max(0, width - 1), 1})
	app.screen.aligned_text(x, c.y, max(0, width - 1), text, c.table_options(column).align, text_color, bg, bold | underline)
	app.screen.restore_clip(clip)
	if c.table.grid_lines { app.screen.put(x + width - 1, c.y, `│`, app.theme.dim, bg, 0) }
}

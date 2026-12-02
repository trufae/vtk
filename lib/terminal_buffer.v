module vtk

import math { max, min }
import time

const terminal_scrollback_lines = 2000
const default_terminal_wheel_lines = 1
const terminal_wheel_burst = u64(10 * time.millisecond)

struct TerminalCursor {
	x int
	y int
	fg int = white
	bg int
	attr int
	wrap_pending bool
}

fn (t &Terminal) current_cursor() TerminalCursor {
	return TerminalCursor{min(t.cx, t.cols - 1), t.cy, t.fg, t.bg, t.attr, t.cx == t.cols}
}

fn (mut t Terminal) restore_cursor(cursor TerminalCursor) {
	t.cx, t.cy = clamp(cursor.x, 0, t.cols - 1), clamp(cursor.y, 0, t.rows - 1)
	if cursor.wrap_pending && t.cx == t.cols - 1 { t.cx++ }
	t.fg, t.bg, t.attr = cursor.fg, cursor.bg, cursor.attr
}

fn (mut t Terminal) switch_screen(mode int, alternate bool) {
	if alternate == t.alternate { return }
	if alternate && mode == 1049 { t.normal_cursor = t.current_cursor() }
	if !alternate && mode == 1047 { t.blank_cells(0, t.cells.len) }
	if t.other_cells.len == 0 { t.other_cells = []Cell{len: t.cells.len} }
	t.cells, t.other_cells = t.other_cells, t.cells
	t.saved_cursor, t.other_saved_cursor = t.other_saved_cursor, t.saved_cursor
	t.alternate = alternate
	t.view_offset = 0
	if alternate && mode == 1049 {
		t.cx, t.cy = 0, 0
		t.blank_cells(0, t.cells.len)
	}
	if !alternate {
		if cursor := t.normal_cursor {
			if mode == 1049 { t.restore_cursor(cursor) }
		}
		t.normal_cursor = none
	}
	t.damage_rows(0, t.rows)
}

fn (mut t Terminal) blank_cells(from int, to int) {
	blank := t.blank()
	for i in from .. to { t.cells[i] = blank }
}

fn resized_terminal_grid(cells []Cell, cols int, rows int, w int, h int, start int) []Cell {
	mut resized := []Cell{len: w * h}
	width := min(cols, w)
	for y in 0 .. min(h, rows - start) {
		src, dst := (y + start) * cols, y * w
		unsafe { vmemcpy(&resized[dst], &cells[src], width * int(sizeof(Cell))) }
		if w < cols && cells[src + w].continuation {
			resized[dst + w - 1].glyph = ' '
		}
	}
	return resized
}

fn (mut t Terminal) save_rows(cells []Cell, count int) {
	if t.alternate || count == 0 || t.history_limit == 0 { return }
	t.store_history(cells, count)
	if t.view_offset > 0 {
		t.view_damaged = t.view_damaged || t.view_offset + count > t.history.len
		t.view_offset = min(t.history.len, t.view_offset + count)
	}
}

fn (mut t Terminal) store_history(cells []Cell, count int) {
	if t.history_limit == 0 { return }
	for y in max(0, count - t.history_limit) .. count {
		start := y * t.cols
		row := cells[start..start + t.cols]
		if t.history.len < t.history_limit {
			t.history << row.clone()
			continue
		}
		// Once full, reuse the oldest row at the current width.
		if t.history[t.history_head].len == t.cols {
			unsafe { vmemcpy(&t.history[t.history_head][0], &row[0], row.len * int(sizeof(Cell))) }
		} else {
			t.history[t.history_head] = row.clone()
		}
		t.history_head = (t.history_head + 1) % t.history_limit
	}
}

fn (mut t Terminal) clear_history() {
	t.history = []
	t.history_head, t.view_offset = 0, 0
	t.damage_rows(0, t.rows)
}

fn (t &Terminal) history_size() int {
	return if t.alternate { 0 } else { t.history.len }
}

fn (t &Terminal) view_row(y int) []Cell {
	live_y := y - t.view_offset
	if live_y >= 0 { return unsafe { t.cells[live_y * t.cols..(live_y + 1) * t.cols] } }
	return t.history[(t.history_head + t.history.len + live_y) % t.history.len]
}

// Hosts can emit several identical reports for a single wheel step, including
// across adjacent reads. Measure each burst from its first report so sustained
// scrolling keeps advancing. Synthetic events have no arrival timestamp.
fn (mut t Terminal) repeats_wheel(e Event) bool {
	if e.wheel_at == 0 { return false }
	last := t.last_wheel
	if last.wheel_at > 0 && e.wheel_at >= last.wheel_at && e.wheel_at - last.wheel_at < terminal_wheel_burst
		&& e.button == last.button && e.x == last.x && e.y == last.y
		&& e.shift == last.shift && e.alt == last.alt && e.ctrl == last.ctrl {
		return true
	}
	t.last_wheel = e
	return false
}

// terminal_rect reserves the scrollbar column outside the PTY's grid.
fn (c &Ctl) terminal_rect() Rect {
	return Rect{c.x, c.y, max(0, c.w - int(c.scrollbar)), c.h}
}

fn (mut c Ctl) terminal_live() {
	if mut t := c.term {
		if t.view_offset == 0 { return }
		t.view_offset = 0
		c.invalidate_paint()
	}
}

fn (mut c Ctl) terminal_key(e Event) {
	mut term := c.term or { return }
	if e.shift && !e.ctrl && !e.alt && !term.alternate && term.history_limit > 0 {
		delta := match e.key {
			int(Key.page_up) { -max(1, c.h - 1) }
			int(Key.page_down) { max(1, c.h - 1) }
			int(Key.home) { -term.history_size() }
			int(Key.end) { term.history_size() }
			else { 0 }
		}
		if e.key in [int(Key.page_up), int(Key.page_down), int(Key.home), int(Key.end)] {
			c.scroll_rows(delta, term.history_size() + c.h, c.h)
			return
		}
	}
	c.terminal_live()
	term.key(e)
}

fn (mut c Ctl) terminal_paste(text string) {
	mut term := c.term or { return }
	c.terminal_live()
	term.write(if term.bracketed_paste { '\x1b[200~' + text + '\x1b[201~' } else { text })
}

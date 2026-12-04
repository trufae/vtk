module render

const min_scroll_rows = 3

struct ScrolledRows {
	first   int
	end     int
	exposed int = -1
}

// A full-width vertical scroll can be reproduced with VT margins. Require
// several changed rows and exact copies of every moved cell. The exposed row
// is transmitted in full, independent of the terminal's erase color.
fn (mut p Ansi) scroll(frame &Frame) ?ScrolledRows {
	width := frame.width
	if frame.end - frame.first <= min_scroll_rows || width < 16 || !p.has_scroll_damage(frame) {
		return none
	}
	mut best, mut top, mut bottom, mut direction := 0, 0, 0, 0
	for shift in [-1, 1]! {
		first, end := frame.first + int(shift < 0), frame.end - int(shift > 0)
		offset := shift * width
		mut start, mut changed := first, 0
		for y in first .. end {
			row := y * width
			if frame.damage[y].end == 0 || !cells_match(frame.cells, p.front, row, row + offset, width) {
				start, changed = y + 1, 0
				continue
			}
			if !cells_match(frame.cells, p.front, row, row, width) { changed++ }
			if changed >= min_scroll_rows && changed > best {
				a, b := start - int(shift < 0), y + int(shift > 0)
				if frame.damage[a].end == 0 || frame.damage[b].end == 0 { continue }
				best, top, bottom, direction = changed, a, b, shift
			}
		}
	}
	if best == 0 { return none }
	p.write_csi_pair(top + 1, bottom + 1, `r`)
	p.out.write_string(if direction > 0 { '\x1b[S' } else { '\x1b[T' })
	p.out.write_string('\x1b[r')
	first, end := top + int(direction < 0), bottom + int(direction < 0)
	start_cell, end_cell := first * width, end * width
	// The moved rows already match the frame.
	copy(mut p.front[start_cell..end_cell], frame.cells[start_cell..end_cell])
	return ScrolledRows{first, end, if direction > 0 { bottom } else { top }}
}

// Damage tracks paint operations, including paints that leave cells unchanged.
fn (p &Ansi) has_scroll_damage(frame &Frame) bool {
	mut changed := 0
	for y in frame.first .. frame.end {
		span := frame.damage[y]
		start := y * frame.width + span.start
		if !cells_match(frame.cells, p.front, start, start, span.end - span.start) {
			changed++
			if changed == min_scroll_rows { return true }
		}
	}
	return false
}

fn cells_match(cells []Cell, front []Cell, start int, source int, count int) bool {
	for x in 0 .. count {
		if cells[start + x] != front[source + x] { return false }
	}
	return true
}

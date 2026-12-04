module vtk

import encoding.utf8

struct TreeLine {
	row       TreeRow
	text      string
	continued bool
}

struct TreeLayout {
	rows  []TreeRow
	lines []TreeLine
}

fn (c &Ctl) tree_layout() TreeLayout {
	rows := c.tree_rows()
	if !c.wrap { return TreeLayout{rows: rows} }
	ascii := if app := c.root().app { app.screen.ascii } else { false }
	mut lines := []TreeLine{cap: rows.len}
	for row in rows {
		width := c.w - row.text_indent() - int(c.scrollbar)
		append_tree_lines(mut lines, row, width, ascii)
	}
	return TreeLayout{rows: rows, lines: lines}
}

fn (layout &TreeLayout) height() int {
	return if layout.lines.len == 0 { layout.rows.len } else { layout.lines.len }
}

fn (layout &TreeLayout) line(at int) TreeLine {
	if layout.lines.len > 0 { return layout.lines[at] }
	row := layout.rows[at]
	return TreeLine{row: row, text: row.node.caption}
}

fn (row TreeRow) text_indent() int { return row.depth * 2 + 2 }

fn (mut s Screen) tree_branches(x int, y int, line TreeLine, fg int, bg int) {
	mut node := line.row.node
	for depth := line.row.depth - 1; depth >= 0; depth-- {
		parent := node.parent or { break }
		mut more := false
		for i := parent.kids.len - 1; i >= 0; i-- {
			sibling := parent.kids[i]
			if sibling.hidden { continue }
			more = sibling != node
			break
		}
		col := x + depth * 2
		if depth == line.row.depth - 1 && !line.continued {
			branch := if s.ascii {
				if more { `|` } else { `\`` }
			} else {
				if more { `├` } else { `└` }
			}
			s.put(col, y, branch, fg, bg, 0)
			s.put(col + 1, y, `─`, fg, bg, 0)
		} else if more {
			s.put(col, y, `│`, fg, bg, 0)
		}
		node = parent
	}
}

fn (c &Ctl) tree_line_at(y int) ?TreeLine {
	layout := c.tree_layout()
	at := c.top + y - c.y
	if at < 0 || at >= layout.height() { return none }
	return layout.line(at)
}

fn append_tree_lines(mut lines []TreeLine, row TreeRow, width int, ascii bool) {
	first_line := first_screen_line(row.node.caption)
	if width <= 0 || first_line.len <= width {
		lines << TreeLine{row: row, text: first_line}
		return
	}
	plain := is_ascii(first_line)
	// Match Screen.text's replacement of invalid UTF-8 before taking slices.
	text := if plain || utf8.validate_str(first_line) { first_line } else { first_line.runes().string() }
	clusters := if plain { []string{} } else { text.graphemes() }
	count := if plain { text.len } else { clusters.len }
	mut start, mut at, mut col := 0, 0, 0
	for i in 0 .. count {
		size, cells := if plain {
			1, if ascii { 1 } else { rune_width(rune(text[at])) }
		} else {
			cluster := clusters[i]
			cluster.len, if ascii { cluster.len_utf8() } else { grapheme_width(cluster) }
		}
		if col > 0 && cells > 0 && col + cells > width {
			lines << TreeLine{row, text.substr_unsafe(start, at), start > 0}
			start = at
			col = 0
		}
		col += cells
		at += size
	}
	lines << TreeLine{row, text.substr_unsafe(start, at), start > 0}
}

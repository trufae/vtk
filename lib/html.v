module vtk

import strings

// html_rows returns a styled HTML fragment of the screen's current cells.
// Place it in a monospace container. Each column is 1ch wide and each row is 2ch tall.
pub fn (s &Screen) html_rows() string {
	mut html := strings.new_builder(s.cells.len * 2)
	for y in 0 .. s.height {
		html.write_string('<div style="white-space:pre;height:2ch;line-height:2ch">')
		row := s.cells[y * s.width..(y + 1) * s.width]
		mut start := 0
		for start < row.len {
			style := row[start]
			mut end := start + 1
			for end < row.len && row[end].fg == style.fg && row[end].bg == style.bg
				&& row[end].attr == style.attr {
				end++
			}
			fg, bg := if style.attr & reverse != 0 {
				style.bg, style.fg
			} else {
				style.fg, style.bg
			}
			html.write_string('<span style="display:inline-block;vertical-align:top;overflow:hidden;width:${end - start}ch;color:#${color_as_rgb(fg):06x};background:#${color_as_rgb(bg):06x}')
			if style.attr & bold != 0 { html.write_string(';font-weight:bold') }
			if style.attr & italic != 0 { html.write_string(';font-style:italic') }
			if style.attr & (underline | strikethrough) != 0 {
				html.write_string(';text-decoration:')
				if style.attr & underline != 0 { html.write_string('underline ') }
				if style.attr & strikethrough != 0 { html.write_string('line-through') }
			}
			html.write_string('">')
			for cell in row[start..end] {
				if cell.continuation { continue }
				for i in 0 .. cell.glyph.len {
					match cell.glyph[i] {
						`&` { html.write_string('&amp;') }
						`<` { html.write_string('&lt;') }
						`>` { html.write_string('&gt;') }
						else { html.write_u8(cell.glyph[i]) }
					}
				}
			}
			html.write_string('</span>')
			start = end
		}
		html.write_string('</div>\n')
	}
	return html.str()
}

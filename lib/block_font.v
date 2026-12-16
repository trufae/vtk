module vtk

import math

pub enum BlockFont {
	classic
	pixel
	arcade
}

@[params]
pub struct BlockTextOptions {
pub:
	font       BlockFont
	fixed_size bool // Wrap at the selected font and width instead of shrinking to one line.
}

const block_quadrants = [' ', '▘', '▝', '▀', '▖', '▌', '▞', '▛', '▗', '▚', '▐',
	'▜', '▄', '▙', '▟', '█']!

fn block_index(r rune) int {
	ch := match r {
		`“`, `”` { `"` }
		`‘`, `’` { rune(0x27) }
		`–`, `—` { `-` }
		else { r }
	}
	return if ch >= ` ` && ch <= `~` { int(ch - ` `) } else { -1 }
}

fn (bitmap &BlockGlyph) row(font BlockFont, y int) int {
	return match font {
		.classic { bitmap.classic[y] }
		.pixel { bitmap.pixel[y] }
		.arcade { bitmap.arcade[y] }
	}
}

struct BlockFace {
	font   BlockFont
	pixels int // Includes a blank column between letters.
	rows   int
}

const block_faces = [BlockFace{.classic, 4, 3}, BlockFace{.pixel, 6, 4}, BlockFace{.arcade, 8, 5}]!

fn (font BlockFont) fit(area Rect, count int) ?BlockFace {
	for i := int(font); i >= 0; i-- {
		face := block_faces[i]
		if face.rows <= area.h && face.pixels / 2 * count <= area.w {
			return face
		}
	}
	return none
}

// markdown_block_text centers inline Markdown and returns the rows drawn.
// By default, narrow views pack two pixel columns per cell, then try smaller
// fonts. Fixed-size text wraps and clips at the bottom of the area.
// Returns zero without drawing for missing glyphs or if no auto-fit face fits.
pub fn (mut s Screen) markdown_block_text(area Rect, text string, fg int, bg int, compact bool, options BlockTextOptions) int {
	if s.ascii || area.w <= 0 || area.h <= 0 { return 0 }
	glyphs := inline_markdown(text, 0, 0)
	if glyphs.len == 0 || glyphs.any(it.text != '' || block_index(it.r) < 0) { return 0 }
	face := if options.fixed_size {
		block_faces[int(options.font)]
	} else {
		options.font.fit(area, glyphs.len) or { return 0 }
	}

	narrow := compact || (!options.fixed_size && face.pixels * glyphs.len - 1 > area.w)
	pixels_per_cell := if narrow { 2 } else { 1 }
	stride := face.pixels / pixels_per_cell
	gap := if narrow { 0 } else { 1 }
	limit := math.max(1, (area.w + gap) / stride)
	clip := s.set_clip(area)
	defer { s.restore_clip(clip) }
	mut start, mut rows := 0, 0
	for start < glyphs.len && rows < area.h {
		next := if glyphs.len - start <= limit {
			glyphs.len
		} else {
			text_wrap_end(glyphs, start, 0, limit, 4, .word)
		}
		mut end := next
		for next < glyphs.len && end > start && glyphs[end - 1].r == ` ` { end-- }
		width := stride * (end - start) - gap
		x := area.x + math.max(0, (area.w - width) / 2)
		s.draw_block_line(x, area.y + rows, glyphs[start..end], face, pixels_per_cell, fg, bg)
		start = next
		rows += face.rows
	}
	return math.min(rows, area.h)
}

fn (mut s Screen) draw_block_line(x int, y int, glyphs []Glyph, face BlockFace, pixels_per_cell int, fg int, bg int) {
	stride := face.pixels / pixels_per_cell
	for i, glyph in glyphs {
		bitmap := &block_glyphs[block_index(glyph.r)]
		color := glyph.color or { fg }
		for row in 0 .. face.rows {
			top := bitmap.row(face.font, row * 2) << 1
			bottom := bitmap.row(face.font, row * 2 + 1) << 1
			for col in 0 .. stride {
				shift := face.pixels - (col + 1) * pixels_per_cell
				mask := if pixels_per_cell == 2 {
					// The right bitmap pixel is the low bit. Quadrants order left first.
					(top >> (shift + 1) & 1) | (top >> shift & 1) << 1 |
						(bottom >> (shift + 1) & 1) << 2 | (bottom >> shift & 1) << 3
				} else {
					(top >> shift & 1) * 3 | (bottom >> shift & 1) * 12
				}
				if mask != 0 {
					s.put_grapheme(x + i * stride + col, y + row, block_quadrants[mask],
						1, color, bg, 0)
				}
			}
		}
	}
}

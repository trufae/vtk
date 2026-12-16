module vtk

pub enum BlockFont {
	classic
	pixel
	arcade
}

@[params]
pub struct BlockTextOptions {
pub:
	font BlockFont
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

// markdown_block_text centers one line of inline Markdown and returns the
// rows drawn, or zero without drawing if no face fits or a glyph is missing.
// Compact text packs two pixel columns into each cell. Narrow views use it
// automatically, then try smaller fonts if necessary.
pub fn (mut s Screen) markdown_block_text(area Rect, text string, fg int, bg int, compact bool, options BlockTextOptions) int {
	if s.ascii || area.h < 3 { return 0 }
	glyphs := inline_markdown(text, 0, 0)
	if glyphs.len == 0 { return 0 }
	face := options.font.fit(area, glyphs.len) or { return 0 }
	if glyphs.any(it.text != '' || block_index(it.r) < 0) { return 0 }

	pixels_per_cell := if compact || face.pixels * glyphs.len - 1 > area.w { 2 } else { 1 }
	stride := face.pixels / pixels_per_cell
	width := stride * glyphs.len - if pixels_per_cell == 1 { 1 } else { 0 }
	clip := s.set_clip(area)
	defer { s.restore_clip(clip) }
	start_x := area.x + (area.w - width) / 2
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
					s.put_grapheme(start_x + i * stride + col, area.y + row, block_quadrants[mask],
						1, color, bg, 0)
				}
			}
		}
	}
	return face.rows
}

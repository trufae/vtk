module vtk

// Each octal digit is one row of three pixels, from the top of the glyph
// to the descender row. Lowercase letters have their own shapes and height.
const block_upper = [
	u32(0o257550),
	0o656560,
	0o344430,
	0o655560,
	0o746470,
	0o746440, // A–F
	0o345530,
	0o557550,
	0o722270,
	0o311520,
	0o556550,
	0o444470, // G–L
	0o577550,
	0o577750,
	0o255520,
	0o656440,
	0o255521,
	0o656550, // M–R
	0o342160,
	0o722220,
	0o555570,
	0o555220,
	0o557750,
	0o552550, // S–X
	0o552220,
	0o712470, // Y–Z
]!

const block_lower = [
	u32(0o031750),
	0o446560,
	0o034430,
	0o113530,
	0o027430,
	0o126220, // a–f
	0o035316,
	0o446550,
	0o202220,
	0o101152,
	0o445650,
	0o622230, // g–l
	0o077550,
	0o065550,
	0o025520,
	0o065664,
	0o035331,
	0o056440, // m–r
	0o034260,
	0o262230,
	0o055530,
	0o055220,
	0o055770,
	0o052550, // s–x
	0o055316,
	0o071270, // y–z
]!

const block_digits = [
	u32(0o257520),
	0o262270,
	0o612470,
	0o612160,
	0o557110,
	0o746160,
	0o346560,
	0o712440,
	0o252520,
	0o353160,
]!

const block_quadrants = [' ', '▘', '▝', '▀', '▖', '▌', '▞', '▛', '▗', '▚', '▐',
	'▜', '▄', '▙', '▟', '█']!

fn block_bitmap(r rune) ?u32 {
	if r >= `A` && r <= `Z` { return block_upper[int(r - `A`)] }
	if r >= `a` && r <= `z` { return block_lower[int(r - `a`)] }
	if r >= `0` && r <= `9` { return block_digits[int(r - `0`)] }
	return match r {
		` ` { u32(0) }
		`!` { 0o222020 }
		`"`, `“`, `”` { 0o550000 }
		`#` { 0o575750 }
		`$` { 0o376172 }
		`%` { 0o512450 }
		`&` { 0o242530 }
		0x27, `‘`, `’` { 0o240000 }
		`(` { 0o244420 }
		`)` { 0o211120 }
		`*` { 0o052500 }
		`+` { 0o027200 }
		`,` { 0o000024 }
		`-`, `–`, `—` { 0o007000 }
		`.` { 0o000020 }
		`/` { 0o112440 }
		`:` { 0o020200 }
		`;` { 0o020240 }
		`<` { 0o124210 }
		`=` { 0o070700 }
		`>` { 0o421240 }
		`?` { 0o612020 }
		`@` { 0o275430 }
		`[` { 0o644460 }
		0x5c { 0o442110 }
		`]` { 0o311130 }
		`^` { 0o250000 }
		`_` { 0o000070 }
		0x60 { 0o420000 }
		`{` { 0o324230 }
		`|` { 0o222220 }
		`}` { 0o621260 }
		`~` { 0o035600 }
		else { return none }
	}
}

// markdown_block_text centers one line of inline Markdown in a built-in font
// and returns the rows drawn. It returns zero if the text cannot be drawn in
// the available space. Compact glyphs pack two pixel columns into each cell
// and are used automatically when the wider glyphs do not fit.
pub fn (mut s Screen) markdown_block_text(area Rect, text string, fg int, bg int, compact bool) int {
	if s.ascii || area.h < 3 { return 0 }
	glyphs := inline_markdown(text, 0, 0)
	if glyphs.len == 0 { return 0 }
	pixels_per_cell := if compact || 4 * glyphs.len - 1 > area.w { 2 } else { 1 }
	stride := 4 / pixels_per_cell
	width := stride * glyphs.len - if pixels_per_cell == 1 { 1 } else { 0 }
	if width > area.w { return 0 }

	mut bitmaps := []u32{cap: glyphs.len}
	for glyph in glyphs {
		if glyph.text != '' { return 0 }
		bitmaps << (block_bitmap(glyph.r) or { return 0 })
	}
	clip := s.set_clip(area)
	defer { s.restore_clip(clip) }
	start_x := area.x + (area.w - width) / 2
	for i, bitmap in bitmaps {
		color := glyphs[i].color or { fg }
		for row in 0 .. 3 {
			// Shift the three pixels left to add one blank column of spacing.
			top := int((bitmap >> (15 - row * 6)) & 7) << 1
			bottom := int((bitmap >> (12 - row * 6)) & 7) << 1
			for col in 0 .. stride {
				shift := 4 - (col + 1) * pixels_per_cell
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
	return 3
}

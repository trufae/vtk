module vtk

import math { max, min }
import vit

pub type ImageMode = vit.Mode
pub type ImageColorDepth = vit.ColorDepth

pub enum ImageFit {
	contain
	stretch
}

@[params]
pub struct ImageDrawOptions {
pub:
	mode        vit.Mode
	color_depth vit.ColorDepth
	fit         ImageFit
	fg          int = bright_white // Foreground for monochrome glyphs.
	bg          int = black        // Background for foreground-only glyphs and alpha.
}

// fit_bounds returns the terminal cells occupied by a contained image.
pub fn (img &RasterImage) fit_bounds(area Rect) Rect {
	src_w, src_h := img.size()
	return area.fit_image(src_w, src_h)
}

// fit_image computes the contained cell rectangle from source pixel dimensions.
pub fn (area Rect) fit_image(src_w int, src_h int) Rect {
	if src_w <= 0 || src_h <= 0 || area.w <= 0 || area.h <= 0 { return Rect{} }
	w, h := i64(area.w), i64(area.h)
	width := int(min(w, max(i64(1), h * 2 * src_w / src_h)))
	height := int(min(h, max(i64(1), w * src_h / (i64(src_w) * 2))))
	return Rect{area.x + (area.w - width) / 2, area.y + (area.h - height) / 2, width, height}
}

// draw_image samples a raster directly into the clipped screen in cell coordinates.
// A cell with only fully transparent samples is left untouched.
pub fn (mut s Screen) draw_image(area Rect, img &RasterImage, options ImageDrawOptions) {
	if !s.paints(area) { return }
	mode := if s.ascii { options.mode.ascii_fallback() } else { options.mode }
	target := if options.fit == .contain { img.fit_bounds(area) } else { area }
	visible := target.intersection(s.clip).intersection(Rect{0, s.paint_y, s.width, s.paint_end - s.paint_y})
	if visible.w == 0 || visible.h == 0 { return }
	view := img.grid(target.w, target.h, mode, sampling: .edge, matte: u32(color_as_rgb(options.bg))) or { return }
	for y in visible.y .. visible.y + visible.h {
		row := view.row(y - target.y) or { continue }
		for x in visible.x .. visible.x + visible.w {
			cell := row.cell(x - target.x) or { continue }
			s.put_grapheme(x, y, image_glyph(cell.glyph), 1, encode_image_color(cell.fg, options.fg, options.color_depth),
				encode_image_color(cell.bg, options.bg, options.color_depth), 0)
		}
	}
}

// Reuse the UTF-8 strings stored in screen cells across redraws.
const image_braille_glyphs = braille_glyphs()

fn braille_glyphs() [256]string {
	mut glyphs := [256]string{}
	for i in 0 .. glyphs.len {
		glyphs[i] = rune(0x2800 + i).str()
	}
	return glyphs
}

fn image_glyph(glyph rune) string {
	return match glyph {
		`▀` { '▀' }
		`▄` { '▄' }
		0x2800...0x28ff { image_braille_glyphs[int(glyph) - 0x2800] }
		else { display_rune(glyph) }
	}
}

fn encode_image_color(rgb ?u32, fallback int, depth ImageColorDepth) int {
	color := rgb or { return fallback }
	return if depth == .truecolor { 0x1000000 | int(color) } else { color_256(int(vit.ansi256_index(color))) }
}

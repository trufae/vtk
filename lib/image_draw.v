module vtk

import math { max, min }

pub enum ImageMode {
	blocks
	blocks_gray
	braille
	braille_foreground
	braille_mono
	ascii
	ascii_color
	ascii_background
}

pub enum ImageColorDepth {
	truecolor
	ansi256
}

pub enum ImageFit {
	contain
	stretch
}

@[params]
pub struct ImageDrawOptions {
pub:
	mode        ImageMode
	color_depth ImageColorDepth
	fit         ImageFit
	fg          int = bright_white // Foreground for monochrome glyphs.
	bg          int = black        // Background for foreground-only glyphs and alpha.
}

// cell_size returns the horizontal and vertical samples used per cell.
pub fn (mode ImageMode) cell_size() (int, int) {
	return match mode {
		.braille, .braille_foreground, .braille_mono { 2, 4 }
		else { 1, 2 }
	}
}

fn (mode ImageMode) ascii_fallback() ImageMode {
	return match mode {
		.blocks, .braille { .ascii_background }
		.braille_foreground { .ascii_color }
		.blocks_gray, .braille_mono { .ascii }
		else { mode }
	}
}

// fit_bounds returns the terminal cells occupied by a contained image.
pub fn (img &RasterImage) fit_bounds(area Rect) Rect {
	if img.width <= 0 || img.height <= 0 || area.w <= 0 || area.h <= 0 { return Rect{} }
	w, h := i64(area.w), i64(area.h)
	width := int(min(w, max(i64(1), h * 2 * img.width / img.height)))
	height := int(min(h, max(i64(1), w * img.height / (i64(img.width) * 2))))
	return Rect{area.x + (area.w - width) / 2, area.y + (area.h - height) / 2, width, height}
}

// draw_image samples a raster directly into the clipped screen in cell coordinates.
// A cell with only fully transparent samples is left untouched.
pub fn (mut s Screen) draw_image(area Rect, img &RasterImage, options ImageDrawOptions) {
	if img.width <= 0 || img.height <= 0 || !s.paints(area) { return }
	mode := if s.ascii { options.mode.ascii_fallback() } else { options.mode }
	target := if options.fit == .contain { img.fit_bounds(area) } else { area }
	visible := target.intersection(s.clip).intersection(Rect{0, s.paint_y, s.width, s.paint_end - s.paint_y})
	if visible.w == 0 || visible.h == 0 { return }
	cell_w, cell_h := mode.cell_size()
	width, height := i64(target.w) * cell_w, i64(target.h) * cell_h
	channels := if img.format == .rgba8 { 4 } else { 3 }
	bg := color_as_rgb(options.bg)
	matte := if mode in [.blocks, .blocks_gray, .braille] {
		[u8(bg >> 16), u8(bg >> 8), u8(bg)]!
	} else {
		[3]u8{}
	}
	for y in visible.y .. visible.y + visible.h {
		mut rows := [4]int{}
		row := i64(y - target.y) * cell_h
		for i in 0 .. cell_h {
			rows[i] = image_sample_index(row + i, img.height, height) * img.width * channels
		}
		for x in visible.x .. visible.x + visible.w {
			column := i64(x - target.x) * cell_w
			left := image_sample_index(column, img.width, width) * channels
			cell := if cell_w == 2 {
				right := image_sample_index(column + 1, img.width, width) * channels
				image_braille_cell(img, rows, left, right, channels, matte, mode)
			} else {
				top := img.sample_pixel(rows[0] + left, channels)
				bottom := img.sample_pixel(rows[1] + left, channels)
				image_pair_cell(top, bottom, matte, mode)
			}
			if pixel := cell {
				s.put_grapheme(x, y, pixel.glyph, 1, encode_image_color(pixel.fg, options.fg, options.color_depth),
					encode_image_color(pixel.bg, options.bg, options.color_depth), 0)
			}
		}
	}
}

struct ImageSample {
	rgb   [3]u8
	alpha int
}

fn (img &RasterImage) sample_pixel(at int, channels int) ImageSample {
	alpha := if channels == 4 { int(img.pixels[at + 3]) } else { 255 }
	return ImageSample{[img.pixels[at], img.pixels[at + 1], img.pixels[at + 2]]!, alpha}
}

fn (sample ImageSample) composite(matte [3]u8) [3]u8 {
	if sample.alpha == 0 { return matte }
	if sample.alpha == 255 { return sample.rgb }
	mut rgb := [3]u8{}
	for i in 0 .. 3 {
		rgb[i] = u8((int(sample.rgb[i]) * sample.alpha + int(matte[i]) * (255 - sample.alpha) + 127) / 255)
	}
	return rgb
}

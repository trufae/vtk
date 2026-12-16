// Cell rasterizers adapted from v3d/lib/v3d/stiv (MIT).
// Copyright (c) 2013-2026 pancake
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

module vtk

import math { max, min }

const image_braille_dots = [u8(1), 8, 2, 16, 4, 32, 64, 128]!
const image_braille_thresholds = [16, 144, 208, 80, 48, 176, 240, 112]!
const image_ascii_ramp = ' `.,-:+*%$#'
const image_braille_glyphs = braille_glyphs()

struct ImageCell {
	glyph string
	fg    ?[3]u8
	bg    ?[3]u8
}

fn braille_glyphs() [256]string {
	mut glyphs := [256]string{}
	for i in 0 .. glyphs.len {
		glyphs[i] = rune(0x2800 + i).str()
	}
	return glyphs
}

fn image_luma(rgb [3]u8) int {
	return (3 * int(rgb[0]) + 6 * int(rgb[1]) + int(rgb[2])) / 10
}

fn image_gray(rgb [3]u8) [3]u8 {
	level := u8(image_luma(rgb))
	return [level, level, level]!
}

fn image_pair_cell(top ImageSample, bottom ImageSample, matte [3]u8, mode ImageMode) ?ImageCell {
	alpha_sum := top.alpha + bottom.alpha
	if alpha_sum == 0 { return none }
	if mode in [.blocks, .blocks_gray] {
		top_rgb, bottom_rgb := top.composite(matte), bottom.composite(matte)
		fg := if mode == .blocks_gray { image_gray(top_rgb) } else { top_rgb }
		bg := if mode == .blocks_gray { image_gray(bottom_rgb) } else { bottom_rgb }
		if top.alpha == 0 { return ImageCell{ glyph: '▄', fg: bg } }
		if bottom.alpha == 0 { return ImageCell{ glyph: '▀', fg: fg } }
		return ImageCell{ glyph: if fg == bg { ' ' } else { '▀' }, fg: fg, bg: bg }
	}
	// Opacity reduces ASCII glyph density without darkening or washing out the ink.
	mut sum := 0
	mut color := [3]u8{}
	for i in 0 .. 3 {
		channel := int(top.rgb[i]) * top.alpha + int(bottom.rgb[i]) * bottom.alpha
		sum += channel
		color[i] = u8(channel / alpha_sum)
	}
	index := min(sum / (255 * 6 * (255 / image_ascii_ramp.len)), image_ascii_ramp.len - 1)
	return ImageCell{
		glyph: printable_ascii[image_ascii_ramp[index] - 32]
		fg:    if mode != .ascii { color } else { none }
		// Tint only fully opaque cells so the slide shows through transparent edges.
		bg:    if mode == .ascii_background && alpha_sum == 2 * 255 {
			[color[0] / 2, color[1] / 2, color[2] / 2]!
		} else {
			none
		}
	}
}

fn image_braille_cell(img &RasterImage, rows [4]int, left int, right int, channels int, matte [3]u8, mode ImageMode) ?ImageCell {
	mut pixels := [8][3]u8{}
	mut visible := false
	for y in 0 .. 4 {
		a := img.sample_pixel(rows[y] + left, channels)
		b := img.sample_pixel(rows[y] + right, channels)
		pixels[y * 2], pixels[y * 2 + 1] = a.composite(matte), b.composite(matte)
		visible = visible || a.alpha > 0 || b.alpha > 0
	}
	if !visible { return none }
	if mode == .braille { return image_braille_color(pixels) }
	mut mask := u8(0)
	mut sums := [3]int{}
	mut count := 0
	for i, rgb in pixels {
		threshold := if mode == .braille_mono { 128 } else { image_braille_thresholds[i] }
		if image_luma(rgb) >= threshold {
			mask |= image_braille_dots[i]
			count++
			for c in 0 .. 3 { sums[c] += rgb[c] }
		}
	}
	glyph := image_braille_glyphs[mask]
	if mode == .braille_mono || count == 0 { return ImageCell{ glyph: glyph } }
	return ImageCell{ glyph: glyph, fg: [u8(sums[0] / count), u8(sums[1] / count), u8(sums[2] / count)]! }
}

fn image_braille_color(pixels [8][3]u8) ImageCell {
	mut low := [255, 255, 255]!
	mut high := [3]int{}
	for rgb in pixels {
		for i in 0 .. 3 {
			low[i] = min(low[i], int(rgb[i]))
			high[i] = max(high[i], int(rgb[i]))
		}
	}
	// Split on the widest channel range to preserve contrast between hues.
	mut channel := 0
	for i in 1 .. 3 {
		if high[i] - low[i] > high[channel] - low[channel] { channel = i }
	}
	midpoint := (low[channel] + high[channel]) / 2
	mut mask := u8(0)
	mut sums := [2][3]int{}
	mut counts := [2]int{}
	for i, rgb in pixels {
		bucket := int(int(rgb[channel]) > midpoint)
		if bucket == 1 { mask |= image_braille_dots[i] }
		counts[bucket]++
		for c in 0 .. 3 { sums[bucket][c] += int(rgb[c]) }
	}
	mut colors := [2][3]u8{}
	for i, count in counts {
		if count > 0 {
			for c in 0 .. 3 { colors[i][c] = u8(sums[i][c] / count) }
		}
	}
	return ImageCell{image_braille_glyphs[mask], colors[1], colors[0]}
}

fn encode_image_color(rgb ?[3]u8, fallback int, depth ImageColorDepth) int {
	color := rgb or { return fallback }
	if depth == .truecolor { return color_rgb(int(color[0]), int(color[1]), int(color[2])) }
	mut cube := 0
	mut cube_error := 0
	mut sum := 0
	for value in color {
		v := int(value)
		index := if v < 48 { 0 } else { (v - 35) / 40 }
		cube = cube * 6 + index
		delta := v - ansi_cube_levels[index]
		cube_error += delta * delta
		sum += v
	}
	gray_index := clamp((sum / 3 - 3) / 10, 0, 23)
	gray_level := 8 + gray_index * 10
	mut gray_error := 0
	for value in color {
		delta := int(value) - gray_level
		gray_error += delta * delta
	}
	return color_256(if gray_error < cube_error { 232 + gray_index } else { cube + 16 })
}

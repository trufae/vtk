module vtk

import image
import image.color
import image.jpeg as _
import image.png as _
import math { max, min }
import os

pub enum ImagePixelFormat {
	rgb8
	rgba8
}

pub struct RasterImage {
	pixels []u8
	width  int
	height int
	format ImagePixelFormat
}

// raster_image wraps packed, row-major RGB or straight-alpha RGBA bytes without copying.
pub fn raster_image(pixels []u8, width int, height int, format ImagePixelFormat) !RasterImage {
	channels := if format == .rgba8 { 4 } else { 3 }
	if width <= 0 || height <= 0 || height > pixels.len / channels / width
		|| pixels.len != width * height * channels {
		return error('Invalid raster image dimensions or pixel buffer length')
	}
	return RasterImage{pixels, width, height, format}
}

// size returns the width and height in pixels.
pub fn (img &RasterImage) size() (int, int) {
	return img.width, img.height
}

@[params]
pub struct ImageLoadOptions {
pub:
	max_dimension int // Zero keeps the original size. Otherwise bound the longest side.
}

// load_image decodes a PNG or JPEG into a reusable raster, optionally downsampling it.
pub fn load_image(path string, options ImageLoadOptions) !RasterImage {
	if options.max_dimension < 0 { return error('Image size limit cannot be negative') }
	mut file := os.open_file(path, 'rb')!
	defer { file.close() }
	decoded, _ := image.decode(file)!
	bounds := decoded.bounds()
	src_w, src_h := bounds.dx(), bounds.dy()
	if src_w <= 0 || src_h <= 0 || src_h > max_i32 / 4 / src_w {
		return error('Invalid image dimensions')
	}
	longest := max(src_w, src_h)
	limit := if options.max_dimension > 0 { min(longest, options.max_dimension) } else { longest }
	width := max(1, image_sample_index(src_w, limit, longest))
	height := max(1, image_sample_index(src_h, limit, longest))
	if decoded is image.NRGBA && width == src_w && height == src_h && decoded.stride == width * 4 {
		return raster_image(decoded.pix, width, height, .rgba8)
	}
	mut pixels := []u8{len: width * height * 4}
	for y in 0 .. height {
		sy := bounds.min.y + image_sample_index(y, src_h, height)
		for x in 0 .. width {
			sx := bounds.min.x + image_sample_index(x, src_w, width)
			pixel := color.to_nrgba(decoded.at(sx, sy))
			at := (y * width + x) * 4
			pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3] = pixel.r, pixel.g, pixel.b, pixel.a
		}
	}
	return raster_image(pixels, width, height, .rgba8)
}

fn image_sample_index(position i64, source_size int, target_size i64) int {
	return int(position * source_size / target_size)
}

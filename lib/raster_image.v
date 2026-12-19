module vtk

import image
import image.color
import image.jpeg as _
import image.png as _
import math { max, min }
import os
import vit

pub type ImagePixelFormat = vit.PixelFormat
pub type RasterImage = vit.Raster

// raster_image wraps packed, row-major RGB or straight-alpha RGBA bytes without copying.
pub fn raster_image(pixels []u8, width int, height int, format ImagePixelFormat) !RasterImage {
	return vit.raster(pixels, width, height, format)!
}

@[params]
pub struct ImageLoadOptions {
pub:
	max_dimension int // Zero keeps the original size. Otherwise bound the longest side.
	low_memory    bool // Prefer lower peak memory over decode speed for background previews.
}

// load_image decodes a PNG or JPEG into a reusable raster, optionally downsampling it.
pub fn load_image(path string, options ImageLoadOptions) !RasterImage {
	pixels := load_nrgba(path, options)!
	return raster_image(pixels.pix, pixels.rect.dx(), pixels.rect.dy(), .rgba8)
}

// load_nrgba decodes a PNG or JPEG into tightly packed straight-alpha pixels
// for callers that transform the image before drawing it.
pub fn load_nrgba(path string, options ImageLoadOptions) !image.NRGBA {
	pixels, _, _ := load_nrgba_with_size(path, options)!
	return pixels
}

// load_nrgba_with_size also returns the original width and height in pixels.
pub fn load_nrgba_with_size(path string, options ImageLoadOptions) !(image.NRGBA, int, int) {
	if options.max_dimension < 0 { return error('Image size limit cannot be negative') }
	mut file := os.open_file(path, 'rb')!
	defer { file.close() }
	$if macos {
		if options.max_dimension > 0 && (options.low_memory || os.file_ext(path).to_lower() in ['.jpg', '.jpeg']) {
			config, format := image.decode_config(file)!
			if (format == 'jpeg' || (format == 'png' && options.low_memory))
				&& max(config.width, config.height) > options.max_dimension {
				w, h := image_dimensions(config.width, config.height, options.max_dimension)!
				if preview := native_preview(path, w, h) {
					return preview, config.width, config.height
				}
			}
			file.seek(0, .start)!
		}
	}
	decoded, _ := image.decode(file)!
	bounds := decoded.bounds()
	src_w, src_h := bounds.dx(), bounds.dy()
	width, height := image_dimensions(src_w, src_h, options.max_dimension)!
	if decoded is image.NRGBA && width == src_w && height == src_h && decoded.stride == width * 4 {
		return image.NRGBA{pix: decoded.pix, stride: decoded.stride, rect: image.rect(0, 0, width, height)}, src_w, src_h
	}
	mut pixels := image.new_nrgba(image.rect(0, 0, width, height))
	for y in 0 .. height {
		sy := bounds.min.y + image_sample_index(y, src_h, height)
		for x in 0 .. width {
			sx := bounds.min.x + image_sample_index(x, src_w, width)
			// JPEG and PNG already supply straight alpha. Avoid boxing each
			// sampled pixel as a color interface and converting it back.
			if decoded is image.NRGBA {
				pixels.set_nrgba(x, y, decoded.nrgba_at(sx, sy))
			} else {
				pixels.set_nrgba(x, y, color.to_nrgba(decoded.at(sx, sy)))
			}
		}
	}
	return pixels, src_w, src_h
}

fn image_dimensions(src_w int, src_h int, max_dimension int) !(int, int) {
	if src_w <= 0 || src_h <= 0 || src_h > max_i32 / 4 / src_w {
		return error('Invalid image dimensions')
	}
	longest := max(src_w, src_h)
	limit := if max_dimension > 0 { min(longest, max_dimension) } else { longest }
	width := max(1, image_sample_index(src_w, limit, longest))
	height := max(1, image_sample_index(src_h, limit, longest))
	return width, height
}

fn image_sample_index(position i64, source_size int, target_size i64) int {
	return int(position * source_size / target_size)
}

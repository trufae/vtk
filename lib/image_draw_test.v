module vtk

import image
import image.color
import image.jpeg
import image.png
import io.util
import os

fn test_image_blocks_preserve_alpha_and_support_grayscale_and_ansi256() {
	mut screen := Screen{}
	screen.resize(3, 1)
	screen.fill(Rect{0, 0, 3, 1}, `.`, white, black)
	img := raster_image([u8(255), 0, 0, 255, 0, 255, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255, 0, 0, 255,
		128, 0, 0, 0, 0], 3, 2, .rgba8)!
	screen.draw_image(Rect{0, 0, 3, 1}, &img, color_depth: .ansi256)
	assert screen.cells[0].glyph == '▀'
	assert screen.cells[0].fg == color_256(196) && screen.cells[0].bg == color_256(21)
	assert screen.cells[1].glyph == '▄' && screen.cells[1].bg == black
	assert screen.cells[2].glyph == '.'
	screen.draw_image(Rect{0, 0, 3, 1}, &img, mode: .blocks_gray)
	assert screen.cells[0].fg == color_rgb(76, 76, 76) && screen.cells[0].bg == color_rgb(25, 25, 25)
	screen.draw_image(Rect{0, 0, 3, 1}, &img, bg: bright_white)
	assert screen.cells[1].fg == color_rgb(127, 127, 255) && screen.cells[1].bg == bright_white
}

fn test_image_braille_uses_stiv_dot_order_and_color_split() {
	mut screen := Screen{}
	screen.resize(1, 1)
	mut pixels := []u8{len: 2 * 4 * 3}
	img := raster_image(pixels, 2, 4, .rgb8)!
	for i, glyph in ['⠁', '⠈', '⠂', '⠐', '⠄', '⠠', '⡀', '⢀'] {
		pixels[i * 3 + 1] = 255
		screen.draw_image(Rect{0, 0, 1, 1}, &img, mode: .braille_mono, fg: green, bg: blue)
		assert screen.cells[0].glyph == glyph
		assert screen.cells[0].fg == green && screen.cells[0].bg == blue
		pixels[i * 3 + 1] = 0
	}
	for i in 0 .. 4 {
		pixels[i * 6] = 255
		pixels[i * 6 + 5] = 255
	}
	screen.draw_image(Rect{0, 0, 1, 1}, &img, mode: .braille)
	assert screen.cells[0].glyph == '⡇'
	assert screen.cells[0].fg == color_rgb(255, 0, 0) && screen.cells[0].bg == color_rgb(0, 0, 255)
}

fn test_image_rasterization_fits_and_clips_without_changing_samples() {
	mut screen := Screen{}
	screen.resize(5, 2)
	screen.fill(Rect{0, 0, 5, 2}, `.`, white, black)
	img := raster_image([u8(255), 255, 255, 0, 0, 0, 255, 255, 255, 0, 0, 0], 2, 2, .rgb8)!
	screen.draw_image(Rect{0, 0, 4, 1}, &img, mode: .ascii)
	assert screen.snapshot().starts_with('.# ..')
	clip := screen.set_clip(Rect{2, 1, 1, 1})
	screen.ascii = true
	screen.draw_image(Rect{0, 1, 5, 1}, &img, mode: .braille, fit: .stretch)
	screen.restore_clip(clip)
	assert screen.cells[7].glyph == '#'
	assert screen.cells[7].fg == color_rgb(255, 255, 255) && screen.cells[7].bg == color_rgb(127, 127, 127)
	assert screen.cells[6].glyph == '.' && screen.cells[8].glyph == '.'
}

fn test_load_image_decodes_png_and_jpeg_and_bounds_the_longest_side() {
	assert raster_image([u8(0), 0, 0], 2, 2, .rgb8) == none
	assert raster_image([u8(0), 0, 0], max_i32, max_i32, .rgba8) == none
	mut source := image.new_nrgba(image.rect(0, 0, 4, 2))
	source.set_nrgba(0, 0, color.NRGBA{255, 0, 0, 255})
	mut tmp, path := util.temp_file(pattern: 'vtk-image-*')!
	tmp.close()
	defer { os.rm(path) or {} }
	for data in [png.encode_to_bytes(source)!, jpeg.encode_to_bytes(source)!] {
		os.write_file_array(path, data)!
		loaded := load_image(path, max_dimension: 2)!
		width, height := loaded.size()
		assert width == 2 && height == 1
	}
}

fn test_preview_preserves_source_dimensions_orientation_and_alpha() ! {
	mut source := image.new_nrgba(image.rect(0, 0, 64, 32))
	for y in 0 .. 32 {
		for x in 0 .. 64 {
			source.set_nrgba(x, y, if y < 16 { color.NRGBA{255, 0, 0, 128} } else { color.NRGBA{0, 0, 255, 255} })
		}
	}
	dir := util.temp_dir(pattern: 'vtk-preview-')!
	defer { os.rmdir_all(dir) or {} }
	for ext in ['png', 'JPG'] {
		path := os.join_path(dir, 'test.' + ext)
		os.write_file_array(path, if ext == 'png' { png.encode_to_bytes(source)! } else { jpeg.encode_to_bytes(source)! })!
		preview, w, h := load_nrgba_with_size(path, max_dimension: 16)!
		assert w == 64 && h == 32
		assert preview.rect == image.rect(0, 0, 16, 8)
		assert preview.nrgba_at(2, 1).r > 220 && preview.nrgba_at(2, 6).b > 220
		assert preview.nrgba_at(2, 1).a == if ext == 'png' { 128 } else { 255 }
		background := load_nrgba(path, max_dimension: 16, low_memory: true)!
		assert background.rect == preview.rect
		assert background.nrgba_at(2, 1).r > 220 && background.nrgba_at(2, 6).b > 220
		assert background.nrgba_at(2, 1).a == preview.nrgba_at(2, 1).a
		assert load_nrgba(path, max_dimension: 100)!.rect == source.rect
	}
}

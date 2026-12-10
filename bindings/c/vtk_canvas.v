module vtk_c

import vtk

struct CRect {
	x      i32
	y      i32
	width  i32
	height i32
}

struct CImageDrawOptions {
	mode        i32
	color_depth i32
	fit         i32
	fg          i32
	bg          i32
}

fn (r CRect) rect() vtk.Rect {
	return vtk.Rect{int(r.x), int(r.y), int(r.width), int(r.height)}
}

fn c_rect(r vtk.Rect) CRect {
	return CRect{i32(r.x), i32(r.y), i32(r.w), i32(r.h)}
}

type CPaint = fn (control &vtk.Ctl, screen &vtk.Screen, data voidptr)

@[export: 'vtk_canvas']
fn add_canvas(mut parent vtk.Ctl, width i32, height i32, callback CPaint, data voidptr) &vtk.Ctl {
	mut paint := ?vtk.PaintCallback(none)
	if !isnil(callback) {
		paint = fn [callback, data] (mut ctl vtk.Ctl, mut screen vtk.Screen) {
			c_callback_depth++
			defer { c_callback_depth-- }
			callback(&ctl, &screen, data)
		}
	}
	mut control := vtk.canvas(int(width), int(height), paint)
	parent.add(mut control)
	return control
}

@[export: 'vtk_control_content_rect']
fn control_content_rect(control &vtk.Ctl) CRect {
	return c_rect(control.content_rect())
}

@[export: 'vtk_control_invalidate_paint']
fn control_invalidate_paint(control &vtk.Ctl) {
	control.invalidate_paint()
}

@[export: 'vtk_control_set_expand']
fn control_set_expand(mut control vtk.Ctl, expand bool) {
	control.expand = expand
	control.invalidate()
}

@[export: 'vtk_control_set_focusable']
fn control_set_focusable(mut control vtk.Ctl, focusable bool) {
	control.focusable = focusable
	control.invalidate()
}

@[export: 'vtk_screen_ascii']
fn screen_ascii(screen &vtk.Screen) bool {
	return screen.ascii
}

@[export: 'vtk_screen_set_clip']
fn screen_set_clip(mut screen vtk.Screen, rect CRect) CRect {
	return c_rect(screen.set_clip(rect.rect()))
}

@[export: 'vtk_screen_restore_clip']
fn screen_restore_clip(mut screen vtk.Screen, rect CRect) {
	screen.restore_clip(rect.rect())
}

@[export: 'vtk_screen_put']
fn screen_put(mut screen vtk.Screen, x i32, y i32, glyph u32, fg i32, bg i32, attr i32) {
	if glyph <= 0x10ffff && !(glyph >= 0xd800 && glyph <= 0xdfff) {
		screen.put(int(x), int(y), rune(glyph), int(fg), int(bg), int(attr))
	}
}

@[export: 'vtk_screen_text']
fn screen_text(mut screen vtk.Screen, x i32, y i32, text &char, fg i32, bg i32, attr i32) {
	screen.text(int(x), int(y), copy_c_string(text), int(fg), int(bg), int(attr))
}

@[export: 'vtk_screen_fill']
fn screen_fill(mut screen vtk.Screen, rect CRect, glyph u32, fg i32, bg i32) {
	if glyph <= 0x10ffff && !(glyph >= 0xd800 && glyph <= 0xdfff) {
		screen.fill(rect.rect(), rune(glyph), int(fg), int(bg))
	}
}

@[export: 'vtk_screen_draw_image']
fn screen_draw_image(mut screen vtk.Screen, rect CRect, pixels &u8, length uint, width i32, height i32, format i32, options &CImageDrawOptions) bool {
	if isnil(pixels) || length > max_i32 { return false }
	pixel_format := vtk.ImagePixelFormat.from(format) or { return false }
	mut style := vtk.ImageDrawOptions{}
	if !isnil(options) {
		style = vtk.ImageDrawOptions{
			mode: vtk.ImageMode.from(options.mode) or { return false }
			color_depth: vtk.ImageColorDepth.from(options.color_depth) or { return false }
			fit: vtk.ImageFit.from(options.fit) or { return false }
			fg: int(options.fg)
			bg: int(options.bg)
		}
	}
	data := unsafe { pixels.vbytes(int(length)) }
	image := vtk.raster_image(data, int(width), int(height), pixel_format) or { return false }
	screen.draw_image(rect.rect(), &image, style)
	return true
}

@[export: 'vtk_color_rgb']
fn c_color_rgb(red i32, green i32, blue i32) i32 {
	return i32(vtk.color_rgb(int(red), int(green), int(blue)))
}

module vtk

import math { max, min }
import os

enum DesktopBackgroundKind {
	color
	gradient
	picture
}

struct DesktopBackground {
mut:
	kind         DesktopBackgroundKind
	gradient_end int = color_rgb(19, 24, 44)
	picture_path string
	picture      ?RasterImage
}

fn load_desktop_picture(path string) !RasterImage {
	if !os.is_file(path) { return error('Choose a PNG or JPEG file') }
	return load_image(path, max_dimension: 1024)
}

fn (background &DesktopBackground) draw(mut screen Screen, area Rect, fg int, bg int, glyph rune) {
	if background.kind == .gradient {
		start, end := color_as_rgb(bg), color_as_rgb(background.gradient_end)
		span := max(1, area.h - 1)
		for y in max(area.y, screen.paint_y) .. min(area.y + area.h, screen.paint_end) {
			color := color_blend(start, end, y - area.y, span)
			screen.fill(Rect{area.x, y, area.w, 1}, ` `, color, color)
		}
		return
	}
	if background.kind == .picture {
		if picture := background.picture {
			screen.fill(area, ` `, fg, bg)
			screen.draw_image(area, &picture, bg: bg)
			return
		}
	}
	screen.fill(area, glyph, fg, bg)
}

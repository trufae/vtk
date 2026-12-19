module vtk

import image

#flag darwin -framework CoreFoundation
#flag darwin -framework CoreGraphics
#flag darwin -framework ImageIO
#flag @VMODROOT/lib/image_preview.m
#include "@VMODROOT/lib/image_preview.h"

fn C.vtk_image_preview(path &u8, length int, width int, height int, rgba &u8) bool

fn native_preview(path string, width int, height int) ?image.NRGBA {
	mut pixels := image.new_nrgba(image.rect(0, 0, width, height))
	if !C.vtk_image_preview(path.str, path.len, width, height, pixels.pix.data) { return none }
	// Core Graphics draws premultiplied RGBA. VIT expects straight alpha.
	for i := 0; i < pixels.pix.len; i += 4 {
		a := int(pixels.pix[i + 3])
		if a == 0 || a == 255 { continue }
		for j in i .. i + 3 {
			pixels.pix[j] = u8((int(pixels.pix[j]) * 255 + a / 2) / a)
		}
	}
	return pixels
}

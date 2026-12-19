module vtk

import image

#flag darwin -framework CoreFoundation
#flag darwin -framework CoreGraphics
#flag darwin -framework ImageIO
#include "@VMODROOT/lib/image_preview.h"

fn C.vtk_image_preview(path &u8, length int, width int, height int, rgba &u8) bool

fn jpeg_preview(path string, width int, height int) ?image.NRGBA {
	mut pixels := image.new_nrgba(image.rect(0, 0, width, height))
	if !C.vtk_image_preview(path.str, path.len, width, height, pixels.pix.data) { return none }
	return pixels
}

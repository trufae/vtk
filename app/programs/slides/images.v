module slides

import math
import os
import vtk

const image_modes = [vtk.ImageMode.blocks, .blocks_gray, .braille, .braille_foreground, .braille_mono,
	.ascii, .ascii_color, .ascii_background]

enum ImageLayer {
	back
	normal
	front
}

@[heap]
struct ImageCache {
mut:
	entries map[string]vtk.RasterImage
}

struct ImageLink {
	alt   string
	path  string
	mode  vtk.ImageMode
	layer ImageLayer = .normal
}

struct PositionedImage {
	link   ImageLink
	bounds vtk.Rect
}

fn image_attributes(suffix string) []string {
	trim := suffix.trim_space()
	if !trim.starts_with('{') || !trim.ends_with('}') { return [] }
	return trim[1..trim.len - 1].fields()
}

fn image_line(line string) ?ImageLink {
	trim := line.trim_space()
	if !trim.starts_with('![') { return none }
	close := trim.index('](') or { return none }
	end := trim.last_index(')') or { return none }
	if close + 2 > end { return none }
	alt := trim[2..close].trim_space()
	path := trim[close + 2..end].trim_space().trim('"').trim("'")
	if path == '' { return none }
	mut mode := vtk.ImageMode.blocks
	mut layer := ImageLayer.normal
	for attr in image_attributes(trim[end + 1..]) {
		key, value := attr.split_once('=') or { continue }
		if key == 'mode' {
			for candidate in image_modes {
				if candidate.str() == value {
					mode = candidate
					break
				}
			}
		} else if key == 'layer' {
			layer = match value {
				'back' { .back }
				'normal' { .normal }
				'front' { .front }
				else { layer }
			}
		}
	}
	return ImageLink{alt, path, mode, layer}
}

fn positioned_image(line string, area vtk.Rect) ?PositionedImage {
	at := line.index('![') or { return none }
	fields := line[..at].fields()
	if fields.len != 5 || fields[0] != 'image' { return none }
	link := image_line(line[at..]) or { return none }
	bounds := vtk.Rect{area.x + percent(fields[1], area.w), area.y + percent(fields[2], area.h), percent_size(fields[3], area.w), percent_size(fields[4], area.h)}
	return PositionedImage{link, bounds}
}

fn with_image_attribute(line string, key string, value string) string {
	end := line.last_index(')') or { return line }
	prefix := key + '='
	mut attrs := image_attributes(line[end + 1..]).filter(!it.starts_with(prefix))
	attrs << prefix + value
	return line[..end + 1] + ' {' + attrs.join(' ') + '}'
}

fn resolve_slide_image(base_dir string, path string) string {
	return if os.is_abs_path(path) || base_dir == '' { path } else { os.join_path(base_dir, path) }
}

fn (mut cache ImageCache) get(path string) vtk.RasterImage {
	if image := cache.entries[path] { return image }
	loaded := vtk.load_image(path, max_dimension: 240) or { vtk.RasterImage{} }
	cache.entries[path] = loaded
	return loaded
}

fn load_slide_image(link ImageLink, options SlidePaint) vtk.RasterImage {
	return options.cache.get(resolve_slide_image(options.base_dir, link.path))
}

fn image_height(img &vtk.RasterImage, width int, available int, caption bool) int {
	image_w, image_h := img.size()
	if image_w == 0 { return math.min(available, 3) }
	ideal := math.max(1, width * image_h / (image_w * 2)) + if caption { 1 } else { 0 }
	return vtk.clamp(ideal, 1, available)
}

fn (image PositionedImage) draw(mut screen vtk.Screen, fg int, bg int, options SlidePaint) {
	asset := load_slide_image(image.link, options)
	bounds := image.bounds
	height := image_height(&asset, bounds.w, bounds.h, !options.preview && image.link.alt != '')
	draw_slide_image(mut screen, vtk.Rect{bounds.x, bounds.y + (bounds.h - height) / 2, bounds.w, height},
		image.link, &asset, fg, bg, options.preview)
}

fn draw_slide_image(mut screen vtk.Screen, area vtk.Rect, link ImageLink, img &vtk.RasterImage, fg int, bg int, preview bool) {
	image_w, _ := img.size()
	if image_w == 0 {
		screen.frame(area, false, muted_on(bg), bg)
		text := if link.alt == '' { '[image]' } else { '[${link.alt}]' }
		screen.markdown_text(vtk.Rect{area.x + 1, area.y + area.h / 2, area.w - 2, 1}, text,
			muted_on(bg), bg, 0,
			center: true
		)
		return
	}
	caption := !preview && link.alt != '' && area.h > 1
	height := area.h - if caption { 1 } else { 0 }
	screen.draw_image(vtk.Rect{area.x, area.y, area.w, height}, img,
		mode: link.mode
		fg:   fg
		bg:   bg
	)
	if caption {
		screen.markdown_text(vtk.Rect{area.x, area.y + height, area.w, 1}, link.alt, muted_on(bg),
			bg, 0,
			center: true
		)
	}
}

fn choose_image_attribute(mut deck Deck, mut app vtk.App, layer bool) {
	slide := deck.slides[deck.current] or { return }
	index := deck.selected_object
	line := slide.body.split('\n')[index] or { '' }
	image := positioned_image(line, vtk.Rect{}) or {
		app.notify('Select a positioned image on the slide', 2200)
		return
	}
	mut key, mut value := 'mode', ''
	if layer {
		names := ['Behind slide content', 'In source order', 'In front of slide content']
		choice := app.list_choice_for(deck.window, 'Image layer', names, int(image.link.layer))
		picked := ImageLayer.from(choice) or { return }
		if picked == image.link.layer { return }
		key, value = 'layer', picked.str()
	} else {
		names := image_modes.map(it.str().replace('_', ' '))
		choice := app.list_choice_for(deck.window, 'Image rendering', names, image_modes.index(image.link.mode))
		picked := image_modes[choice] or { return }
		if picked == image.link.mode { return }
		value = picked.str()
	}
	current := deck.slides[deck.current] or { return }
	if deck.window.is_closed() || current.id != slide.id || current.body != slide.body { return }
	deck.replace_slide_body(replace_object_line(slide.body, index, with_image_attribute(line, key, value)), mut app)
	deck.focus_slide(mut app)
}

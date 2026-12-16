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
	// Never treat surrounding prose as part of an editable image object.
	suffix := trim[end + 1..].trim_space()
	if suffix != '' && !(suffix.starts_with('{') && suffix.ends_with('}')) { return none }
	alt := trim[2..close].trim_space()
	path := trim[close + 2..end].trim_space().trim('"').trim("'")
	if path == '' || path.contains('![') { return none }
	mut mode := vtk.ImageMode.blocks
	mut layer := ImageLayer.normal
	for attr in image_attributes(suffix) {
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

fn draw_slide_image(mut screen vtk.Screen, area vtk.Rect, link ImageLink, img &vtk.RasterImage, fg int, bg int, preview bool) vtk.Rect {
	image_w, _ := img.size()
	if image_w == 0 {
		screen.frame(area, false, muted_on(bg), bg)
		text := if link.alt == '' { '[image]' } else { '[${link.alt}]' }
		screen.markdown_text(vtk.Rect{area.x + 1, area.y + area.h / 2, area.w - 2, 1}, text,
			muted_on(bg), bg, 0,
			center: true
		)
		return area
	}
	caption := !preview && link.alt != '' && area.h > 1
	height := area.h - if caption { 1 } else { 0 }
	bounds := img.fit_bounds(vtk.Rect{area.x, area.y, area.w, height})
	screen.draw_image(bounds, img,
		mode: link.mode
		fit:  .stretch
		fg:   fg
		bg:   bg
	)
	if caption {
		screen.markdown_text(vtk.Rect{area.x, area.y + height, area.w, 1}, link.alt, muted_on(bg),
			bg, 0,
			center: true
		)
	}
	return vtk.Rect{bounds.x, area.y, bounds.w, area.h}
}

fn choose_image_attribute(mut deck Deck, mut app vtk.App, focus_layer bool) {
	if deck.editor.hidden {
		edit_selected_image(mut deck, mut app, focus_layer)
		return
	}
	// In either text view, preview the image at the caret on the actual canvas.
	mode := deck.editor.markdown_mode()
	text := deck.editor.text()
	previous := deck.selected_object
	deck.selected_object = text[..deck.editor.caret_position()].count('\n')
	deck.set_slide_view(none, mut app)
	app.redraw()
	edit_selected_image(mut deck, mut app, focus_layer)
	if deck.window.is_closed() { return }
	unchanged := deck.editor.text() == text
	if unchanged { deck.selected_object = -1 }
	deck.set_slide_view(mode, mut app)
	if unchanged { deck.selected_object = previous }
}

fn edit_selected_image(mut deck Deck, mut app vtk.App, focus_layer bool) {
	slide := deck.slides[deck.current] or { return }
	area := slide_interior(workspace_area(deck.canvas), true)
	object := deck.selected_slide_object(slide.body, area) or {
		app.notify('Select an image on the slide', 2200)
		return
	}
	positioned := object.positioned_line(area)
	image := positioned_image(positioned, area) or {
		app.notify('Select an image on the slide', 2200)
		return
	}
	mut body := vtk.box(true)
	mut modes := vtk.radio()
	for mode in image_modes { modes.add_item(mode.str().replace('_', ' ')) }
	modes.set_value(image_modes.index(image.link.mode))
	body.add(mut modes)
	mut heading := vtk.label('Layer')
	body.add(mut heading)
	mut layers := vtk.radio()
	for name in ['Behind content', 'In source order', 'In front of content'] { layers.add_item(name) }
	layers.set_value(int(image.link.layer))
	body.add(mut layers)
	// Always preview from the original line. Only OK creates an undo entry.
	preview := fn [mut deck, slide, object, positioned, image, modes, layers] (mut _ vtk.Ctl, mut app vtk.App) {
		mode := image_modes[modes.get_value()] or { return }
		layer := ImageLayer.from(layers.get_value()) or { return }
		mut updated := if layer != image.link.layer { positioned } else { object.line }
		if mode != image.link.mode { updated = with_image_attribute(updated, 'mode', mode.str()) }
		if layer != image.link.layer { updated = with_image_attribute(updated, 'layer', layer.str()) }
		deck.image_preview = object.edit(slide.body, updated)
		app.invalidate()
	}
	modes.changed = preview
	layers.changed = preview
	ok := add_ok_cancel(mut body)
	mut window := app.dialog('Image rendering', mut body)
	defer {
		deck.image_preview = none
		app.destroy_ctl(mut window)
		app.invalidate()
	}
	width, _ := app.size()
	x := if image.bounds.x + image.bounds.w / 2 < width / 2 { width - window.rect().w } else { 0 }
	app.move(mut window, x, window.rect().y)
	app.set_default_button(mut window, ok)
	app.set_focus(if focus_layer { layers } else { modes })
	deck.image_preview = ObjectEdit{slide.body, object.index}
	if app.modal_for(mut window, deck.window) != 1 { return }
	updated := deck.image_preview or { return }
	current := deck.slides[deck.current] or { return }
	if updated.body == slide.body || deck.window.is_closed() || current.id != slide.id
		|| current.body != slide.body { return }
	deck.apply_object_edit(updated, mut app)
	deck.focus_slide(mut app)
}

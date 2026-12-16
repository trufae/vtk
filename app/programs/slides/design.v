module slides

import math
import vtk

const background_prefix = '<!-- vtk:background '
const title_font_prefix = '<!-- vtk:title-font '

enum TitleFont {
	block
	compact
	plain
	pixel
	arcade
}

fn (font TitleFont) block_font() vtk.BlockFont {
	return match font {
		.pixel { .pixel }
		.arcade { .arcade }
		else { .classic }
	}
}

struct SlideStyle {
mut:
	background ?int
	title_font TitleFont
}

enum FillPattern {
	solid
	gradient
	checker
	dots
}

struct SlideFill {
	pattern FillPattern
	first   int
	second  int
}

fn slide_fill(pattern string, first int, second int) SlideFill {
	return SlideFill{
		pattern: match pattern {
			'gradient' { .gradient }
			'checker' { .checker }
			'dots' { .dots }
			else { .solid }
		}
		first:   first
		second:  second
	}
}

fn blend_rgb(first int, second int, row int, total int) int {
	return vtk.color_rgb(((first >> 16 & 255) * (total - row) + (second >> 16 & 255) * row) / total,
		((first >> 8 & 255) * (total - row) + (second >> 8 & 255) * row) / total,
		((first & 255) * (total - row) + (second & 255) * row) / total)
}

fn draw_fill(mut screen vtk.Screen, area vtk.Rect, fill SlideFill, ellipse bool) {
	if !ellipse && fill.pattern == .solid {
		screen.fill(area, ` `, fill.first, fill.first)
		return
	}
	first, second := vtk.color_as_rgb(fill.first), vtk.color_as_rgb(fill.second)
	for y in 0 .. area.h {
		mut left, mut right := 0, area.w
		if ellipse {
			vertical := (2.0 * y + 1 - area.h) / area.h
			half := int(math.ceil(math.sqrt(math.max(0.0, 1 - vertical * vertical)) * area.w / 2))
			left = math.max(0, area.w / 2 - half)
			right = math.min(area.w, area.w / 2 + half + area.w % 2)
		}
		color := if fill.pattern == .gradient {
			blend_rgb(first, second, y, math.max(1, area.h - 1))
		} else {
			fill.first
		}
		screen.fill(vtk.Rect{area.x + left, area.y + y, right - left, 1}, ` `, color, color)
		if fill.pattern !in [.checker, .dots] { continue }
		for x in left .. right {
			if fill.pattern == .checker && (x / 2 + y) % 2 == 1 {
				screen.put(area.x + x, area.y + y, ` `, fill.second, fill.second, 0)
			} else if fill.pattern == .dots && x % 3 == 1 && y % 2 == 0 {
				screen.put(area.x + x, area.y + y, `·`, fill.second, fill.first, 0)
			}
		}
	}
}

fn split_slide_style(body string) (SlideStyle, string) {
	mut style := SlideStyle{}
	mut content := body
	for {
		line, rest := content.split_once('\n') or { content, '' }
		if !line.ends_with(' -->') { break }
		metadata := line[..line.len - 4]
		if metadata.starts_with(background_prefix) {
			style.background = vtk.color_parse(metadata[background_prefix.len..])
		} else if metadata.starts_with(title_font_prefix) {
			style.title_font = TitleFont.from(metadata[title_font_prefix.len..]) or { TitleFont.block }
		} else {
			break
		}
		content = rest.trim_left('\n')
	}
	return style, content
}

fn (style SlideStyle) bg() int {
	return style.background or { slide_background() }
}

fn (style SlideStyle) apply(content string) string {
	mut header := ''
	if color := style.background {
		header = '${background_prefix}#${vtk.color_as_rgb(color):06x} -->\n'
	}
	if style.title_font != .block {
		header += '${title_font_prefix}${style.title_font} -->\n'
	}
	return if header == '' { content } else { header + '\n' + content }
}

fn on_light_background(color int) bool {
	rgb := vtk.color_as_rgb(color)
	return (rgb >> 16 & 255) * 299 + (rgb >> 8 & 255) * 587 + (rgb & 255) * 114 > 150000
}

fn with_background(body string, color int) string {
	mut style, content := split_slide_style(body)
	style.background = color
	return style.apply(content)
}

fn (mut deck Deck) replace_slide_body(body string, mut app vtk.App) {
	deck.last_text_edit = 0
	deck.change_text(.body, body, mut app)
	deck.last_text_edit = 0
	deck.editor.set_text(body)
}

fn choose_background(mut deck Deck, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	style, _ := split_slide_style(slide.body)
	rgb := app.color_pick(deck.window, 'Slide background', vtk.color_as_rgb(style.bg())) or { return }
	deck.replace_slide_body(with_background(slide.body, 0x1000000 | rgb), mut app)
}

fn choose_title_font(mut deck Deck, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	mut style, content := split_slide_style(slide.body)
	names := ['Block (3 rows)', 'Compact block (3 rows)', 'Plain (1 row)', 'Pixel (4 rows)',
		'Arcade (5 rows)']
	choice := app.list_choice_for(deck.window, 'Title font', names, int(style.title_font))
	font := TitleFont.from(choice) or { return }
	current := deck.slides[deck.current] or { return }
	if font == style.title_font || deck.window.is_closed() || current.id != slide.id
		|| current.body != slide.body { return }
	style.title_font = font
	deck.selected_object = -1
	deck.object_drag = none
	deck.replace_slide_body(style.apply(content), mut app)
}

fn muted_on(bg int) int {
	return if on_light_background(bg) { vtk.color_rgb(72, 85, 105) } else { slide_dim() }
}

fn accent_on(bg int) int {
	return if on_light_background(bg) { vtk.color_rgb(29, 78, 162) } else { slide_accent() }
}

fn pick_fill_pattern(owner &vtk.Ctl, rgb int, mut app vtk.App) ?string {
	index := app.choice_for(owner, 'Shape fill', ['Solid', 'Gradient', 'Checker', 'Dots'], 2)
	if index < 0 { return none }
	if index == 0 { return '' }
	second := app.color_pick(owner, 'Second fill color', rgb) or { return none }
	name := ['solid', 'gradient', 'checker', 'dots'][index]
	return ' ${name} #${second:06x}'
}

fn choose_shape_fill(mut deck Deck, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	fields := (slide.body.split('\n')[deck.selected_object] or { '' }).fields()
	if fields.len < 5 || fields[0] !in ['rect', 'square', 'fillrect', 'fillellipse'] {
		app.notify('Select a rectangle or filled ellipse on the slide', 2200)
		return
	}
	kind := if fields[0] == 'fillellipse' { 'fillellipse' } else { 'fillrect' }
	current := vtk.color_as_rgb(vtk.color_parse(fields[5] or { '' }) or { slide_accent() })
	rgb := app.color_pick(deck.window, 'Fill color', current) or { return }
	pattern := pick_fill_pattern(deck.window, rgb, mut app) or { return }
	line := '${kind} ${fields[1..5].join(' ')} #${rgb:06x}${pattern}'
	deck.replace_slide_body(replace_object_line(slide.body, deck.selected_object, line), mut app)
	deck.focus_slide(mut app)
}

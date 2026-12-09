module slides

import vtk

const background_prefix = '<!-- vtk:background '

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
		first: first
		second: second
	}
}

fn blend_rgb(first int, second int, row int, total int) int {
	return vtk.color_rgb(
		((first >> 16 & 255) * (total - row) + (second >> 16 & 255) * row) / total,
		((first >> 8 & 255) * (total - row) + (second >> 8 & 255) * row) / total,
		((first & 255) * (total - row) + (second & 255) * row) / total)
}

fn draw_fill(mut screen vtk.Screen, area vtk.Rect, fill SlideFill) {
	if fill.pattern == .solid {
		screen.fill(area, ` `, fill.first, fill.first)
		return
	}
	if fill.pattern == .gradient {
		first, second := vtk.color_as_rgb(fill.first), vtk.color_as_rgb(fill.second)
		for y in 0 .. area.h {
			color := blend_rgb(first, second, y, if area.h > 1 { area.h - 1 } else { 1 })
			screen.fill(vtk.Rect{area.x, area.y + y, area.w, 1}, ` `, color, color)
		}
		return
	}
	screen.fill(area, ` `, fill.first, fill.first)
	for y in 0 .. area.h {
		for x in 0 .. area.w {
			if fill.pattern == .checker && (x / 2 + y) % 2 == 1 {
				screen.put(area.x + x, area.y + y, ` `, fill.second, fill.second, 0)
			} else if fill.pattern == .dots && x % 3 == 1 && y % 2 == 0 {
				screen.put(area.x + x, area.y + y, `·`, fill.second, fill.first, 0)
			}
		}
	}
}

fn split_background(body string) (int, string) {
	at := body.index('\n') or { body.len }
	metadata := body[..at]
	if !metadata.starts_with(background_prefix) || !metadata.ends_with(' -->') {
		return slide_background(), body
	}
	bg := parse_color(metadata[background_prefix.len..metadata.len - 4], slide_background())
	return bg, body[at..].trim_left('\n')
}

fn on_light_background(color int) bool {
	rgb := vtk.color_as_rgb(color)
	return (rgb >> 16 & 255) * 299 + (rgb >> 8 & 255) * 587 + (rgb & 255) * 114 > 150000
}

fn with_background(body string, color int) string {
	_, content := split_background(body)
	return '${background_prefix}#${vtk.color_as_rgb(color):06x} -->\n\n${content}'
}

fn (mut deck Deck) replace_slide_body(body string, mut app vtk.App) {
	deck.last_text_edit = 0
	deck.change_text(.body, body, mut app)
	deck.last_text_edit = 0
	deck.editor.set_text(body)
}

fn choose_background(mut deck Deck, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	current, _ := split_background(slide.body)
	rgb := app.color_pick(deck.window, 'Slide background', vtk.color_as_rgb(current)) or { return }
	deck.replace_slide_body(with_background(slide.body, 0x1000000 | rgb), mut app)
}

fn muted_on(bg int) int {
	return if on_light_background(bg) { vtk.color_rgb(72, 85, 105) } else { slide_dim() }
}

fn accent_on(bg int) int {
	return if on_light_background(bg) { vtk.color_rgb(29, 78, 162) } else { slide_accent() }
}

fn pick_fill_pattern(owner &vtk.Ctl, rgb int, mut app vtk.App) ?string {
	index := app.choice_for(owner, 'Rectangle fill', ['Solid', 'Gradient', 'Checker', 'Dots'], 2)
	if index < 0 { return none }
	if index == 0 { return '' }
	second := app.color_pick(owner, 'Second fill color', rgb) or { return none }
	name := ['solid', 'gradient', 'checker', 'dots'][index]
	return ' ${name} #${second:06x}'
}

module slides

import math
import strconv
import vtk

const chart_max_series = 6

struct Shape {
mut:
	kind  string
	a     int
	b     int
	c     int
	d     int
	color int
}

struct ChartData {
mut:
	kind   string
	title  string
	labels []string
	names  []string
	series [][]f64
}

struct SlidePaint {
mut:
	preview         bool
	presentation    bool
	selected        bool
	drag_target     bool
	title_font      TitleFont
	auto_fit_titles bool
	cache           &ImageCache @[required]
	base_dir        string
	page            int
	pages           int
	workspace       ?&WorkspaceLayout
	first_line      int
}

fn (deck &Deck) slide_paint() SlidePaint {
	return SlidePaint{
		presentation:    true
		auto_fit_titles: deck.prefs.auto_fit_titles
		cache:           &deck.images
		base_dir:        deck.base_dir()
	}
}

fn slide_background() int {
	return vtk.color_rgb(14, 18, 26)
}

fn slide_foreground() int {
	return vtk.color_rgb(232, 236, 244)
}

fn slide_dim() int {
	return vtk.color_rgb(132, 144, 164)
}

fn slide_accent() int {
	return vtk.color_rgb(89, 173, 255)
}

fn slide_warm() int {
	return vtk.color_rgb(255, 209, 20)
}

fn wrap_text(text string, width int) []string {
	if width < 1 {
		return []
	}
	mut out := []string{}
	mut line := []rune{}
	mut line_w := 0
	for word in text.split(' ') {
		if word == '' {
			continue
		}
		ww := vtk.text_width(word)
		if line_w > 0 && line_w + 1 + ww > width {
			out << line.string()
			line = []rune{}
			line_w = 0
		}
		if line_w > 0 {
			line << ` `
			line_w++
		}
		for r in word.runes() {
			rw := vtk.rune_width(r)
			if line_w + rw > width && line_w > 0 {
				out << line.string()
				line = []rune{}
				line_w = 0
			}
			line << r
			line_w += rw
		}
	}
	if line_w > 0 {
		out << line.string()
	}
	return out
}

fn percent(text string, total int) int {
	value := strconv.atof64(text.trim_space()) or { 0 }
	return vtk.clamp(int(value * f64(total) / 100), 0, math.max(0, total - 1))
}

fn percent_size(text string, total int) int {
	value := strconv.atof64(text.trim_space()) or { 0 }
	return vtk.clamp(int(value * f64(total) / 100), 1, math.max(1, total))
}

fn parse_shape(line string, area vtk.Rect, fallback int) ?Shape {
	fields := line.trim_space().fields()
	if fields.len < 2 {
		return none
	}
	kind := fields[0].to_lower()
	if kind.starts_with('#') {
		return none
	}
	mut color := fallback
	if kind in ['rect', 'square', 'fillrect', 'fillellipse'] {
		if fields.len < 5 {
			return none
		}
		if fields.len > 5 {
			color = vtk.color_parse(fields[5]) or { fallback }
		}
		return Shape{
			kind:  kind
			a:     percent(fields[1], area.w)
			b:     percent(fields[2], area.h)
			c:     percent_size(fields[3], area.w)
			d:     percent_size(fields[4], area.h)
			color: color
		}
	}
	if kind == 'line' {
		if fields.len < 5 {
			return none
		}
		if fields.len > 5 {
			color = vtk.color_parse(fields[5]) or { fallback }
		}
		return Shape{
			kind:  kind
			a:     percent(fields[1], area.w)
			b:     percent(fields[2], area.h)
			c:     percent(fields[3], area.w)
			d:     percent(fields[4], area.h)
			color: color
		}
	}
	if kind == 'circle' {
		if fields.len < 4 {
			return none
		}
		if fields.len > 4 {
			color = vtk.color_parse(fields[4]) or { fallback }
		}
		radius := percent_size(fields[3], math.min(area.w, area.h * 2))
		return Shape{
			kind:  kind
			a:     percent(fields[1], area.w)
			b:     percent(fields[2], area.h)
			c:     radius
			d:     radius
			color: color
		}
	}
	return none
}

fn draw_shapes(mut screen vtk.Screen, text string, area vtk.Rect, fg int, bg int, options SlidePaint) {
	for line in text.split_into_lines() {
		if image := positioned_image(line, area) {
			if image.link.layer == .normal {
				image.draw(mut screen, fg, bg, options)
			}
			continue
		}
		shape := parse_shape(line, area, accent_on(bg)) or { continue }
		r := vtk.Rect{area.x + shape.a, area.y + shape.b, shape.c, shape.d}
		match shape.kind {
			'rect', 'square' {
				screen.frame(r, false, shape.color, bg)
			}
			'fillrect', 'fillellipse' {
				fields := line.fields()
				pattern := fields[6] or { '' }
				second := vtk.color_parse(fields[7] or { '' }) or { shape.color }
				draw_fill(mut screen, r, slide_fill(pattern, shape.color, second), shape.kind == 'fillellipse')
			}
			'line' {
				glyph := if shape.b == shape.d {
					`─`
				} else if shape.a == shape.c {
					`│`
				} else if (shape.c - shape.a) * (shape.d - shape.b) >= 0 {
					`\\`
				} else {
					`/`
				}
				screen.line(area.x + shape.a, area.y + shape.b, area.x + shape.c,
					area.y + shape.d, glyph, shape.color, bg)
			}
			'circle' {
				draw_circle(mut screen, area.x + shape.a, area.y + shape.b, shape.c, shape.color, bg)
			}
			else {}
		}
	}
}

fn draw_circle(mut screen vtk.Screen, cx int, cy int, radius int, color int, bg int) {
	if radius < 1 {
		return
	}
	mut x := radius
	mut y := 0
	mut err := 1 - radius
	for x >= y {
		points := [[x, y], [y, x], [-y, x], [-x, y], [-x, -y], [-y, -x], [y, -x], [x, -y]]
		for point in points {
			screen.put(cx + point[0], cy + point[1], `•`, color, bg, 0)
		}
		y++
		if err < 0 {
			err += 2 * y + 1
		} else {
			x--
			err += 2 * (y - x) + 1
		}
	}
}

fn chart_color(index int) int {
	return match index % 6 {
		0 { vtk.color_rgb(89, 173, 255) }
		1 { vtk.color_rgb(121, 201, 66) }
		2 { vtk.color_rgb(255, 209, 20) }
		3 { vtk.color_rgb(238, 96, 168) }
		4 { vtk.color_rgb(132, 61, 204) }
		else { vtk.color_rgb(255, 140, 0) }
	}
}

fn chart_row(line string) []string {
	text := line.trim_space()
	if text == '' {
		return []
	}
	sep := if text.contains('|') { '|' } else { ',' }
	mut cells := text.split(sep).map(it.trim_space())
	if cells.len > 0 && cells.first() == '' {
		cells.delete(0)
	}
	if cells.len > 0 && cells.last() == '' {
		cells.delete_last()
	}
	return cells
}

fn parse_chart(text string) ChartData {
	lines := text.split_into_lines().filter(it.trim_space() != '' && !it.trim_space().starts_with('#'))
	mut data := ChartData{ kind: 'columns' }
	if lines.len == 0 {
		return data
	}
	mut first := 0
	head := lines[0].trim_space()
	parts := head.split('|')
	kind := parts[0].trim_space().to_lower()
	if kind in ['columns', 'bars', 'lines'] {
		data.kind = kind
		if parts.len > 1 {
			data.title = parts[1].trim_space()
		}
		first = 1
	}
	mut rows := [][]string{}
	for i := first; i < lines.len; i++ {
		row := chart_row(lines[i])
		if row.len > 0 {
			rows << row
		}
	}
	if rows.len == 0 {
		return data
	}
	header := first < lines.len && lines[first].trim_space().starts_with('|')
	mut start_row := 0
	if header {
		data.labels = rows[0].clone()
		start_row = 1
	}
	if !header && rows.len > 0 && rows.all(it.len == 2) {
		data.names << 'Value'
		for row in rows {
			data.labels << row[0]
			value := strconv.atof64(row[1]) or { 0 }
			if data.series.len == 0 {
				data.series << []f64{}
			}
			data.series[0] << value
		}
		return data
	}
	mut max_values := 0
	for row in rows[start_row..] {
		if row.len < 2 {
			continue
		}
		data.names << if row[0] == '' { 'Series ${data.names.len + 1}' } else { row[0] }
		if data.names.len > chart_max_series {
			data.names.delete_last()
			break
		}
		mut values := []f64{}
		for cell in row[1..] {
			values << strconv.atof64(cell.trim_space()) or { 0 }
		}
		data.series << values
		max_values = math.max(max_values, values.len)
	}
	if data.labels.len == 0 {
		for i in 0 .. max_values {
			data.labels << '${i + 1}'
		}
	}
	return data
}

fn truncate_plain(text string, width int) string {
	if width <= 0 {
		return ''
	}
	mut out := ''
	mut used := 0
	for r in text.runes() {
		w := vtk.rune_width(r)
		if used + w > width { break }
		out += r.str()
		used += w
	}
	return out
}

fn draw_chart(mut screen vtk.Screen, area vtk.Rect, data ChartData, bg int, fg int, preview bool) {
	mut series := []vtk.ChartSeries{cap: data.series.len}
	for i, values in data.series {
		series << vtk.ChartSeries{
			name: data.names[i] or { '' }
			values: values
			color: chart_color(i)
		}
	}
	screen.draw_chart(area, &vtk.Chart{
		kind: match data.kind {
			'bars' { .bars }
			'lines' { .lines }
			else { .columns }
		}
		title: data.title
		labels: data.labels
		series: series
		fg: fg
		bg: bg
		axis_color: muted_on(bg)
		legend: !preview
	})
}

fn table_cells(line string) []string {
	mut text := line.trim_space()
	if text.starts_with('|') {
		text = text[1..]
	}
	if text.ends_with('|') {
		text = text[..text.len - 1]
	}
	return text.split('|').map(it.trim_space())
}

fn table_separator(line string) bool {
	cells := table_cells(line)
	if cells.len == 0 {
		return false
	}
	for cell in cells {
		core := cell.trim(':')
		if core.len < 3 || !core.bytes().all(it == `-`) {
			return false
		}
	}
	return true
}

fn draw_table(mut screen vtk.Screen, area vtk.Rect, lines []string, first int, bg int, fg int) int {
	header := table_cells(lines[first])
	columns := header.len
	if columns == 0 { return 0 }
	mut rows := [header]
	mut at := first + 2
	for at < lines.len {
		line := lines[at]
		if line.trim_space() == '' || !line.contains('|') {
			break
		}
		cells := table_cells(line)
		if cells.len == 0 {
			break
		}
		rows << cells
		at++
		if rows.len == 25 {
			break
		}
	}
	mut widths := []int{len: columns, init: 1}
	for row in rows {
		for c in 0 .. math.min(columns, row.len) {
			widths[c] = math.max(widths[c], vtk.text_width(vtk.markdown_plain(row[c])))
		}
	}
	available := math.max(1, area.w - columns - 1)
	mut total := 0
	for width in widths {
		total += width
	}
	if total > available {
		for c in 0 .. columns {
			widths[c] = math.max(1, widths[c] * available / total)
		}
	}
	bottom := area.y + area.h
	border := slide_dim()
	mut y := area.y
	for row_index, row in rows {
		if y >= bottom { break }
		header_row := row_index == 0
		divider := header_row && y + 1 < bottom
		attr := if header_row { vtk.bold } else { 0 }
		mut x := area.x
		for c, width in widths {
			screen.put(x, y, `│`, border, bg, 0)
			cell := row[c] or { '' }
			screen.markdown_text(vtk.Rect{x + 1, y, width, 1}, cell, fg, bg, attr)
			if divider {
				screen.put(x, y + 1, `┼`, border, bg, 0)
				screen.fill(vtk.Rect{x + 1, y + 1, width, 1}, `─`, border, bg)
			}
			x += width + 1
		}
		screen.put(x, y, `│`, border, bg, 0)
		if divider { screen.put(x, y + 1, `┼`, border, bg, 0) }
		y += if divider { 2 } else { 1 }
	}
	return at - first
}

fn fit_slide(area vtk.Rect) vtk.Rect {
	width := math.min(area.w, area.h * thumbnail_columns / thumbnail_rows)
	height := math.min(area.h, (width * thumbnail_rows + thumbnail_columns / 2) / thumbnail_columns)
	return vtk.Rect{area.x + (area.w - width) / 2, area.y + (area.h - height) / 2, width, height}
}

fn paint_workspace(mut c vtk.Ctl, mut screen vtk.Screen) {
	mut deck := c.context[Deck]() or { return }
	area := workspace_area(c)
	screen.fill(c.content_rect(), ` `, slide_dim(), vtk.color_rgb(38, 45, 59))
	slide := deck.slides[deck.current] or { return }
	drag := if c.has_mouse_capture() { deck.object_drag } else { none }
	edit := if preview := deck.image_preview {
		preview
	} else if active := drag {
		active.object.edit(slide.body, active.line)
	} else { ObjectEdit{slide.body, deck.selected_object} }
	mut paint := deck.slide_paint()
	if deck.image_preview == none {
		deck.workspace.inline_images.clear()
		paint.workspace = &deck.workspace
	}
	draw_slide(mut screen, area, edit.body, paint)
	if edit.index >= 0 && deck.image_preview == none {
		draw_object_selection(mut screen, slide_interior(area, true), edit, deck, drag)
	}
}

fn slide_interior(area vtk.Rect, presentation bool) vtk.Rect {
	inner := area.inset(vtk.Insets{left: 1, right: 1, top: 1, bottom: 1})
	if !presentation { return inner }
	pad_x := math.max(2, math.min(8, inner.w / 12))
	pad_y := math.max(0, math.min(2, inner.h / 16))
	return inner.inset(vtk.Insets{left: pad_x, right: pad_x, top: pad_y, bottom: pad_y})
}

fn draw_slide(mut screen vtk.Screen, area vtk.Rect, body string, options SlidePaint) {
	if area.w < 2 || area.h < 2 {
		return
	}
	old := screen.set_clip(area)
	style, content := split_slide_style(body)
	bg := style.bg()
	fg := if on_light_background(bg) { vtk.color_rgb(22, 32, 48) } else { slide_foreground() }
	frame_color := if options.selected || options.drag_target { accent_on(bg) } else { muted_on(bg) }
	screen.fill(area, ` `, fg, bg)
	if !options.presentation {
		screen.frame(area, options.selected || options.drag_target, frame_color, bg)
	}
	render_slide_body(mut screen, slide_interior(area, options.presentation), content, SlidePaint{
		...options
		title_font: style.title_font
		first_line: body[..body.len - content.len].count('\n')
	}, fg, bg)
	if options.presentation && options.pages > 0 {
		page := '${options.page} / ${options.pages}'
		width := vtk.text_width(page)
		screen.text(area.x + area.w - width - 2, area.y + area.h - 1, page, muted_on(bg), bg, 0)
	}
	screen.restore_clip(old)
}

fn render_slide_body(mut screen vtk.Screen, area vtk.Rect, body string, options SlidePaint, fg int, bg int) int {
	if area.w <= 0 || area.h <= 0 { return 0 }
	clip := screen.set_clip(area)
	defer { screen.restore_clip(clip) }
	lines := body.split_into_lines()
	mut front_images := []PositionedImage{}
	if body.contains('layer=') {
		for i in slide_shape_lines(lines) {
			image := positioned_image(lines[i], area) or { continue }
			match image.link.layer {
				.back { image.draw(mut screen, fg, bg, options) }
				.front { front_images << image }
				.normal {}
			}
		}
	}
	bottom := area.y + area.h
	mut y := area.y
	mut i := 0
	for i < lines.len {
		line := lines[i]
		trim := line.trim_space()
		if trim == '' {
			y++
			i++
			continue
		}
		mut fence := DeckFence{}
		if fence.code_line(trim) {
			directive := trim[fence.width..].trim_space()
			lang := directive.all_before(' ').to_lower()
			mut close := i + 1
			for close < lines.len {
				fence.code_line(lines[close].trim_space())
				if fence.marker == 0 { break }
				close++
			}
			content := if close > i + 1 { lines[i + 1..close].join('\n') } else { '' }
			if is_shape_fence(lang) {
				draw_shapes(mut screen, content, area, fg, bg, options)
			} else if lang == 'columns' {
				left, right := content.split_once('\n---\n') or { content, '' }
				gutter := if area.w > 16 { 3 } else { 1 }
				width := (area.w - gutter) / 2
				first := options.first_line + i + 1
				left_rows := render_slide_body(mut screen, vtk.Rect{area.x, y, width, bottom - y},
					left, SlidePaint{...options, first_line: first}, fg, bg)
				right_rows := render_slide_body(mut screen, vtk.Rect{area.x + width + gutter, y, area.w - width - gutter, bottom - y},
					right, SlidePaint{...options, first_line: first + left.count('\n') + 2}, fg, bg)
				y += math.max(left_rows, right_rows)
			} else if lang == 'chart' {
				data := parse_chart(directive[5..].trim_space() + '\n' + content)
				height := if options.preview { math.min(7, bottom - y) } else { math.min(16, bottom - y) }
				if height >= 3 {
					draw_chart(mut screen, vtk.Rect{area.x, y, area.w, height}, data, bg, fg,
						options.preview)
					y += height
				}
			} else if content != '' {
				for code in content.split_into_lines() {
					if y >= bottom {
						break
					}
					screen.fill(vtk.Rect{area.x, y, area.w, 1}, ` `, vtk.color_rgb(210, 220, 236),
						vtk.color_rgb(24, 29, 40))
					screen.text(area.x + 1, y, truncate_plain(code, math.max(1, area.w - 2)),
						vtk.color_rgb(210, 220, 236), vtk.color_rgb(24, 29, 40), 0)
					y++
				}
			}
			i = close + 1
			continue
		}
		if y >= bottom {
			i++
			continue
		}
		if link := image_line(line) {
			img := load_slide_image(link, options)
			limit := math.min(bottom - y, if options.preview { 4 } else { 18 })
			height := image_height(&img, area.w, limit, !options.preview && link.alt != '')
			bounds := draw_slide_image(mut screen, vtk.Rect{area.x, y, area.w, height}, link, &img, fg, bg, options.preview)
			if mut workspace := options.workspace {
				workspace.inline_images[options.first_line + i] = bounds
			}
			y += height
			i++
			continue
		}
		if trim.starts_with('#') {
			mut level := 0
			for level < trim.len && trim[level] == `#` {
				level++
			}
			if level <= 6 && level < trim.len && trim[level] == ` ` {
				text := trim[level + 1..]
				bounds := vtk.Rect{area.x, y, area.w, bottom - y}
				fixed := level == 1 && !options.auto_fit_titles
				mut rows := 0
				if level == 1 && options.title_font != .plain {
					rows = screen.markdown_block_text(bounds, text, fg, bg, options.title_font == .compact,
						font: options.title_font.block_font()
						fixed_size: fixed
					)
				}
				plain := rows == 0
				if plain {
					attr := vtk.bold | if level >= 3 { vtk.underline } else { 0 }
					rows = screen.markdown_text(bounds, text, fg, bg, attr,
						center: level == 1
						wrap: if fixed { vtk.TextWrapMode.word } else { vtk.TextWrapMode.none }
					)
				}
				y += math.max(1, rows)
				if level == 1 && plain && options.presentation && y < bottom {
					screen.fill(vtk.Rect{area.x + area.w / 3, y, math.max(1, area.w / 3), 1},
						`─`, accent_on(bg), bg)
					y++
				}
				i++
				continue
			}
		}
		if trim in ['---', '***', '___'] {
			screen.fill(vtk.Rect{area.x, y, area.w, 1}, `─`, muted_on(bg), bg)
			y++
			i++
			continue
		}
		if i + 1 < lines.len && line.contains('|') && table_separator(lines[i + 1]) {
			consumed := draw_table(mut screen, vtk.Rect{area.x, y, area.w, bottom - y}, lines,
				i, bg, fg)
			if consumed > 0 {
				y += math.min(consumed, bottom - y)
				i += math.max(1, consumed)
				continue
			}
		}
		mut text, mut prefix := trim, ''
		quote := trim.starts_with('> ') || trim == '>'
		if quote {
			text, prefix = trim[1..].trim_space(), '│ '
		} else if trim.starts_with('- [ ] ') || trim.starts_with('- [x] ') || trim.starts_with('- [X] ') {
			text = trim[6..]
			prefix = if trim[3] in [u8(`x`), u8(`X`)] { '☑ ' } else { '☐ ' }
		} else if trim.starts_with('- ') || trim.starts_with('* ') || trim.starts_with('+ ') {
			text, prefix = trim[2..], '• '
		} else if trim.len > 2 && trim[0].is_digit() {
			if dot := trim.index('. ') {
				if dot > 0 && dot < 4 {
					text, prefix = trim[dot + 2..], trim[..dot + 2]
				}
			}
		}
		if prefix != '' {
			screen.text(area.x, y, prefix, if quote { muted_on(bg) } else { accent_on(bg) }, bg, 0)
		}
		indent := vtk.text_width(prefix)
		rows := screen.markdown_text(vtk.Rect{area.x + indent, y, area.w - indent, bottom - y},
			text, if quote { muted_on(bg) } else { fg }, bg, if quote { vtk.italic } else { 0 }, wrap: .word)
		y += math.max(1, rows)
		i++
	}
	for image in front_images {
		image.draw(mut screen, fg, bg, options)
	}
	return math.min(area.h, y - area.y)
}

fn paint_thumbnail(mut c vtk.Ctl, mut screen vtk.Screen) {
	deck := c.context[Deck]() or { return }
	index := find_slide(deck, int(c.data))
	if index < 0 {
		return
	}
	slide := deck.slides[index]
	area := c.rect()
	selected := index == deck.current
	paint := SlidePaint{
		...deck.slide_paint()
		presentation: false
		preview:     true
		selected:    selected
		drag_target: deck.drag_id >= 0 && index == deck.drag_to
	}
	draw_slide(mut screen, area, slide.body, paint)
	label := ' ${index + 1}${if slide.hidden { ' · Hidden' } else { '' }} '
	style, _ := split_slide_style(slide.body)
	bg := style.bg()
	fg := if selected && !on_light_background(bg) { slide_warm() } else { muted_on(bg) }
	screen.text(area.x + 2, area.y, truncate_plain(label, area.w - 2), fg, bg, vtk.bold)
}

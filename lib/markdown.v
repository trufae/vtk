module vtk

import encoding.utf8
import math { max, min }

pub enum MarkdownMode {
	edit
	source
	read
	source_read
}

pub enum MarkdownLayout {
	continuous
	pages
	section
}

pub struct Markdown {
pub mut:
	layout           MarkdownLayout
	no_wrap          bool
	hide_status      bool
	ruler_top        bool
	ruler_left       bool
	tab_width        int = 4
	page_lines       int = 40
	column_width     int
	scrollbar_gap    int // Blank columns between the text and a visible scrollbar.
	section_at       int
	task_interactive bool = true
	show_image_source bool // Keep Markdown image lines editable with their paths and attributes visible.
	linkfn           ?fn (mut Ctl, string, mut App)
	context_menu_items ?fn (&Ctl, mut Ctl)
	styles           MarkdownStyles
mut:
	last_task  int = -1
	last_click i64
}

// vml: {"tag":"Markdown","defaults":{"text":"''"}}
pub fn markdown(text string) &Ctl {
	return &Ctl{ kind: .markdown, edit: new_edit(text), expand: true, focusable: true }
}

pub fn (c &Ctl) markdown_mode() MarkdownMode { return c.md_mode }

pub fn (mut c Ctl) set_markdown_mode(mode MarkdownMode) {
	if c.kind != .markdown || c.destroyed { return }
	c.md_mode = mode
	c.invalidate()
}

// is_readonly reports the effective edit lock, including Markdown's view modes.
pub fn (c &Ctl) is_readonly() bool {
	return c.readonly || c.md_mode in [.read, .source_read]
}

// Parsing and hit testing share the same source spans.
fn (c &Ctl) markdown_rows() []TextRow {
	rows, _ := c.markdown_rows_from(TextCheckpoint{})
	return rows
}

fn (c &Ctl) markdown_rows_from(resume TextCheckpoint) ([]TextRow, TextCheckpoint) {
	mut rows := []TextRow{}
	mut next := resume
	mut offset := resume.offset
	mut fence := resume.fence
	mut highlighter := resume.highlighter
	mut align := resume.align
	mut align_depth := resume.align_depth
	section_a, section_b := c.markdown_section_range()
	source := c.md_mode in [.source, .source_read]
	lines := c.text()[offset..].split('\n')
	mut index := 0
	for index < lines.len {
		line := lines[index]
		line_no := resume.line + index
		if index + 2 < lines.len {
			next = TextCheckpoint{offset, line_no, fence, align, align_depth, highlighter}
		}
		mut row := TextRow{ start: offset, end: offset + line.len, line: line_no }
		trim := line.trim_left(' ')
		indent := line.len - trim.len
		was_code := fence.marker != 0
		is_fence := fence.advance(trim, indent)
		if is_fence {
			highlighter = code_highlighter(if was_code { '' } else { trim[fence.length..] })
		}
		row.code = was_code || line.starts_with('\t') || line.starts_with('    ')
		if row.code && !is_fence { row.element = .code_block }
		mut heading_start, mut heading_end := 0, line.len
		if !row.code && !is_fence && indent <= 3 {
			level, start, end := markdown_heading(trim)
			if level > 0 {
				row.heading_level = level
				heading_start, heading_end = indent + start, indent + end
			}
		}
		if !source && !row.code && !is_fence {
			fence_align := markdown_align_open(line)
			if fence_align != .none
				&& (align_depth > 0 || markdown_align_closes(c.text(), offset + line.len + 1)) {
				if align_depth == 0 { align = fence_align }
				align_depth++
				offset += line.len + 1
				index++
				continue
			}
			if align_depth > 0 && trim.trim_space() == ':::' {
				align_depth--
				if align_depth == 0 { align = .none }
				offset += line.len + 1
				index++
				continue
			}
		}
		if !source && !row.code && !is_fence && row.heading_level == 0 {
			if table := parse_markdown_table(lines, index, offset, resume.line) {
				if offset >= section_a && offset <= section_b {
					rows << c.render_markdown_table(table)
				}
				for consumed in lines[index..index + table.lines] { offset += consumed.len + 1 }
				index += table.lines
				continue
			}
		}
		if source || (row.code && !is_fence) || (c.md.show_image_source && line.contains('![')) {
			row.glyphs = line_glyphs(line, offset, 0, -1)
			if row.heading_level > 1 {
				for i in indent .. indent + row.heading_level {
					row.glyphs[i] = Glyph{ ...row.glyphs[i], element: .heading_marker }
				}
			}
		} else if row.heading_level > 0 {
			if row.heading_level > 1 {
				markers_at := offset + indent
				marker_count := row.heading_level - 1
				for i in 0 .. marker_count {
					// The last visible marker covers the hidden hash as well.
					end := markers_at + i + 1 + int(i == marker_count - 1)
					row.glyphs << Glyph{r: `#`, at: markers_at + i, end: end, element: .heading_marker}
				}
				if heading_start < heading_end {
					row.glyphs << Glyph{r: ` `, at: markers_at + row.heading_level, end: offset + heading_start, element: .heading_marker}
				}
			}
			row.glyphs << inline_markdown(line[heading_start..heading_end], offset + heading_start, 0)
		} else if !is_fence {
			mut skip := 0
			if trim.starts_with('> ') {
				row.element = .quote
				skip = indent + 2
				row.glyphs << Glyph{ r: `│`, at: offset, end: offset + skip }
			}
			task := task_offset(line)
			if task >= 0 {
				row.glyphs << Glyph{ r: `[`, at: offset + task - 1, end: offset + task, task: offset + task }
				row.glyphs << Glyph{ r: rune(line[task]), at: offset + task, end: offset + task + 1, task: offset + task }
				row.glyphs << Glyph{ r: `]`, at: offset + task + 1, end: offset + task + 2, task: offset + task }
				row.glyphs << Glyph{ r: ` `, at: offset + task + 2, end: offset + task + 3 }
				skip = min(line.len, task + 3)
			} else if trim.starts_with('- ') || trim.starts_with('* ') || trim.starts_with('+ ') {
				row.glyphs << Glyph{ r: `•`, at: offset + indent, end: offset + indent + 1 }
				row.glyphs << Glyph{ r: ` `, at: offset + indent + 1, end: offset + indent + 2 }
				skip = indent + 2
			}
			if trim in ['---', '***', '___'] {
				row.glyphs = line_glyphs('────────────────', offset, 0, -1)
			} else {
				row.glyphs << inline_markdown(line[skip..], offset + skip, 0)
			}
		}
		if source && c.md.task_interactive {
			task := if !was_code && !is_fence && !row.code { task_offset(line) } else { -1 }
			if task >= 0 {
				for i, g in row.glyphs {
					if g.at >= offset + task - 1 && g.at <= offset + task + 1 {
						row.glyphs[i] = Glyph{ ...g, task: offset + task }
					}
				}
			}
		}
		if row.code && !is_fence {
			highlighter.highlight(line, mut row)
		} else if !is_fence {
			highlighter = code_highlighter('')
		}
		if align != .none && !row.code { row.align = align }
		if offset >= section_a && offset <= section_b { rows << row }
		if c.md.layout == .pages && (line_no + 1) % max(1, c.md.page_lines) == 0 {
			rows << TextRow{ start: offset + line.len, end: offset + line.len, line: line_no, glyphs: line_glyphs('──── Page ${(line_no + 1) / max(1, c.md.page_lines) + 1} ────', offset + line.len, 0, -1) }
		}
		offset += line.len + 1
		index++
	}
	if rows.len == 0 { rows << TextRow{ start: section_a, end: section_a } }
	return rows, next
}

fn (c &Ctl) markdown_section_range() (int, int) {
	if c.md.layout != .section { return 0, c.text().len }
	mut start, mut depth := 0, 0
	mut scanner := MarkdownHeadingScanner{text: c.text()}
	for {
		heading := scanner.next() or { break }
		if heading.offset <= c.md.section_at {
			start = heading.offset
			depth = heading.level
		} else if depth == 0 || heading.level <= depth {
			return start, heading.offset
		}
	}
	return start, c.text().len
}

fn line_glyphs(text string, offset int, attr int, task int) []Glyph {
	mut out := []Glyph{}
	mut i := 0
	for i < text.len {
		r, n := utf8.decode_rune_at(text, i)
		out << Glyph{ r: r, at: offset + i, end: offset + i + max(1, n), attr: attr, task: task }
		i += max(1, n)
	}
	return grapheme_glyphs(out)
}

struct MarkdownColor {
	at   int
	name string
	fg   int
}

// Accept only a single color declaration. Other HTML stays visible as text.
fn markdown_color(tag string, at int) ?MarkdownColor {
	key, raw := tag.split_once('=') or { return none }
	mut value := raw.trim_space()
	if value.len >= 2 && value[0] in [u8(`"`), u8(`'`)] && value[0] == value[value.len - 1] {
		value = value[1..value.len - 1].trim_space()
	}
	match key.trim_space() {
		'font color' { return MarkdownColor{at, 'font', color_parse(value)?} }
		'span style' {
			property, color := value.trim_right(';').split_once(':') or { return none }
			if property.trim_space() != 'color' { return none }
			return MarkdownColor{at, 'span', color_parse(color)?}
		}
		else { return none }
	}
}

fn inline_markdown(text string, offset int, initial_attr int) []Glyph {
	glyphs, unclosed := inline_glyphs(text, offset, initial_attr, [])
	if unclosed.len == 0 { return grapheme_glyphs(glyphs) }
	// Keep incomplete tags visible while editing, even if a closing tag
	// appears inside a code span or behind an escape.
	literal, _ := inline_glyphs(text, offset, initial_attr, unclosed)
	return grapheme_glyphs(literal)
}

fn inline_glyphs(text string, offset int, initial_attr int, literal []MarkdownColor) ([]Glyph, []MarkdownColor) {
	mut out := []Glyph{}
	mut skipped := 0
	mut i, mut attr := 0, initial_attr
	mut colors := []MarkdownColor{}
	mut color := ?int(none)
	for i < text.len {
		if text[i] == `<` {
			if close := text[i..].index('>') {
				tag := text[i + 1..i + close].to_lower()
				closing := tag.starts_with('/')
				name := if closing { tag[1..] } else { tag }
				if closing && colors.len > 0 && colors.last().name == name {
					colors.delete_last()
					color = if colors.len > 0 { ?int(colors.last().fg) } else { none }
					i += close + 1
					continue
				}
				if skipped < literal.len && literal[skipped].at == i {
					skipped++
				} else if span := markdown_color(tag, i) {
					colors << span
					color = span.fg
					i += close + 1
					continue
				}
				bit := match name {
					'u' { underline }
					's' { strikethrough }
					'b', 'strong' { bold }
					'em', 'i' { italic }
					else { 0 }
				}
				if bit != 0 {
					if closing { attr &= ~bit } else { attr |= bit }
					i += close + 1
					continue
				}
			}
		}
		if text[i] == `\\` && i + 1 < text.len {
			r, n := utf8.decode_rune_at(text, i + 1)
			out << Glyph{ r: r, at: offset + i + 1, end: offset + i + 1 + n, attr: attr, color: color }
			i += 1 + n
			continue
		}
		if text[i] == 96 {
			end, span_end := markdown_code_span(text, i)
			if span_end > i {
				mut opening := i
				for opening < text.len && text[opening] == 96 { opening++ }
				for glyph in line_glyphs(text[opening..end], offset + opening, attr, -1) {
					out << Glyph{ ...glyph, color: color, element: .inline_code }
				}
				i = span_end
				continue
			}
		}
		if i + 1 < text.len && text[i..i + 2] in ['**', '__', '~~'] {
			attr ^= if text[i] == `~` { strikethrough } else { bold }
			i += 2
			continue
		}
		if text[i] in [u8(`*`), u8(`_`)] {
			attr ^= italic
			i++
			continue
		}
		if text[i] == `[` {
			if close_rel := text[i + 1..].index('](') {
				close := i + 1 + close_rel
				if end_rel := text[close + 2..].index(')') {
					end := close + 2 + end_rel
					link_text := text[i + 1..close]
					link_text_at := offset + i + 1
					glyphs := if link_text.contains('<') { inline_markdown(link_text, link_text_at, attr) } else {
						line_glyphs(link_text, link_text_at, attr, -1)
					}
					for g in glyphs {
						out << Glyph{ ...g, color: if g.color != none { g.color } else { color }, link: text[close + 2..end] }
					}
					i = end + 1
					continue
				}
			}
		}
		r, n := utf8.decode_rune_at(text, i)
		out << Glyph{
			r:    r
			at:   offset + i
			end:  offset + i + max(1, n)
			attr: attr
			color: color
		}
		i += max(1, n)
	}
	return out, colors
}

fn task_offset(line string) int {
	trim := line.trim_left(' ')
	if line.starts_with('\t') || line.len - trim.len >= 4 { return -1 }
	if trim.len >= 6 && trim[0] in [u8(`-`), u8(`*`), u8(`+`)] && trim[1] == ` ` && trim[2] == `[` && trim[3] in [
		u8(` `),
		u8(`x`),
		u8(`X`),
	] && trim[4] == `]` && trim[5] == ` ` {
		return line.len - trim.len + 3
	}
	return -1
}

pub fn (mut c Ctl) toggle_task(at int) bool {
	if c.destroyed || c.kind != .markdown || !c.md.task_interactive { return false }
	c.sync_edit_view()
	mut edit := c.edit or { return false }
	text := edit.text
	rows := c.markdown_rows()
	mut task := -1
	for row in rows {
		if at >= row.start && at <= row.end && !row.code {
			rel := task_offset(text[row.start..row.end])
			if rel >= 0 { task = row.start + rel }
			break
		}
	}
	if task < 0 { return false }
	// Task interaction is the sole permitted mutation in a read-only view.
	// Keep that state and the selection intact while notifying observers.
	c.end_edit_group()
	after := if text[task] == ` ` { 'x' } else { ' ' }
	edit.undo << Change{task, text[task..task + 1], after, c.cursor, c.anchor, c.cursor}
	edit.redo = []
	c.update_edit_text(mut edit, text[..task] + after + text[task + 1..])
	c.fire()
	return true
}

// markdown_plain returns the visible text of one inline Markdown fragment.
pub fn markdown_plain(text string) string {
	if !text.contains_any('<[*_~`\\') { return text }
	return inline_markdown(text, 0, 0).map(glyph_text(it)).join('')
}

@[params]
pub struct MarkdownTextOptions {
pub:
	wrap   TextWrapMode
	center bool
}

// markdown_text draws one inline Markdown fragment and returns the rows used.
// Wrap after parsing so hidden syntax costs no columns and styles cross wraps.
pub fn (mut s Screen) markdown_text(area Rect, text string, fg int, bg int, attr int, options MarkdownTextOptions) int {
	if area.w <= 0 || area.h <= 0 { return 0 }
	glyphs := inline_markdown(text, 0, 0)
	mut start, mut row := 0, 0
	for start < glyphs.len && row < area.h {
		end := if options.wrap == .none { glyphs.len } else {
			text_wrap_end(glyphs, start, 0, area.w, 4, options.wrap)
		}
		line := glyphs[start..end]
		mut col := if options.center { max(0, (area.w - markdown_glyph_width(line)) / 2) } else { 0 }
		for g in line {
			if g.r == `\t` {
				col += 4 - col % 4
				continue
			}
			width := glyph_width(g)
			if col + width > area.w { break }
			style := if g.element == .inline_code || g.link != '' { g.attr | underline } else { g.attr }
			s.put_grapheme(area.x + col, area.y + row, glyph_text(g), width, g.color or { fg }, bg, style | attr)
			col += width
		}
		start = end
		row++
	}
	return row
}

// markdown_decorate applies inline delimiters to each selected line as one
// edit. Leave block markers and code fences intact.
pub fn (mut c Ctl) markdown_decorate(prefix string, suffix string) bool {
	if c.kind != .markdown || c.is_readonly() || c.destroyed { return false }
	c.sync_edit_view()
	a, b := c.selection()
	text := c.text()
	if a < 0 || b > text.len { return false }
	if a == b {
		if !c.replace_range(a, b, prefix + suffix) { return false }
		c.cursor = a + prefix.len
		return true
	}
	mut fence := MarkdownFence{}
	mut at := 0
	mut parts := []string{}
	mut copied := a
	for at < b {
		end := line_end(text, at)
		line := text[at..end]
		trim := line.trim_left(' ')
		indent := line.len - trim.len
		start := at
		at = end + 1
		if fence.advance(trim, indent) || fence.marker != 0 || end <= a || indent >= 4
			|| trim.starts_with('\t') || trim.starts_with('<!--') || trim.starts_with(':::') { continue }
		if trim in ['---', '***', '___'] { continue }
		mut left := start + indent
		mut right := start + line.trim_right(' \t\r').len
		level, title, stop := markdown_heading(trim)
		if level > 0 {
			right = left + stop
			left += title
		} else if trim.starts_with('![') {
			close := trim.index('](') or { continue }
			right = left + close
			left += 2
		} else if task_offset(line) >= 0 {
			left += 6
		} else if trim.len >= 2 && trim[0] in [u8(`-`), u8(`*`), u8(`+`), u8(`>`)] && trim[1] == ` ` {
			left += 2
		} else if trim.len > 2 && trim[0].is_digit() {
			if dot := trim.index('. ') {
				if dot > 0 && dot < 4 { left += dot + 2 }
			}
		}
		left, right = max(a, left), min(b, right)
		if left >= right { continue }
		cells := if line.contains('|') { markdown_cells(line, start) } else { []MarkdownCell{} }
		if cells.len > 0 {
			if _ := markdown_table_alignments(line) { continue }
			for cell in cells {
				from, to := max(left, cell.at), min(right, cell.end)
				if from >= to { continue }
				parts << text[copied..from] + prefix + text[from..to] + suffix
				copied = to
			}
		} else {
			parts << text[copied..left] + prefix + text[left..right] + suffix
			copied = right
		}
	}
	if parts.len == 0 { return false }
	parts << text[copied..b]
	if !c.replace_range(a, b, parts.join('')) { return false }
	if parts.len == 2 && copied == b { c.cursor = b + prefix.len }
	return true
}

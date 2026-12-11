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
		if source || (row.code && !is_fence) {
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

fn inline_markdown(text string, offset int, initial_attr int) []Glyph {
	mut out := []Glyph{}
	mut i, mut attr := 0, initial_attr
	for i < text.len {
		if text[i] == `<` {
			if close := text[i..].index('>') {
				tag := text[i + 1..i + close].to_lower()
				closing := tag.starts_with('/')
				name := if closing { tag[1..] } else { tag }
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
			out << Glyph{ r: r, at: offset + i + 1, end: offset + i + 1 + n, attr: attr }
			i += 1 + n
			continue
		}
		if text[i] == 96 {
			end, span_end := markdown_code_span(text, i)
			if span_end > i {
				mut opening := i
				for opening < text.len && text[opening] == 96 { opening++ }
				for glyph in line_glyphs(text[opening..end], offset + opening, attr, -1) {
					out << Glyph{ ...glyph, element: .inline_code }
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
					for g in line_glyphs(text[i + 1..close], offset + i + 1, attr, -1) {
						out << Glyph{ ...g, link: text[close + 2..end] }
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
		}
		i += max(1, n)
	}
	return grapheme_glyphs(out)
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

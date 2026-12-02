module vtk

pub struct MarkdownHeading {
pub:
	level  int
	offset int // Byte offset of the source line.
	text   string
}

// markdown_headings returns ATX headings in source order, excluding code blocks.
pub fn markdown_headings(text string) []MarkdownHeading {
	mut headings := []MarkdownHeading{}
	mut scanner := MarkdownHeadingScanner{ text: text }
	for {
		heading := scanner.next() or { break }
		headings << heading
	}
	return headings
}

struct MarkdownHeadingScanner {
	text string
mut:
	offset int
	fence  MarkdownFence
}

fn (mut scanner MarkdownHeadingScanner) next() ?MarkdownHeading {
	for scanner.offset < scanner.text.len {
		offset := scanner.offset
		end := markdown_line_end(scanner.text, offset)
		scanner.offset = end + 1
		line := scanner.text[offset..end]
		trim := line.trim_left(' ')
		indent := line.len - trim.len
		was_code := scanner.fence.marker != 0
		if scanner.fence.advance(trim, indent) || was_code || indent > 3 { continue }
		level, start, stop := markdown_heading(trim)
		if level > 0 {
			return MarkdownHeading{level, offset, trim[start..stop]}
		}
	}
	return none
}

// Return the heading level and the byte range of its title within a line
// whose leading spaces have already been removed.
fn markdown_heading(trim string) (int, int, int) {
	mut level := 0
	for level < trim.len && trim[level] == `#` { level++ }
	if level == 0 || level > 6 || (level < trim.len && trim[level] !in [` `, `\t`, `\r`]) {
		return 0, 0, 0
	}
	mut start := level
	for start < trim.len && trim[start] in [` `, `\t`, `\r`] { start++ }
	mut end := trim.trim_right(' \t\r').len
	mut closing := end
	for closing > start && trim[closing - 1] == `#` { closing-- }
	if closing < end && trim[closing - 1] in [` `, `\t`] {
		end = trim[..closing].trim_right(' \t').len
	}
	return level, start, if end < start { start } else { end }
}

struct MarkdownFence {
mut:
	marker u8
	length int
}

// Advance past an opening or closing fence and leave any mismatched fence as code.
fn (mut fence MarkdownFence) advance(trim string, indent int) bool {
	if indent > 3 || trim.len < 3 || trim[0] !in [u8(96), u8(`~`)] { return false }
	marker := trim[0]
	mut length := 1
	for length < trim.len && trim[length] == marker { length++ }
	if length < 3 { return false }
	if fence.marker == 0 {
		fence.marker = marker
		fence.length = length
		return true
	}
	if marker != fence.marker || length < fence.length || trim[length..].trim_space() != '' {
		return false
	}
	fence = MarkdownFence{}
	return true
}

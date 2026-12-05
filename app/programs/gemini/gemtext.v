module gemini

import strings

fn clean_text(text string) string {
	return text.replace('\r\n', '\n').runes().filter(it == `\n` || it == `\t`
		|| (it >= 32 && (it < 127 || it >= 160))).string()
}

fn markdown_text(text string) string {
	return text.replace_each(['\\', '\\\\', '*', '\\*', '_', '\\_', '~', '\\~', '`', '\\`', '[',
		'\\[', '<', '\\<', '|', '\\|', '#', '\\#', '>', '\\>', '-', '\\-', '+', '\\+', ':', '\\:'])
}

// Store link destinations separately so Markdown delimiters cannot alter a URI.
fn gemini2markdown(source string) (string, []string) {
	lines := clean_text(source).split_into_lines()
	mut output := strings.new_builder(source.len)
	mut links := []string{}
	mut i := 0
	for i < lines.len {
		line := lines[i]
		i++
		if line.starts_with('```') {
			start := i
			mut ticks := 3
			for i < lines.len && !lines[i].starts_with('```') {
				code := lines[i].trim_left(' ')
				run := code.len - code.trim_left('`').len + 1
				if run > ticks { ticks = run }
				i++
			}
			fence := '`'.repeat(ticks)
			output.writeln(fence + 'text')
			for code in lines[start..i] { output.writeln(code) }
			output.writeln(fence)
			if i < lines.len { i++ }
			continue
		}
		if line.starts_with('=>') {
			target := line[2..].trim_space()
			if target != '' {
				space := target.index_any(' \t')
				url := if space < 0 { target } else { target[..space] }
				label := target[url.len..].trim_space()
				caption := if label == '' { url } else { label }
				output.writeln('[${caption.replace('](', '] (')}](${links.len})')
				links << url
				continue
			}
		}
		if line.starts_with('#') {
			level := line.len - line.trim_left('#').len
			if level <= 3 {
				output.writeln('${line[..level]} ${markdown_text(line[level..].trim_space())}')
				continue
			}
		}
		if line.starts_with('* ') {
			output.writeln('- ' + markdown_text(line[2..]))
		} else if line.starts_with('>') {
			output.writeln('> ' + markdown_text(line[1..].trim_left(' ')))
		} else {
			output.writeln(markdown_text(line))
		}
	}
	return output.str(), links
}

module manpages

// The mdoc mappings follow radare2's man_read, with additional man macros for
// pages that use the traditional roff dialect.
// https://github.com/radareorg/radare2/blob/68186657b0/libr/core/r/shell.inc.c
struct ManMarkdown {
mut:
	lines       []string
	line        string
	name        string
	synopsis    bool
	literal     int
	skip_to     string
	table       bool
	table_setup bool
	join_next   bool
	tag_next    bool
	lists       []ManList
}

struct ManList {
	tagged  bool
	ordered bool
mut:
	item int
}

fn (mut doc ManMarkdown) flush() {
	if doc.line != '' {
		doc.lines << doc.line.trim_right(' ')
		doc.line = ''
	}
	doc.join_next = false
}

fn (mut doc ManMarkdown) paragraph() {
	doc.flush()
	if doc.lines.len > 0 && doc.lines.last() != '' { doc.lines << '' }
}

fn (mut doc ManMarkdown) append(text string) {
	if text == '' { return }
	if doc.line != '' && !doc.join_next && !closing_punctuation.contains(text) { doc.line += ' ' }
	doc.line += text
	doc.join_next = false
	if doc.tag_next {
		doc.line += ' —'
		doc.tag_next = false
	}
}

fn (mut doc ManMarkdown) list_item(label string, marker string) {
	doc.flush()
	doc.line = marker + ' '
	doc.join_next = true
	doc.append(label)
}

fn (mut doc ManMarkdown) literal_line(text string) {
	doc.lines << '    ' + roff_text(text, false)
}

fn (mut doc ManMarkdown) request(macro string, args string) {
	words := roff_arguments(args)
	match macro {
		'TH', 'Dt' {
			if words.len > 0 && doc.name == '' { doc.name = words[0].to_lower() }
		}
		'SH', 'Sh', 'SS', 'Ss' {
			doc.paragraph()
			doc.tag_next = false
			heading := roff_text(words.join(' '), true)
			if macro in ['SH', 'Sh'] { doc.synopsis = heading.to_upper() == 'SYNOPSIS' }
			doc.line = if macro in ['SH', 'Sh'] { '## ' + heading } else { '### ' + heading }
			doc.paragraph()
		}
		'P', 'PP', 'LP', 'Pp', 'sp', 'RS', 'RE' { doc.paragraph() }
		'br', 'SY', 'YS' {
			doc.flush()
			if macro == 'SY' { doc.append(code_span(roff_text(args, false))) }
		}
		'Bl' {
			doc.paragraph()
			doc.lists << ManList{
				tagged: words.any(it in ['-tag', '-hang', '-ohang', '-inset', '-diag'])
				ordered: '-enum' in words
			}
		}
		'El' {
			doc.paragraph()
			if doc.lists.len > 0 { doc.lists.delete_last() }
		}
		'It' {
			mut marker := '-'
			mut label := mdoc_inline(words, doc.name, 0)
			if doc.lists.len > 0 {
				mut list := &doc.lists[doc.lists.len - 1]
				list.item++
				if list.ordered { marker = '${list.item}.' }
				if list.tagged && label != '' { label += ' —' }
			}
			doc.list_item(label, marker)
		}
		'TP', 'TQ' {
			doc.list_item('', '-')
			doc.tag_next = true
		}
		'IP' {
			tag := roff_text(words[0] or { '' }, true)
			doc.list_item(if tag in ['', '•', '-'] { '' } else { tag + ' —' }, '-')
		}
		'HP' { doc.paragraph() }
		'Bd', 'nf', 'EX', 'Vb' {
			doc.paragraph()
			if macro != 'Bd' || words.any(it in ['-literal', '-unfilled']) { doc.literal++ }
		}
		'Ed', 'fi', 'EE', 'Ve' {
			doc.paragraph()
			if doc.literal > 0 { doc.literal-- }
		}
		'Dl' {
			doc.paragraph()
			doc.literal_line(words.join(' '))
			doc.paragraph()
		}
		'D1' {
			doc.flush()
			doc.append(mdoc_inline(words, doc.name, 0))
			doc.flush()
		}
		'B', 'I', 'BR', 'BI', 'IB', 'IR', 'RB', 'RI', 'SM', 'SB' {
			doc.append(man_fonts(macro, words))
		}
		'OP' { doc.append('[' + man_fonts('BI', [words[0] or { '' }, ' ' + (words[1] or { '' })]) + ']') }
		'Nd' { doc.append('— ' + roff_text(words.join(' '), true)) }
		'TS' {
			doc.paragraph()
			doc.table, doc.table_setup = true, true
		}
		'de', 'am', 'ig' {
			marker_index := if macro == 'ig' { 0 } else { 1 }
			doc.skip_to = words[marker_index] or { '.' }
		}
		'UR', 'MT' {
			// Keep the address visible and preserve the label on following lines.
			doc.append(code_span(roff_text(words[0] or { '' }, false)))
		}
		'UE', 'ME' { doc.append(roff_text(args, true)) }
		'Rs', 'Re' { doc.paragraph() }
		'%A', '%B', '%D', '%I', '%J', '%N', '%O', '%P', '%Q', '%R', '%T', '%U', '%V' {
			doc.append(roff_text(words.join(' '), true))
		}
		else {
			if macro !in mdoc_macros { return }
			if macro == 'Nm' {
				if doc.name == '' && words.len > 0 { doc.name = words[0] }
				if doc.synopsis { doc.flush() }
			}
			if doc.synopsis && macro in ['Ft', 'In'] { doc.flush() }
			mut tokens := [macro]
			tokens << words
			doc.append(mdoc_inline(tokens, doc.name, 0))
			if doc.synopsis && macro in ['Fn', 'In', 'Fd'] { doc.flush() }
		}
	}
}

// man_to_markdown converts source lines without executing roff requests.
fn man_to_markdown(source string, name string) string {
	mut doc := ManMarkdown{name: name}
	for raw in source.split_into_lines() {
		line := raw.trim_right('\r')
		macro, args := roff_request(line)
		if doc.skip_to != '' {
			if doc.skip_to == macro { doc.skip_to = '' }
			continue
		}
		if doc.table {
			if macro == 'TE' {
				doc.table = false
				doc.paragraph()
			} else if doc.table_setup {
				if line.ends_with('.') { doc.table_setup = false }
			} else {
				doc.literal_line(line.replace('\t', '  '))
			}
			continue
		}
		if doc.literal > 0 && macro in ['', 'B', 'I', 'BR', 'BI', 'IB', 'IR', 'RB', 'RI'] {
			doc.literal_line(if macro == '' { line } else { roff_arguments(args).join(' ') })
		} else if macro != '' {
			doc.request(macro, args)
		} else if line.trim_space() == '' {
			doc.paragraph()
		} else {
			doc.append(roff_text(line.trim_space(), true))
			doc.join_next = line.ends_with(r'\c')
		}
	}
	doc.flush()
	return doc.lines.join('\n').trim_right('\n')
}

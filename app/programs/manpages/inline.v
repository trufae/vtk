module manpages

import strings

fn roff_request(line string) (string, string) {
	if line == '' || line[0] !in [u8(`.`), u8(`'`)] { return '', '' }
	request := line[1..].trim_left(' \t')
	end := request.index_any(' \t')
	if end < 0 { return request, '' }
	return request[..end], request[end..].trim_left(' \t')
}

// Roff quotes group words, including empty arguments in alternating fonts.
fn roff_arguments(text string) []string {
	mut args := []string{}
	mut i := 0
	for i < text.len {
		if text[i] in [` `, `\t`] {
			i++
			continue
		}
		if text[i..].starts_with(r'\"') { break }
		quoted := text[i] == `"`
		if quoted { i++ }
		start := i
		for i < text.len {
			if text[i] == `\\` && i + 1 < text.len {
				i += 2
				continue
			}
			if (quoted && text[i] == `"`) || (!quoted && text[i] in [` `, `\t`]) { break }
			i++
		}
		args << text[start..i]
		if quoted && i < text.len { i++ }
	}
	return args
}

fn markdown_byte(mut out strings.Builder, ch u8) {
	if ch in [`\\`, `*`, `_`, `~`, `[`, `<`, `#`, u8(96)] { out.write_u8(`\\`) }
	out.write_u8(ch)
}

const roff_characters = {
	'em': '—', 'en': '–', 'hy': '-', 'mi': '−', 'aq': "'", 'dq': '"', 'lq': '“', 'rq': '”', 'oq': '‘',
	'cq': '’', 'bu': '•', 'co': '©', 'rg': '®', 'tm': '™', 'rs': r'\', 'ti': '~',
	'pl': '+', 'lt': '<', 'gt': '>', 'le': '≤', 'ge': '≥', 'ne': '≠', 'or': '|',
	'ba': '|', 'ua': '↑', 'da': '↓', 'la': '←', 'ra': '→'
}

fn roff_text(text string, markup bool) string {
	mut out := strings.new_builder(text.len)
	mut i := 0
	mut font := ''
	mut previous := ''
	for i < text.len {
		ch := text[i]
		i++
		if ch != `\\` || i == text.len {
			if ch < 32 && ch != `\t` { continue }
			if markup { markdown_byte(mut out, ch) } else { out.write_u8(ch) }
			continue
		}
		escape := text[i]
		i++
		mut value := ''
		match escape {
			`"`, `#` { break }
			`&`, `c`, `%`, `/`, `^`, `|`, `)` {}
			` `, `~`, `0` { value = ' ' }
			`e`, `\\` { value = r'\' }
			`(`, `[`, `f`, `*`, `n`, `m` {
				mut name := ''
				if i < text.len {
					match true {
						escape == `[` || (escape != `(` && text[i] == `[`) {
							if escape != `[` { i++ }
							end := text.index_after(']', i) or { break }
							name = text[i..end]
							i = end + 1
						}
						escape == `(` || text[i] == `(` {
							if escape != `(` { i++ }
							end := if i + 2 < text.len { i + 2 } else { text.len }
							name = text[i..end]
							i = end
						}
						else {
							name = text[i..i + 1]
							i++
						}
					}
				}
				if escape in [`(`, `[`, `*`] {
					value = roff_characters[name] or { name }
				} else if escape == `f` && markup {
					if font != '' { out.write_string('</${font}>') }
					next := match name {
						'B', 'BI', 'CB', '3' { 'b' }
						'I', 'CI', '2' { 'i' }
						'P', '' { previous }
						else { '' }
					}
					previous, font = font, next
					if font != '' { out.write_string('<${font}>') }
				}
			}
			`s` {
				if i < text.len && text[i] in [`+`, `-`] { i++ }
				for i < text.len && text[i].is_digit() { i++ }
			}
			else {
				if markup { markdown_byte(mut out, escape) } else { out.write_u8(escape) }
			}
		}
		if markup {
			for byte in value { markdown_byte(mut out, byte) }
		} else {
			out.write_string(value)
		}
	}
	if font != '' { out.write_string('</${font}>') }
	return out.str()
}

fn code_span(text string) string {
	if text == '' { return '' }
	mut fence := '`'
	for text.contains(fence) { fence += '`' }
	if text.starts_with('`') || text.ends_with('`') { return fence + ' ' + text + ' ' + fence }
	return fence + text + fence
}

fn man_fonts(macro string, args []string) string {
	mut out := strings.new_builder(40)
	for i, arg in args {
		if i > 0 && macro in ['B', 'I', 'SM', 'SB'] { out.write_u8(` `) }
		font := if macro == 'SB' { `B` } else if macro == 'SM' { `R` } else { macro[i % macro.len] }
		value := roff_text(arg, true)
		if value == '' { continue }
		out.write_string(match font {
			`B` { '**${value}**' }
			`I` { '*${value}*' }
			else { value }
		})
	}
	return out.str()
}

const mdoc_macros = ['Ad', 'An', 'Aq', 'Ar', 'At', 'Bsx', 'Bx', 'Cd', 'Cm', 'Dv', 'Dx', 'Em',
	'Er', 'Ev', 'Fa', 'Fd', 'Fl', 'Fn', 'Fo', 'Ft', 'Fx', 'Ic', 'In', 'Lb', 'Li', 'Lk', 'Ms',
	'Mt', 'Nm', 'No', 'Ns', 'Nx', 'Op', 'Ox', 'Pa', 'Pf', 'Pq', 'Ql', 'Sq', 'Dq', 'St', 'Sy',
	'Tn', 'Ux', 'Va', 'Vt', 'Xr']

const closing_punctuation = ['.', ',', ':', ';', '!', '?', ')', ']', '}']

fn mdoc_inline(tokens []string, name string, depth int) string {
	if depth > 16 { return roff_text(tokens.join(' '), true) }
	mut out := strings.new_builder(48)
	mut join_next := true
	mut i := 0
	for i < tokens.len {
		token := tokens[i]
		i++
		if token == 'Ns' {
			join_next = true
			continue
		}
		if token in closing_punctuation {
			out.write_string(token)
			join_next = false
			continue
		}
		mut end := i
		mut value := ''
		if token in ['Op', 'Aq', 'Pq', 'Ql', 'Sq', 'Dq'] {
			end = tokens.len
			for end > i && tokens[end - 1] in closing_punctuation { end-- }
			inner := mdoc_inline(tokens[i..end], name, depth + 1)
			open, close := match token {
				'Op' { '[', ']' }
				'Aq' { '<', '>' }
				'Pq' { '(', ')' }
				'Dq' { '“', '”' }
				else { '‘', '’' }
			}
			value = open + inner + close
		} else if token in mdoc_macros {
			for end < tokens.len && tokens[end] !in mdoc_macros && tokens[end] !in closing_punctuation { end++ }
			// A prefix attaches to whatever follows its first argument.
			if token == 'Pf' && end > i + 1 { end = i + 1 }
			value = mdoc_value(token, tokens[i..end], name)
		} else {
			value = roff_text(token, true)
		}
		if value != '' {
			if !join_next { out.write_u8(` `) }
			out.write_string(value)
			join_next = token == 'Pf' || token in ['(', '[', '{']
		}
		i = end
	}
	return out.str()
}

fn mdoc_value(macro string, args []string, name string) string {
	arg := args.join(' ')
	plain := roff_text(arg, false)
	match macro {
		'Nm' { return code_span(if plain == '' { name } else { plain }) }
		'Fl' {
			if args.len == 0 { return code_span('-') }
			return args.map(code_span('-' + roff_text(it, false))).join(' ')
		}
		'Ar' { return code_span(if plain == '' { 'file …' } else { plain }) }
		'Xr' {
			if args.len < 2 { return code_span(plain) }
			return code_span(roff_text(args[0], false) + '(' + args[1] + ')')
		}
		'Fn' {
			if args.len == 0 { return '' }
			return code_span(roff_text(args[0], false) + '(' + roff_text(args[1..].join(', '), false) + ')')
		}
		'In' { return code_span('#include <' + plain + '>') }
		'Em', 'Ft' { return '*${roff_text(arg, true)}*' }
		'Sy', 'Ms' { return '**${roff_text(arg, true)}**' }
		'Ad', 'Cd', 'Cm', 'Dv', 'Er', 'Ev', 'Fa', 'Fd', 'Fo', 'Ic', 'Li', 'Mt', 'Pa', 'Va', 'Vt' {
			return code_span(plain)
		}
		'At', 'Bsx', 'Bx', 'Dx', 'Fx', 'Nx', 'Ox', 'Ux' {
			system := match macro {
				'At' { 'AT&T UNIX' }
				'Bsx' { 'BSD/OS' }
				'Bx' { 'BSD' }
				'Dx' { 'DragonFly' }
				'Fx' { 'FreeBSD' }
				'Nx' { 'NetBSD' }
				'Ox' { 'OpenBSD' }
				else { 'UNIX' }
			}
			return if plain == '' { system } else { system + ' ' + plain }
		}
		else { return roff_text(arg, true) }
	}
}

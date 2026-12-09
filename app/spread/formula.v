module spread

import math
import strconv

const formula_functions = ['SUM', 'AVG', 'AVERAGE', 'MIN', 'MAX', 'COUNT']

fn formula_suggestions(text string) (string, []string) {
	if !text.starts_with('=') { return '', []string{} }
	mut start := text.len
	for start > 1 && reference_letter(text[start - 1]) { start-- }
	if text[start - 1] !in [`=`, `+`, `-`, `*`, `/`, `(`, `,`, ` `] { return '', []string{} }
	prefix := text[start..].to_upper()
	return prefix, formula_functions.filter(it.starts_with(prefix))
}

struct Formula {
	sheet &Sheet
	text string
mut:
	pos int
	depth int
	visiting map[string]bool
}

fn (mut p Formula) space() { for p.pos < p.text.len && p.text[p.pos] in [` `, `\t`] { p.pos++ } }

fn (mut p Formula) take(ch u8) bool {
	p.space()
	if p.pos < p.text.len && p.text[p.pos] == ch { p.pos++; return true }
	return false
}

fn (mut p Formula) expression() !f64 {
	mut value := p.product()!
	for {
		if p.take(`+`) { value += p.product()! }
		else if p.take(`-`) { value -= p.product()! }
		else { return value }
	}
	return value
}

fn (mut p Formula) product() !f64 {
	mut value := p.factor()!
	for {
		if p.take(`*`) { value *= p.factor()! }
		else if p.take(`/`) {
			right := p.factor()!
			if right == 0 { return error('#DIV/0!') }
			value /= right
		} else { return value }
	}
	return value
}

fn (mut p Formula) factor() !f64 {
	p.space()
	p.depth++
	defer { p.depth-- }
	if p.depth > 128 { return error('#DEPTH!') }
	if p.take(`+`) { return p.factor()! }
	if p.take(`-`) { return -p.factor()! }
	if p.take(`(`) {
		value := p.expression()!
		if !p.take(`)`) { return error('#SYNTAX!') }
		return value
	}
	if p.text[p.pos..].starts_with('#REF!') { return error('#REF!') }
	start := p.pos
	for p.pos < p.text.len && reference_letter(p.text[p.pos]) { p.pos++ }
	if p.pos > start {
		name := p.text[start..p.pos].to_upper()
		if p.take(`(`) { return p.function(name)! }
		p.pos = start
	}
	if p.pos < p.text.len && (reference_letter(p.text[p.pos]) || p.text[p.pos] in [u8(39), `$`]) {
		reference := parse_reference(p.text, p.pos)!
		p.pos = reference.end
		mut sheet := p.sheet.reference_sheet(reference.sheet_name)!
		return sheet.number(reference.row, reference.column, mut p.visiting)!
	}
	for p.pos < p.text.len && ((p.text[p.pos] >= `0` && p.text[p.pos] <= `9`) || p.text[p.pos] == `.`) { p.pos++ }
	if p.pos < p.text.len && p.text[p.pos] in [`e`, `E`] {
		p.pos++
		if p.pos < p.text.len && p.text[p.pos] in [`+`, `-`] { p.pos++ }
		for p.pos < p.text.len && p.text[p.pos] >= `0` && p.text[p.pos] <= `9` { p.pos++ }
	}
	if start == p.pos { return error('#SYNTAX!') }
	return strconv.atof64(p.text[start..p.pos], allow_overflow: true) or { return error('#SYNTAX!') }
}

fn (mut p Formula) function(name string) !f64 {
	if name !in formula_functions { return error('#NAME?') }
	mut values := []f64{}
	if !p.take(`)`) {
		for {
			start := p.pos
			mut is_range := false
			if first := parse_reference(p.text, start) {
				p.pos = first.end
				if p.take(`:`) {
					p.space()
					last := parse_reference(p.text, p.pos)!
					p.pos = last.end
					mut sheet := p.sheet.reference_sheet(first.sheet_name)!
					if last.sheet_name != '' && p.sheet.reference_sheet(last.sheet_name)! != sheet { return error('#REF!') }
					if math.max(first.row, last.row) >= sheet.data.cells.len || math.max(first.column, last.column) >= sheet.columns() { return error('#REF!') }
					for r in math.min(first.row, last.row) .. math.max(first.row, last.row) + 1 {
						for c in math.min(first.column, last.column) .. math.max(first.column, last.column) + 1 {
							raw := sheet.raw(r, c).trim_space()
							if raw == '' { continue }
							if !raw.starts_with('=') { strconv.atof64(raw) or { continue } }
							values << sheet.number(r, c, mut p.visiting)!
						}
					}
					is_range = true
				}
			}
			if !is_range { p.pos = start; values << p.expression()! }
			if p.take(`)`) { break }
			if !p.take(`,`) { return error('#SYNTAX!') }
		}
	}
	if name == 'COUNT' { return f64(values.len) }
	if values.len == 0 { return if name == 'SUM' { f64(0) } else { return error('#DIV/0!') } }
	mut result := if name in ['MIN', 'MAX'] { values[0] } else { f64(0) }
	for value in values {
		result = match name {
			'MIN' { if value < result { value } else { result } }
			'MAX' { if value > result { value } else { result } }
			else { result + value }
		}
	}
	return if name in ['AVG', 'AVERAGE'] { result / values.len } else { result }
}


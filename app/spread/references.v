module spread

struct CellReference {
	sheet_name string
	row int
	column int
	fixed_row bool
	fixed_column bool
	address_start int
	end int
}

fn reference_letter(ch u8) bool {
	return (ch >= `A` && ch <= `Z`) || (ch >= `a` && ch <= `z`)
}

fn reference_digit(ch u8) bool { return ch >= `0` && ch <= `9` }

fn reference_word(ch u8) bool {
	return reference_letter(ch) || reference_digit(ch) || ch == `_` || ch == `.`
}

fn parse_reference(text string, start int) !CellReference {
	mut pos := start
	mut name := ''
	if pos < text.len && text[pos] == 39 {
		pos++
		name_start := pos
		for pos < text.len {
			if text[pos] == 39 {
				if pos + 1 < text.len && text[pos + 1] == 39 { pos += 2; continue }
				break
			}
			pos++
		}
		if pos + 1 >= text.len || pos == name_start || text[pos + 1] != `!` { return error('#REF!') }
		name = text[name_start..pos].replace("''", "'")
		pos += 2
	} else {
		for pos < text.len && reference_word(text[pos]) { pos++ }
		if pos > start && pos < text.len && text[pos] == `!` {
			name = text[start..pos]
			pos++
		} else {
			pos = start
		}
	}
	address_start := pos
	fixed_column := pos < text.len && text[pos] == `$`
	if fixed_column { pos++ }
	letters := pos
	for pos < text.len && reference_letter(text[pos]) { pos++ }
	if pos == letters { return error('#REF!') }
	last_letter := pos
	fixed_row := pos < text.len && text[pos] == `$`
	if fixed_row { pos++ }
	digits := pos
	for pos < text.len && reference_digit(text[pos]) { pos++ }
	if pos == digits || (pos < text.len && reference_word(text[pos])) { return error('#REF!') }
	row, column := cell_address(text[letters..last_letter] + text[digits..pos])!
	return CellReference{
		sheet_name: name
		row: row
		column: column
		fixed_row: fixed_row
		fixed_column: fixed_column
		address_start: address_start
		end: pos
	}
}

fn (sheet &Sheet) reference_sheet(name string) !&Sheet {
	if name == '' || name.to_lower() == sheet.data.name.to_lower() { return sheet }
	if directory := sheet.directory {
		for member in directory.sheets {
			if member.data.name.to_lower() == name.to_lower() { return member }
		}
	}
	return error('#REF!')
}

fn translate_formula(text string, row_offset int, column_offset int) string {
	if row_offset == 0 && column_offset == 0 { return text }
	return rewrite_formula(text, ReferenceMovement{row_offset: row_offset, column_offset: column_offset})
}

struct ReferenceMovement {
	row_offset int
	column_offset int
	insert_at int = -1
	insert_column bool
	local bool
	sheet_name string
}

fn rewrite_formula(text string, movement ReferenceMovement) string {
	if !text.trim_space().starts_with('=') { return text }
	mut out := ''
	mut copied := 0
	mut pos := 0
	mut previous := CellReference{}
	mut lower_sheet := if movement.insert_at >= 0 { movement.sheet_name.to_lower() } else { '' }
	for pos < text.len {
		ch := text[pos]
		// A reference starts at a token boundary so exponents such as 1E10
		// and names such as FIELD_A1 keep their original spelling.
		if (reference_letter(ch) || ch in [u8(39), `$`]) && (pos == 0 || !reference_word(text[pos - 1])) {
			if reference := parse_reference(text, pos) {
				mut next := reference.end
				for next < text.len && text[next] in [` `, `\t`] { next++ }
				if next >= text.len || text[next] != `(` {
					mut row, mut column := reference.row, reference.column
					if movement.insert_at < 0 {
						if !reference.fixed_row { row += movement.row_offset }
						if !reference.fixed_column { column += movement.column_offset }
					} else {
						inherited := reference.sheet_name == '' && previous.end > 0
							&& text[previous.end..pos].trim_space() == ':'
						name := if inherited { previous.sheet_name } else { reference.sheet_name }
						target := if name == '' { movement.local } else { name.to_lower() == lower_sheet }
						if target && movement.insert_column && column >= movement.insert_at { column++ }
						if target && !movement.insert_column && row >= movement.insert_at { row++ }
					}
					previous = reference
					if row == reference.row && column == reference.column {
						pos = reference.end
						continue
					}
					out += text[copied..pos]
					if row < 0 || row >= max_rows || column < 0 || column >= max_columns {
						out += '#REF!'
					} else {
						out += text[pos..reference.address_start]
						if reference.fixed_column { out += '$' }
						out += column_name(column)
						if reference.fixed_row { out += '$' }
						out += (row + 1).str()
					}
					copied = reference.end
					pos = reference.end
					continue
				}
			}
		}
		pos++
	}
	return out + text[copied..]
}

module vtk

fn test_markdown_block_text_draws_mixed_case_and_inline_color() {
	mut screen := Screen{}
	screen.resize(7, 3)
	area := Rect{0, 0, 7, 3}
	assert screen.markdown_block_text(area, 'A<font color="red">a</font>', white, black, false) == 3
	assert screen.snapshot().split_into_lines() == ['▄▀▄  ▄▄', '█▀█ ▄▄█',
		'▀ ▀ ▀ ▀']
	cells := screen.cell_snapshot()
	assert cells[1].fg == white
	assert cells[5].fg == red
}

fn test_markdown_block_text_fits_with_compact_glyphs_and_rejects_unsupported_text() {
	mut screen := Screen{}
	screen.resize(4, 3)
	area := Rect{0, 0, 4, 3}
	assert screen.markdown_block_text(area, 'Aa', white, black, false) == 3
	before := screen.snapshot()
	assert before.split_into_lines()[0] == '▞▖▗▖'
	assert screen.markdown_block_text(area, 'Too wide', white, black, false) == 0
	assert screen.markdown_block_text(area, 'É', white, black, false) == 0
	assert screen.snapshot() == before
}

fn test_large_block_fonts_draw_distinct_letters_and_colored_descenders() {
	mut screen := Screen{}
	title := 'A<font color="red">g</font>'
	screen.resize(11, 4)
	assert screen.markdown_block_text(Rect{0, 0, 11, 4}, title, white, black, false, font: .pixel) == 4
	assert screen.snapshot().split_into_lines() == [
		'▄▀▀▀▄      ',
		'█   █ ▄▀▀▀█',
		'█▀▀▀█ ▀▄▄▄█',
		'▀   ▀ ▄▄▄▄▀',
	]
	assert screen.cell_snapshot()[3 * 11 + 6].fg == red

	screen.resize(15, 5)
	assert screen.markdown_block_text(Rect{0, 0, 15, 5}, title, white, black, false, font: .arcade) == 5
	assert screen.snapshot().split_into_lines() == [
		' ▄███▄         ',
		'██▀ ▀██  ▄▄▄▄▄▄',
		'██▄▄▄██ ██▀▀▀██',
		'██▀▀▀██ ▀█▄▄▄██',
		'▀▀   ▀▀ ▄▄▄▄▄█▀',
	]
	assert screen.cell_snapshot()[4 * 15 + 8].fg == red
}

fn test_block_fonts_fit_width_and_height_before_drawing() {
	mut screen := Screen{}
	screen.resize(8, 5)
	area := Rect{0, 0, 8, 5}
	assert screen.markdown_block_text(area, 'Ag', white, black, false, font: .arcade) == 5
	assert screen.snapshot().split_into_lines()[1] == '█▘▜▌▗▄▄▖'
	before := screen.snapshot()
	for text in ['A界', 'Aé', 'ABCDE'] {
		assert screen.markdown_block_text(area, text, white, black, false, font: .arcade) == 0
	}
	assert screen.snapshot() == before
	for rows in [3, 4] {
		assert screen.markdown_block_text(Rect{0, 0, 8, rows}, 'Ag', white, black, false, font: .arcade) == rows
		assert screen.markdown_block_text(Rect{0, 0, (rows - 1) * 2, 5}, 'Ag', white, black, false, font: .arcade) == rows
	}
}

fn test_fixed_block_text_wraps_without_changing_letter_size_or_color() {
	mut screen := Screen{}
	screen.resize(15, 10)
	area := Rect{0, 0, 15, 10}
	title := '<font color="red">Ag Ag</font>'
	assert screen.markdown_block_text(area, title, white, black, false, font: .arcade, fixed_size: true) == 10
	lines := screen.snapshot().split_into_lines()
	assert lines[..5] == lines[5..]
	assert lines[1] == '██▀ ▀██  ▄▄▄▄▄▄'
	assert screen.cell_snapshot()[9 * 15 + 8].fg == red
	screen.resize(15, 3)
	assert screen.markdown_block_text(Rect{0, 0, 15, 3}, 'Ag', white, black, false, font: .arcade, fixed_size: true) == 3
	assert screen.snapshot().split_into_lines() == lines[..3]
	screen.resize(4, 6)
	assert screen.markdown_block_text(Rect{0, 0, 4, 6}, 'AaAa', white, black, true, fixed_size: true) == 6
	assert screen.snapshot().split_into_lines()[3] == '▞▖▗▖'
}

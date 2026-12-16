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

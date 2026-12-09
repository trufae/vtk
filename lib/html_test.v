module vtk

fn test_screen_html_rows_escape_text_and_keep_cells_and_attributes() {
	mut screen := Screen{}
	screen.resize(7, 1)
	screen.text(0, 0, '<&界', color_rgb(1, 2, 3), color_rgb(4, 5, 6), reverse | underline | strikethrough)
	screen.put(4, 0, `x`, color_rgb(255, 255, 255), black, bold | italic)
	html := screen.html_rows()
	assert html.contains('width:4ch;color:#040506;background:#010203;text-decoration:underline line-through">&lt;&amp;界')
	assert html.contains('width:1ch;color:#ffffff;background:#000000;font-weight:bold;font-style:italic">x')
	assert !html.contains('<&')
}

module vtk

import math

fn test_markdown_heading_levels_are_distinct_in_rendered_and_source_modes() {
	mut app := new_app()
	defer { app.fini() }
	app.theme = theme_preset(.dark)
	app.screen.resize(36, 8)
	mut c := markdown('# Title ##\n## Section\n  ###\t*Topic*\n#### Detail\n##### Note\n###### Aside\nPlain')
	c.md.hide_status = true
	c.layout(Rect{0, 0, 36, 8})
	for mode in [MarkdownMode.edit, .read, .source, .source_read] {
		c.set_markdown_mode(mode)
		app.draw_editor(mut c)
		source := mode in [.source, .source_read]
		first_row := app.screen.cells[..36].map(it.glyph).join('').trim_space()
		assert first_row == if source { '# Title ##' } else { 'Title' }
		section_row := app.screen.cells[36..72].map(it.glyph).join('').trim_space()
		assert section_row == if source { '## Section' } else { '# Section' }
		topic_row := app.screen.cells[72..108].map(it.glyph).join('').trim_space()
		assert topic_row == if source { '###   *Topic*' } else { '## Topic' }
		assert app.screen.cells[35].bg != app.screen.cells[71].bg
		assert app.screen.cells[71].bg != app.theme.bg
		assert app.screen.cells[107].bg == app.theme.bg
		title_x := if source { 2 } else { 0 }
		section_x := if source { 3 } else { 2 }
		topic_x := if source { 9 } else { 3 }
		assert app.screen.cells[title_x].fg == app.theme.accent
		assert app.screen.cells[36].fg == app.theme.dim
		assert app.screen.cells[36 + section_x].fg == app.theme.accent
		assert app.screen.cells[36 + section_x].attr == 0
		assert app.screen.cells[72 + topic_x].fg == app.theme.fg
		assert app.screen.cells[72 + topic_x].attr == if source { 0 } else { italic }
		for i, heading in ['#### Detail', '##### Note', '###### Aside'] {
			at := (3 + i) * 36
			expected := if source { heading } else { heading[1..] }
			assert app.screen.cells[at..at + 36].map(it.glyph).join('').trim_space() == expected
			assert app.screen.cells[at].fg == app.theme.dim
			text_at := at + 4 + i + int(source)
			assert app.screen.cells[text_at].fg == app.theme.fg
			assert app.screen.cells[text_at].attr == 0
		}
		assert app.screen.cells[216].attr == 0
	}
}

fn test_markdown_text_decorations_survive_ansi_presentation() {
	mut app := new_app()
	app.screen.resize(48, 4)
	mut c := markdown('<u>U~~B~~</u> ~~S~~ <s>H</s> plain')
	c.md.hide_status = true
	c.layout(Rect{0, 0, 48, 4})
	app.draw_editor(mut c)
	assert app.screen.cells[..12].map(it.glyph).join('') == 'UB S H plain'
	assert app.screen.cells[..8].map(it.attr) == [underline, underline | strikethrough,
		0, strikethrough, 0, strikethrough, 0, 0]
	mut terminal := new_terminal(48, 4)
	terminal.feed(app.screen.diff())
	assert terminal.cells == app.screen.cells
	c.set_markdown_mode(.source)
	app.draw_editor(mut c)
	assert app.screen.cells[..4].map(it.glyph).join('') == '<u>U'
	assert app.screen.cells[..4].all(it.attr == 0)
}

fn test_markdown_code_is_subtle_in_dark_and_light_themes() {
	for preset in [Preset.modern, .dark, .light, .wineight, .borland] {
		mut app := new_app()
		app.theme = theme_preset(preset)
		app.screen.resize(60, 12)
		mut c := markdown('before `inline` after\n\n```v\nblock()\n\nend()\n```')
		c.set_markdown_mode(.read)
		c.md.hide_status = true
		c.layout(Rect{0, 0, 60, 12})
		app.draw_editor(mut c)
		code := app.screen.cells[7]
		assert code.attr & reverse == 0, '${preset}: code must not invert foreground and background'
		assert code.fg == app.theme.fg
		foreground := color_as_rgb(app.theme.fg)
		background := color_as_rgb(app.theme.bg)
		shade := color_as_rgb(code.bg)
		for shift in [0, 8, 16] {
			assert math.abs(((shade >> shift) & 255) - ((background >> shift) & 255)) <= 16
		}
		assert shade != foreground
		assert app.screen.cells[3 * 60].bg == code.bg
		assert app.screen.cells[4 * 60 + 30].bg == code.bg // Empty code rows retain the same subtle panel.
	}
}

fn test_markdown_styles_are_per_control_and_can_override_colors_and_attributes() {
	mut app := new_app()
	app.theme = theme_preset(.modern)
	app.screen.resize(60, 14)
	mut c := markdown('# Heading\nplain `code` [link](target)\n> quote\n```v\nblock()\n```\n\n| Header |\n| --- |\n| `value` |')
	c.set_markdown_mode(.read)
	c.md.hide_status = true
	c.md.styles = MarkdownStyles{
		heading:      MarkdownStyle{ fg: green, attr: italic }
		inline_code:  MarkdownStyle{ fg: yellow, bg: black, attr: underline }
		code_block:   MarkdownStyle{ fg: cyan, bg: blue, attr: italic }
		link:         MarkdownStyle{ fg: magenta, attr: italic }
		quote:        MarkdownStyle{ fg: gray }
		table_header: MarkdownStyle{ fg: red, attr: underline }
		table_border: MarkdownStyle{ fg: green }
	}
	c.layout(Rect{0, 0, 60, 14})
	app.draw_editor(mut c)
	heading := app.screen.cells[0]
	assert heading.fg == green && heading.attr == italic
	code := app.screen.cells[60 + 6]
	assert code.fg == yellow && code.bg == black && code.attr == underline
	link := app.screen.cells[60 + 11]
	assert link.fg == magenta && link.attr == italic
	assert app.screen.cells[2 * 60].fg == gray
	assert app.screen.cells[4 * 60].fg == cyan && app.screen.cells[4 * 60].bg == blue
	assert app.screen.cells[4 * 60].attr == italic
	assert app.screen.cells[8 * 60].fg == green // Table border.
	assert app.screen.cells[8 * 60 + 2].fg == red // Header text.
	assert app.screen.cells[8 * 60 + 2].attr == underline
	mut other := markdown('`code`')
	other.md.hide_status = true
	other.layout(Rect{0, 12, 60, 1})
	app.draw_editor(mut other)
	assert app.screen.cells[12 * 60].fg == app.theme.fg
	assert app.screen.cells[12 * 60].attr == 0
}

fn test_code_background_follows_theme_changes_and_can_be_disabled() {
	mut app := new_app()
	app.screen.resize(40, 6)
	mut c := markdown('plain `code`\n```v\nblock\n```')
	c.set_markdown_mode(.read)
	c.md.hide_status = true
	c.layout(Rect{0, 0, 40, 6})
	app.theme = theme_preset(.modern)
	app.draw_editor(mut c)
	dark := app.screen.cells[6].bg
	app.theme = theme_preset(.wineight)
	app.draw_editor(mut c)
	assert app.screen.cells[6].bg != dark
	assert app.screen.cells[6].fg == app.theme.fg
	c.md.styles.code_shading = 0
	app.draw_editor(mut c)
	assert app.screen.cells[6].bg == app.theme.bg
	assert app.screen.cells[2 * 40 + 15].bg == app.theme.bg
	c.md.styles.inline_code.bg = black // An explicit black background is not inheritance.
	c.md.styles.inline_code.attr = reverse
	c.anchor = 'plain `'.len
	c.cursor = 'plain `code'.len
	app.draw_editor(mut c)
	selected := app.screen.cells[6]
	assert selected.fg == app.theme.sel_fg && selected.bg == app.theme.sel_bg
	assert selected.attr & reverse == 0
	c.anchor = -1
	c.disabled = true
	c.md.styles.inline_code.fg = red
	app.draw_editor(mut c)
	assert app.screen.cells[6].fg == app.theme.dim
}

fn test_inline_colors_in_markdown_keep_styles_and_source_offsets() {
	mut app := new_app()
	defer { app.fini() }
	app.screen.resize(90, 4)
	open := '<span style="color: #12AbEF;">'
	line := open + '**é**<font color=black>B</font>[C](url)`D`</span>E'
	mut c := markdown(line)
	c.md.hide_status = true
	c.md.styles.code_block.fg = green
	c.layout(Rect{0, 0, 90, 4})
	color := color_rgb(18, 171, 239)
	for mode in [MarkdownMode.edit, .read] {
		c.set_markdown_mode(mode)
		app.draw_editor(mut c)
		cells := app.screen.cells[..5].clone()
		assert cells.map(it.glyph).join('') == 'éBCDE'
		assert cells.map(it.fg) == [color, black, color, color, app.theme.fg]
		assert cells[0].attr == bold && cells[2].attr == underline
		glyphs := c.markdown_rows()[0].glyphs
		assert glyphs[0].at == open.len + 2 && glyphs[0].end == open.len + 2 + 'é'.len
		assert glyphs[2].link == 'url'
	}
	c.anchor = open.len + 2
	c.cursor = c.anchor + 'é'.len
	app.draw_editor(mut c)
	assert app.screen.cells[0].fg == app.theme.sel_fg
	c.anchor = -1
	for mode in [MarkdownMode.source, .source_read] {
		c.set_markdown_mode(mode)
		app.draw_editor(mut c)
		assert app.screen.cells[..line.runes().len].map(it.glyph).join('') == line
	}
}

fn test_markdown_color_tags_respect_literals_and_invalid_values() {
	for literal in ['<font color="#12345g">bad</font>', '<span style="background:red">x</span>',
		'<span style="color:unknown">x</span>', '</font>',
		'<font color="red">unfinished', '<span style="color:red">mismatch</font>'] {
		assert markdown_plain(literal) == literal
	}
	tag := '<font color="red">test</font>'
	assert markdown_plain('`' + tag + '`') == tag
	assert markdown_plain('\\' + tag) == tag
	assert markdown_plain("<FONT COLOR='red'>test</FONT>") == 'test'
	assert color_parse('#a0F')? == color_rgb(170, 0, 255)
}

fn test_markdown_decoration_leaves_fences_and_table_structure_intact() {
	source := '# Heading\n1. Item\n![Alt](pic.png)\n\n```\nliteral\n```\n\n| A | B |\n| --- | --- |\n| 1 | 2 |'
	mut c := markdown(source)
	c.anchor = 0
	c.cursor = source.len
	assert c.markdown_decorate('<font color="red">', '</font>')
	assert c.text().contains('1. <font color="red">Item</font>\n![<font color="red">Alt</font>](pic.png)')
	assert c.text().contains('```\nliteral\n```')
	assert c.text().contains('| <font color="red">A</font> | <font color="red">B</font> |\n| --- | --- |')
	assert c.undo() && c.text() == source
	link := inline_markdown('[<font color="blue">Link</font>](url)', 0, 0)
	assert link.map(it.r).string() == 'Link'
	assert link.all(it.color == ?int(blue) && it.link == 'url')
}

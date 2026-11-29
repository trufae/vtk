module paint

// CP437's upper half and the graphical characters in its control range.
const cp437_high = [
	`Ç`, `ü`, `é`, `â`, `ä`, `à`, `å`, `ç`, `ê`, `ë`, `è`, `ï`, `î`, `ì`, `Ä`, `Å`,
	`É`, `æ`, `Æ`, `ô`, `ö`, `ò`, `û`, `ù`, `ÿ`, `Ö`, `Ü`, `¢`, `£`, `¥`, `₧`, `ƒ`,
	`á`, `í`, `ó`, `ú`, `ñ`, `Ñ`, `ª`, `º`, `¿`, `⌐`, `¬`, `½`, `¼`, `¡`, `«`, `»`,
	`░`, `▒`, `▓`, `│`, `┤`, `╡`, `╢`, `╖`, `╕`, `╣`, `║`, `╗`, `╝`, `╜`, `╛`, `┐`,
	`└`, `┴`, `┬`, `├`, `─`, `┼`, `╞`, `╟`, `╚`, `╔`, `╩`, `╦`, `╠`, `═`, `╬`, `╧`,
	`╨`, `╤`, `╥`, `╙`, `╘`, `╒`, `╓`, `╫`, `╪`, `┘`, `┌`, `█`, `▄`, `▌`, `▐`, `▀`,
	`α`, `ß`, `Γ`, `π`, `Σ`, `σ`, `µ`, `τ`, `Φ`, `Θ`, `Ω`, `δ`, `∞`, `φ`, `ε`, `∩`,
	`≡`, `±`, `≥`, `≤`, `⌠`, `⌡`, `÷`, `≈`, `°`, `∙`, `·`, `√`, `ⁿ`, `²`, `■`, ` `,
]!
const cp437_symbols = [
	`☺`, `☻`, `♥`, `♦`, `♣`, `♠`, `•`, `◘`, `○`, `◙`, `♂`, `♀`, `♪`, `♫`, `☼`, `►`,
	`◄`, `↕`, `‼`, `¶`, `§`, `▬`, `↨`, `↑`, `↓`, `→`, `←`, `∟`, `↔`, `▲`, `▼`,
]!
const dos_palette = [0x000000, 0x0000aa, 0x00aa00, 0x00aaaa, 0xaa0000, 0xaa00aa, 0xaa5500, 0xaaaaaa,
	0x555555, 0x5555ff, 0x55ff55, 0x55ffff, 0xff5555, 0xff55ff, 0xffff55, 0xffffff]

fn ascii_glyph(glyph rune) u8 {
	if glyph >= 32 && glyph < 127 { return u8(glyph) }
	return match glyph {
		`▀`, `▄`, `█`, `▌`, `▐`, `■` { `#` }
		`░`, `▒`, `▓`, `·`, `•` { `.` }
		`─`, `═`, `━`, `–`, `—` { `-` }
		`│`, `║`, `┃` { `|` }
		`┌`, `┐`, `└`, `┘`, `├`, `┤`, `┬`, `┴`, `┼`, `╔`, `╗`, `╚`, `╝`, `╬` { `+` }
		` ` { ` ` }
		else { `?` }
	}
}

fn dos_glyph(glyph rune) u8 {
	if glyph >= 32 && glyph < 127 { return u8(glyph) }
	if glyph == `⌂` { return 127 }
	for i, r in cp437_high {
		if r == glyph { return u8(i + 128) }
	}
	for i, r in cp437_symbols {
		if r == glyph { return u8(i + 1) }
	}
	return ascii_glyph(glyph)
}

fn nearest_dos_color(rgb int) int {
	mut best, mut distance := 0, 3 * 256 * 256
	for i, color in dos_palette {
		r := ((rgb >> 16) & 255) - ((color >> 16) & 255)
		g := ((rgb >> 8) & 255) - ((color >> 8) & 255)
		b := (rgb & 255) - (color & 255)
		difference := r * r + g * g + b * b
		if difference < distance {
			best, distance = i, difference
		}
	}
	return best
}

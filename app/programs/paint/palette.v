module paint

import vtk

const grayscale_palette = [0x000000, 0x111111, 0x222222, 0x333333, 0x444444, 0x555555, 0x666666, 0x777777,
	0x888888, 0x999999, 0xaaaaaa, 0xbbbbbb, 0xcccccc, 0xdddddd, 0xeeeeee, 0xffffff]
const builtin_palette_names = ['Current', 'VTK', 'DOS', 'Grayscale']

struct NamedPalette {
	name   string
	colors []int
}

fn (palette NamedPalette) valid() bool {
	return palette.name.trim_space() != '' && palette.name.len <= 64
		&& !palette.name.runes().any(it < 32 || it in 0x7f .. 0xa0)
		&& palette.colors.len == default_palette.len && !palette.colors.any(!valid_rgb(it))
}

@[heap]
struct PaletteForm {
	original []int
mut:
	colors []int
	custom []NamedPalette
	picker &vtk.Ctl @[required]
	tiles  []&vtk.Ctl
}

fn paint_swatch(mut c vtk.Ctl, mut screen vtk.Screen) {
	form := c.context[PaletteForm]() or { return }
	color := rgb_color(form.colors[int(c.data)])
	screen.fill(c.rect(), ` `, color, color)
}

fn swatch_color(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[PaletteForm]() or { return }
	window := c.owner_window() or { return }
	i := int(c.data)
	if rgb := app.color_pick(window, 'Swatch ${i + 1}', form.colors[i]) {
		form.colors[i] = rgb
		c.set_text('#${rgb:06x}')
		app.invalidate()
	}
}

fn choose_palette(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[PaletteForm]() or { return }
	colors := match c.get_value() {
		0 { form.original }
		1 { default_palette }
		2 { dos_palette }
		3 { grayscale_palette }
		else { form.custom[c.get_value() - builtin_palette_names.len].colors }
	}
	form.colors = colors.clone()
	for i, mut tile in form.tiles {
		tile.set_text('#${form.colors[i]:06x}')
	}
	app.invalidate()
}

fn save_palette(mut c vtk.Ctl, mut app vtk.App) {
	mut form := c.context[PaletteForm]() or { return }
	window := c.owner_window() or { return }
	name := app.prompt_for(window, 'Save custom palette', 'Palette name', '') or { return }
	palette := NamedPalette{name.trim_space(), form.colors.clone()}
	if !palette.valid() {
		app.msgbox_for(window, 'Invalid palette name', 'Enter a name up to 64 UTF-8 bytes.')
		return
	}
	for i, existing in form.custom {
		if existing.name != palette.name { continue }
		if app.confirm_for(window, 'Replace palette', 'Replace ${palette.name}?') {
			form.custom[i] = palette
			form.picker.set_value(builtin_palette_names.len + i, notify: false)
		}
		return
	}
	form.custom << palette
	form.picker.add_item(palette.name)
	form.picker.set_value(builtin_palette_names.len + form.custom.len - 1, notify: false)
}

fn palette_settings(drawing &Drawing, mut app vtk.App) ?&PaletteForm {
	mut presets := vtk.combo()
	mut form := &PaletteForm{
		original: drawing.colors
		colors: drawing.colors.clone()
		custom: drawing.custom_palettes.clone()
		picker: presets
	}
	for name in builtin_palette_names { presets.add_item(name) }
	for palette in form.custom { presets.add_item(palette.name) }
	presets.set_value(0)
	presets.set_context(form)
	presets.changed = choose_palette

	mut body := vtk.box(true)
	mut preset_bar := vtk.toolbar()
	add_label(mut preset_bar, 'Palette')
	preset_bar.add(mut presets)
	mut save_custom := vtk.toolbutton('Save custom...')
	save_custom.set_context(form)
	save_custom.changed = save_palette
	preset_bar.add(mut save_custom)
	body.add(mut preset_bar)

	mut swatches := vtk.grid()
	for i, rgb in form.colors {
		mut cell := vtk.box(false)
		cell.row = i / 4
		cell.col = i % 4
		mut swatch := vtk.canvas(2, 1, paint_swatch)
		swatch.data = i
		swatch.set_context(form)
		cell.add(mut swatch)
		mut tile := vtk.toolbutton('#${rgb:06x}')
		tile.data = i
		tile.set_context(form)
		tile.changed = swatch_color
		cell.add(mut tile)
		swatches.add(mut cell)
		form.tiles << tile
	}
	body.add(mut swatches)
	apply := form_buttons(mut body, accept_form)
	mut window := app.dialog('Palette settings', mut body)
	app.set_default_button(mut window, apply)
	accepted := app.modal_for(mut window, drawing.window) == 1
	app.destroy_ctl(mut window)
	return if accepted { form } else { none }
}

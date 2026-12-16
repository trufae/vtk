module common

import vtk

// pick_font_style asks the user to pick one of the vtk font styles, showing a
// live preview of each style's name.
pub fn pick_font_style(mut app vtk.App, owner &vtk.Ctl) ?vtk.FontStyle {
	mut styles := []vtk.FontStyle{}
	$for member in vtk.FontStyle.values {
		styles << member.value
	}
	names := styles.map(vtk.font_convert(it.str(), it))
	at := app.choice_for(owner, 'Unicode text style', names, 2)
	if at < 0 {
		return none
	}
	return styles[at]
}

pub fn pick_text_color(mut app vtk.App, owner &vtk.Ctl, mut editor vtk.Ctl) {
	if editor.is_readonly() {
		app.notify('Read only', 1500)
		return
	}
	start, end := editor.selection()
	if start == end {
		app.notify('Select text first', 1500)
		return
	}
	rgb := app.color_pick(owner, 'Text color', 0x59adff) or { return }
	editor.markdown_decorate('<span style="color: #${rgb:06x}">', '</span>')
}

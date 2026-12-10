module vtk

import encoding.base64
import time

fn (app &App) now() i64 { return time.ticks() }

// V strings retain explicit byte lengths, including embedded NUL bytes.
pub fn (mut app App) clipboard_set(text string) {
	app.clipboard = text
	app.clipboard_context = none
	if app.native_clipboard && app.driver.active {
		app.driver.output('\x1b]52;c;${base64.encode_str(text)}\x07', discard_on_stop: true)
	}
}

pub fn (app &App) clipboard_text() string { return app.clipboard }

// clipboard_set_with keeps typed data alongside the clipboard's text representation.
pub fn (mut app App) clipboard_set_with(text string, context ControlContext) {
	app.clipboard_set(text)
	app.clipboard_context = context
}

pub fn (app &App) clipboard_data[T]() ?&T {
	context := app.clipboard_context or { return none }
	if context is T { return context }
	return none
}

pub fn (mut app App) copy_focus() bool {
	mut c := app.focus or { return false }
	if !app.can_access(c) || !c.visible() { return false }
	editor := if draft := c.table.draft { draft } else { c }
	if editor.kind in [.entry, .multiline, .markdown] {
		return app.copy_editor_selection(editor)
	}
	if c.kind == .table && c.table.copyable && c.table_selection().x >= 0 {
		if copy := c.table.copy_range {
			copy(mut c, mut app)
			return true
		}
		app.clipboard_set(c.table_selection_text())
		return true
	}
	return false
}

fn (mut app App) copy_editor_selection(editor &Ctl) bool {
	a, b := editor.selection()
	if editor.secret || b <= a { return false }
	app.clipboard_set(editor.text()[a..b])
	return true
}

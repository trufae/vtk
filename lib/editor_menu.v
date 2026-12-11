module vtk

fn (mut app App) editor_context_menu(mut editor Ctl, e Event) bool {
	editor.sync_edit_view()
	mut link := ''
	if editor.kind == .markdown && !editor.secret && editor.content_rect().contains(e.x, e.y) {
		row, at := editor.editor_hit(e)
		link = row.link_at(at)
		// Ctrl+click already follows links in Markdown editors and readers.
		if link != '' && e.button == .left && editor.md.linkfn != none { return false }
	}
	mut menu := context_menu()
	if link != '' {
		if editor.md.linkfn != none {
			target_menu_item(mut menu, &editor, 'Open Link', fn [link] (mut target Ctl, mut app App) {
				if follow := target.md.linkfn { follow(mut target, link, mut app) }
			})
		}
		menu.menu_item('Copy Link', fn [link] (mut _ Ctl, mut app App) { app.clipboard_set(link) })
		menu.menu_separator()
	}
	a, b := editor.selection()
	can_copy := b > a && !editor.secret
	if !editor.is_readonly() {
		mut cut := target_menu_item(mut menu, &editor, 'Cut', fn (mut target Ctl, mut app App) {
			if !target.is_readonly() && app.copy_editor_selection(target) { target.replace_selection('') }
		}, shortcut: 'Ctrl-X')
		cut.disabled = !can_copy
	}
	if !editor.secret {
		mut copy_item := target_menu_item(mut menu, &editor, 'Copy', fn (mut target Ctl, mut app App) {
			app.copy_editor_selection(target)
		}, shortcut: 'Ctrl-C')
		copy_item.disabled = !can_copy
	}
	if !editor.is_readonly() {
		mut paste := target_menu_item(mut menu, &editor, 'Paste', fn (mut target Ctl, mut app App) {
			if app.clipboard != '' { target.replace_selection(app.clipboard) }
		}, shortcut: 'Ctrl-V')
		paste.disabled = app.clipboard == ''
	}
	mut select_all := target_menu_item(mut menu, &editor, 'Select All', fn (mut target Ctl, mut _ App) {
		target.select_bounds(0, target.text().len)
	})
	select_all.disabled = editor.text() == ''
	if editor.kind == .markdown {
		if add_items := editor.md.context_menu_items {
			window := editor.owner_window()
			add_items(editor, mut menu)
			if !app.accepts_input_from(editor, window) || app.popups.len > 0 || app.placement != none { return true }
		}
	}
	editor.click_count = 0
	app.set_focus(&editor)
	app.show_menu(menu, e.x, e.y, &editor)
	return true
}

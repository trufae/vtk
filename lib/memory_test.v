module vtk

fn test_detach_releases_desktop_and_resize_cache_references() {
	mut app := new_app()
	app.set_desktop_count(2)
	mut w := app.window('Window', 30, 8)
	mut child := button('Focus')
	w.add(mut child)
	app.set_focus(child)
	app.dispatch(Event{kind: .resize, width: 100, height: 30})
	assert app.window_layout.windows.len == 1
	assert app.switch_desktop(2) && app.desktop_focus[0] == ?&Ctl(child)
	app.destroy_ctl(mut w)
	assert app.desktop_focus[0] == none && app.window_layout.windows.len == 0
	app.fini()
	assert app.windows.cap == 0 && app.screen.cells.len == 0 && app.screen.ansi.front.len == 0
}

fn test_disposal_releases_callback_context_without_destroying_associations() {
	mut app := new_app()
	defer { app.fini() }
	mut w := app.window('Window', 30, 8)
	mut child := button('Child')
	child.set_context(w)
	child.link = w
	child.changed = fn [w] (mut _ Ctl, mut app App) { app.clipboard_set(w.text()) }
	child.destroy = fn (mut c Ctl, mut _ App) {
		assert c.link != none && c.context[Ctl]() != none
		c.data++
	}
	w.add(mut child)
	app.destroy_ctl(mut child)
	assert child.data == 1 && child.link == none && child.context[Ctl]() == none
	assert child.changed == none && child.destroy == none && !w.is_closed()
	app.set_bar_widget_click(desktop_clock_id, fn [w] (_ Event, mut app App) { app.clipboard_set(w.text()) })
	app.ctrl_c_handler = fn [w] (mut app App) { app.clipboard_set(w.text()) }
	app.notify('Notice', 0)
	app.fini()
	assert app.bar_widgets.cap == 0 && app.ctrl_c_handler == none && app.notices.cap == 0
}

fn test_edit_reset_releases_old_group_and_history_storage() {
	mut c := entry('before', 0)
	c.begin_edit_group()
	assert c.replace_range(0, 6, 'after')
	c.end_edit_group()
	edit := c.edit_state() or { panic('missing edit buffer') }
	history := edit.undo_changes()
	assert c.undo() && c.redo()
	c.set_text('loaded')
	assert edit.undo.cap == 0 && edit.redo.cap == 0 && edit.group_text == ''
	assert !c.undo() && !c.redo() && c.text() == 'loaded'
	assert history.len == 1 && history[0].before == 'before' && history[0].after == 'after'
}

fn test_shared_editors_read_and_edit_the_same_buffer() {
	buffer := new_edit('')
	mut first := multiline('')
	mut second := multiline('')
	first.set_edit(buffer)
	second.set_edit(buffer)
	assert first.replace_selection('long text')
	assert second.text() == 'long text' && second.undo()
	assert first.text() == '' && first.redo()
	other := new_edit('é')
	first.set_edit(other)
	assert first.text() == 'é' && first.cursor == 'é'.len && !first.undo()
	first.set_edit(buffer)
	assert first.text() == 'long text' && first.undo()
	assert second.text() == ''
}

fn test_shared_editor_load_updates_another_app_without_callbacks() {
	mut app := new_app()
	mut other := new_app()
	defer {
		app.fini()
		other.fini()
	}
	mut window := app.window('Source', 32, 12)
	mut other_window := other.window('Preview', 32, 12)
	mut source := multiline('old buffer')
	mut preview := markdown('')
	edit := source.edit_state() or { panic('missing edit buffer') }
	preview.set_edit(edit)
	source.changed = fn (mut c Ctl, mut _ App) { c.data++ }
	preview.changed = fn (mut c Ctl, mut _ App) { c.data++ }
	window.add(mut source)
	other_window.add(mut preview)
	other.redraw()
	assert other.snapshot().contains('old buffer')
	assert source.replace_selection('before ')
	assert other.step(0) && other.snapshot().contains('before old buffer')
	preview.cursor = 3
	preview.anchor = 0
	source.readonly = true
	source.set_text('é')
	assert preview.text() == 'é'
	start, end := preview.selection()
	assert start == 2 && end == 2
	assert preview.caret_position() == 2 && !preview.undo()
	assert source.data == 1 && preview.data == 0
	assert other.step(0) && other.snapshot().contains('é')
	assert !other.snapshot().contains('old buffer')
	other.destroy_ctl(mut preview)
	source.set_text('new buffer')
	assert preview.text() == 'é' && preview.edit_state() == none
}

fn test_event_loop_disposes_closed_windows_without_a_second_cleanup_call() {
	mut app := new_app()
	app.set_bar_widget_enabled(desktop_clock_id, false)
	app.register('Keep desktop running', fn (mut _ App) {})
	mut w := app.window('Window', 30, 8)
	mut child := button('Child')
	child.destroy = fn (mut c Ctl, mut _ App) { c.data++ }
	w.add(mut child)
	assert app.close(mut w)
	assert w.children() == [child] && child.data == 0
	assert app.step(0)
	assert app.window_list().len == 0 && w.children().len == 0 && child.data == 1
	app.fini()
	assert child.data == 1
}

fn test_closed_terminal_drops_pending_input_and_ignores_future_writes() {
	mut terminal := new_terminal(10, 2)
	terminal.write('queued')
	assert terminal.pending == 'queued'
	terminal.close()
	terminal.write('ignored')
	assert terminal.pending == '' && terminal.has_exited()
}

fn test_menu_attachment_rechecks_cycles_after_leave_callbacks() {
	mut app := new_app()
	defer { app.fini() }
	mut w := app.window('Window', 30, 8)
	mut target := button('Target')
	w.add(mut target)
	mut menu := context_menu()
	mut item := menu.menu_item('Move target', fn (mut _ Ctl, mut _ App) {})
	item.link = target
	item.mouse_leave = fn (mut c Ctl, mut _ App) {
		mut menu := c.parent_ctl() or { return }
		mut target := c.link or { return }
		menu.add(mut target)
	}
	app.open_menu(menu, 0, 0)
	app.dispatch(Event{kind: .mouse, x: 1, y: 1, motion: true})
	assert item.is_hovered()
	target.set_menu(mut menu)
	assert target.context_menu() == none && target.parent_ctl() == ?&Ctl(menu)
	assert menu.parent_ctl() == none && menu.children() == [item, target]
	app.destroy_ctl(mut menu)
}

fn test_windows_remain_roots_when_added_to_containers() {
	mut app := new_app()
	defer { app.fini() }
	mut one := app.window('One', 30, 8)
	mut two := app.window('Two', 30, 8)
	mut body := box(true)
	one.add(mut body)
	body.add(mut two)
	assert body.children().len == 0 && two.parent_ctl() == none && app.window_list() == [one, two]
}

fn test_replacement_callbacks_cannot_duplicate_a_reparented_control() {
	mut app := new_app()
	defer { app.fini() }
	mut w := app.window('Window', 30, 8)
	mut body := box(true)
	mut old := button('Old')
	mut replacement := button('Replacement')
	old.link = replacement
	old.mouse_leave = fn (mut c Ctl, mut _ App) {
		mut parent := c.parent_ctl() or { return }
		mut replacement := c.link or { return }
		parent.add(mut replacement)
	}
	body.add(mut old)
	w.add(mut body)
	app.redraw()
	r := old.rect()
	app.dispatch(Event{kind: .mouse, x: r.x, y: r.y, motion: true})
	assert old.is_hovered()
	assert !body.replace(mut old, mut replacement)
	assert body.children() == [replacement] && old.parent_ctl() == none
	app.destroy_ctl(mut old)
}

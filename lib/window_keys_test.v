module vtk

import os

fn test_window_shortcuts_cycle_by_creation_order_over_pinned_and_fullscreen_windows() {
	mut app := new_app()
	mut first := app.window('First', 28, 8)
	mut pinned := app.window('Pinned', 28, 8)
	mut last := app.window('Last', 28, 8)
	mut entry := entry('', 0)
	first.add(mut entry)
	app.always_on_top(mut pinned, true)
	app.raise(mut last)
	app.dispatch(Event{key: int(Key.f7)})
	assert same_ctl(app.input_window(), first)
	assert same_ctl(app.top_window(), pinned)
	assert entry.has_focus()
	app.dispatch(Event{key: int(Key.f11)})
	assert first.is_fullscreen()
	app.dispatch(Event{key: int(Key.f7)})
	assert !first.is_fullscreen()
	assert same_ctl(app.input_window(), pinned)
	app.dispatch(Event{key: int(Key.f7)})
	assert same_ctl(app.input_window(), last)
	app.minimize(mut pinned)
	app.dispatch(Event{key: int(Key.f8)})
	assert same_ctl(app.input_window(), first)
}

fn test_window_shortcut_overrides_round_trip_and_reject_conflicts_atomically() ! {
	path := os.join_path(os.temp_dir(), 'vtk-window-keys-${os.getpid()}.ini')
	defer { os.rm(path) or {} }
	mut app := new_app()
	app.settings_file(path)
	app.set_window_keys({WindowShortcut.next_window: 'Ctrl+N, F6', .fullscreen: 'None'})!
	app.settings_save()!
	mut loaded := new_app()
	loaded.settings_file(path)
	loaded.settings_load()!
	assert loaded.window_key(.next_window) == 'Ctrl+n, F6'
	assert loaded.window_key(.fullscreen) == 'None'
	loaded.set_window_keys({WindowShortcut.next_window: 'F5', .fullscreen: 'F8'}) or {
		assert err.msg().contains('F8')
		assert loaded.window_key(.next_window) == 'Ctrl+n, F6'
		return
	}
	assert false
}

fn test_reserved_window_shortcuts_do_not_reach_a_modal_keyboard_callback() {
	mut app := new_app()
	mut dialog := app.window('Modal', 28, 8)
	dialog.keyboardfn = fn (mut c Ctl, e Event, mut _ App) bool {
		if e.kind == .key { c.data++ }
		return true
	}
	assert app.begin_modal(mut dialog, none, .screen)
	app.dispatch(Event{key: int(Key.f11)})
	assert !dialog.is_fullscreen()
	assert dialog.data == 0
	app.dispatch(Event{key: `a`})
	assert dialog.data == 1
}

fn test_window_cycling_can_leave_fullscreen_when_the_owner_has_a_modal() {
	mut app := new_app()
	mut owner := app.window('Owner', 30, 8)
	other := app.window('Other', 30, 8)
	assert app.set_fullscreen(mut owner, true)
	mut dialog := app.window('Dialog', 30, 8)
	assert app.begin_modal(mut dialog, owner, .window)
	app.dispatch(Event{key: int(Key.f7)})
	assert same_ctl(app.input_window(), other)
	assert !owner.is_fullscreen() && same_ctl(app.blocker(owner), dialog)
	app.dispatch(Event{key: int(Key.f7)})
	assert same_ctl(app.input_window(), dialog)
}

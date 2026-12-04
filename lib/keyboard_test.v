module vtk

@[heap]
struct KeyboardLog {
mut:
	events []Event
}

fn test_key_reports_keep_actions_and_identity_across_shift_changes() {
	mut input := Input{}
	assert input.feed('\x1b[119:87;2').len == 0
	events := input.feed(':1;87u\x1b[112;1u\x1b[119;1:2;119u\x1b[112;1:3u\x1b[119;1:3u\x1b[1;5:3D')
	assert events.len == 6
	assert events[0].key == `W` && events[0].text == 'W' && events[0].shift
	assert events.map(it.key_id()) == [int(`w`), int(`p`), int(`w`), int(`p`), int(`w`), int(Key.left)]
	assert events.map(it.key_action) == [KeyAction.press, .press, .repeat, .release, .release, .release]
	assert events[5].ctrl
	assert input.feed('\x1b[?31u')[0].kind == .keyboard_flags
	assert input.feed('\x1b[57414;1u')[0].key == int(Key.enter)
}

fn test_focused_control_can_override_repeats_and_observe_release() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Keyboard', 24, 8)
	mut field := entry('', 0)
	mut log := &KeyboardLog{}
	field.keyboardfn = fn [mut log] (mut _ Ctl, event Event, mut _ App) bool {
		log.events << event
		return event.key_action == .repeat
	}
	window.add(mut field)
	app.set_focus(field)
	mut input := Input{}
	for event in input.feed('\x1b[?31u\x1b[119;1u\x1b[119;1:2u\x1b[119;1:3u\x1b[O') {
		app.dispatch(event)
	}
	assert app.key_releases_available()
	assert field.get_text() == 'w'
	assert log.events.map(it.kind) == [EventKind.focus_in, .key, .key, .key, .focus_out]
	assert log.events[2].key_action == .repeat && log.events[3].key_action == .release
}

fn test_key_and_paste_stop_after_a_hook_transfers_the_editor() {
	mut app := new_app()
	mut other := new_app()
	defer { app.fini(); other.fini() }
	mut origin := app.window('Origin', 24, 8)
	mut target := other.window('Target', 24, 8)
	for event in [Event{key: `x`}, Event{kind: .paste, text: 'paste'}] {
		mut field := entry('', 0)
		field.link = target
		field.keyfn = fn (mut c Ctl, _ Event, mut _ App) bool {
			mut destination := c.link or { return false }
			destination.add(mut c)
			return false
		}
		origin.add(mut field)
		app.set_focus(field)
		app.dispatch(event)
		assert field.owner_window() == ?&Ctl(target) && field.get_text() == ''
	}
}

fn test_keyboard_hook_cannot_redirect_the_current_key_to_new_focus() {
	mut app := new_app()
	defer { app.fini() }
	mut window := app.window('Keyboard', 24, 8)
	mut first := entry('', 0)
	mut second := entry('', 0)
	first.link = second
	first.keyboardfn = fn (mut c Ctl, e Event, mut app App) bool {
		if e.kind == .key {
			if target := c.link { app.set_focus(target) }
		}
		return false
	}
	window.add(mut first)
	window.add(mut second)
	app.set_focus(first)
	app.dispatch(Event{key: `x`})
	assert second.has_focus() && first.get_text() == '' && second.get_text() == ''
	app.dispatch(Event{key: `y`})
	assert second.get_text() == 'y'
}

fn test_embedded_terminal_forwards_both_keys_and_releases_on_blur() {
	mut app := new_app()
	defer { app.fini() }
	mut term := new_terminal(24, 8)
	mut pane := &Ctl{ kind: .terminal, term: term, focusable: true }
	mut window := app.window('Game', 28, 12)
	window.add(mut pane)
	app.set_focus(pane)
	mut input := Input{}
	app.dispatch(input.feed('\x1b[?31u')[0])
	term.set_host_keyboard_flags(app.keyboard_flags)
	term.feed('\x1b[>26u\x1b[?u')
	assert term.pending.ends_with('\x1b[?26u')
	term.pending = ''
	for event in input.feed('\x1b[119;1u\x1b[112;1u\x1b[112;1:3u\x1b[119;1:2u') {
		app.dispatch(event)
	}
	assert term.pending == '\x1b[119;1;119u\x1b[112;1;112u\x1b[112;1:3u\x1b[119;1:2;119u'
	assert term.held_keys.keys() == [int(`w`)]
	term.feed('\x1b[?1004h')
	app.dispatch(Event{ kind: .focus_out })
	assert term.pending.ends_with('\x1b[I\x1b[119;1:3u\x1b[O')
	assert term.held_keys.len == 0
}

fn test_embedded_keyboard_modes_are_per_screen_and_depend_on_host_support() {
	mut term := new_terminal(16, 5)
	mut input := Input{}
	term.feed('\x1b[>26u\x1b[?u')
	assert term.pending == '\x1b[?0u'
	term.pending = ''
	for event in input.feed('w\x1b[119;1:3u') { term.key(event) }
	assert term.pending == 'w'
	term.set_host_keyboard_flags(31)
	term.pending = ''
	term.feed('\x1b[?1049h\x1b[?u\x1b[=2u\x1b[>8u\x1b[<u\x1b[?u\x1b[?1049l\x1b[?u')
	assert term.pending == '\x1b[?0u\x1b[?2u\x1b[?26u'
}

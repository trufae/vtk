module vtk

import math { max }

const keyboard_stack_limit = 16

struct TerminalKeyboardMode {
mut:
	flags int
	stack []int
}

fn (t &Terminal) effective_keyboard_flags() int {
	return t.keyboard_modes[int(t.alternate)].flags & t.host_keyboard_flags
}

fn (mut t Terminal) set_host_keyboard_flags(flags int) {
	if t.host_keyboard_flags == flags { return }
	t.release_keys()
	t.host_keyboard_flags = flags
}

fn (mut t Terminal) keyboard_command() bool {
	if t.sequence == '' || t.sequence[0] !in [u8(`?`), `>`, `<`, `=`] { return false }
	command := t.sequence[0]
	if command == `?` {
		if t.sequence.len == 1 { t.write('\x1b[?${t.effective_keyboard_flags()}u') }
		return true
	}
	for ch in t.sequence[1..] {
		if ch != `;` && (ch < `0` || ch > `9`) { return true }
	}
	params := t.sequence[1..].split(';')
	if params.len > 2 { return true }
	value := params[0].int()
	mut state := &t.keyboard_modes[int(t.alternate)]
	t.release_keys()
	match command {
		`>` {
			if state.stack.len == keyboard_stack_limit { state.stack.delete(0) }
			state.stack << state.flags
			state.flags = value & kitty_keyboard_flags
		}
		`<` {
			count := max(1, value)
			if count > state.stack.len {
				state.flags = 0
				state.stack.clear()
			} else {
				i := state.stack.len - count
				state.flags = state.stack[i]
				state.stack.trim(i)
			}
		}
		else {
			mode := if params.len == 2 && params[1] != '' { params[1].int() } else { 1 }
			state.flags = match mode {
				1 { value & kitty_keyboard_flags }
				2 { state.flags | (value & kitty_keyboard_flags) }
				3 { state.flags & ~value }
				else { state.flags }
			}
		}
	}
	return true
}

fn (mut t Terminal) report_key(e Event) bool {
	flags := t.effective_keyboard_flags()
	key := e.key_id()
	if e.key_action == .release {
		if key in t.held_keys {
			t.held_keys.delete(key)
			t.write(e.keyboard_report(flags))
		}
		return true
	}
	if !e.uses_keyboard_report(flags) { return false }
	if flags & kitty_report_events != 0 && (e.key_base != 0 || e.text == '') {
		if e.key_action == .repeat && key !in t.held_keys { return true }
		t.held_keys[key] = Event{ ...e, key_action: .release, text: '' }
	}
	t.write(e.keyboard_report(flags))
	return true
}

fn (mut t Terminal) release_keys() {
	if t.held_keys.len == 0 { return }
	flags := t.effective_keyboard_flags()
	for _, event in t.held_keys { t.write(event.keyboard_report(flags)) }
	t.held_keys.clear()
}

fn (mut t Terminal) keyboard_focus(focused bool) {
	if t.keyboard_focused == focused { return }
	t.keyboard_focused = focused
	if !focused { t.release_keys() }
	if t.focus_reports { t.write(if focused { '\x1b[I' } else { '\x1b[O' }) }
}

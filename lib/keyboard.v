module vtk

import encoding.utf8
import math { max }
import strings

const kitty_disambiguate = 1
const kitty_report_events = 2
const kitty_report_alternates = 4
const kitty_report_all_keys = 8
const kitty_report_text = 16
const kitty_keyboard_flags = 31
const kitty_private_key_offset = 0x110000

const csi_letter_keys = {
	`A`:     int(Key.up)
	`B`:     int(Key.down)
	`C`:     int(Key.right)
	`D`:     int(Key.left)
	`H`:     int(Key.home)
	`F`:     int(Key.end)
	`P`:     int(Key.f1)
	`Q`:     int(Key.f2)
	`R`:     int(Key.f3)
	`S`:     int(Key.f4)
}

const csi_tilde_keys = {
	1: int(Key.home)
	2: int(Key.insert)
	3: int(Key.delete)
	4: int(Key.end)
	5: int(Key.page_up)
	6: int(Key.page_down)
	11: int(Key.f1)
	12: int(Key.f2)
	13: int(Key.f3)
	14: int(Key.f4)
	15: int(Key.f5)
	17: int(Key.f6)
	18: int(Key.f7)
	19: int(Key.f8)
	20: int(Key.f9)
	21: int(Key.f10)
	23: int(Key.f11)
	24: int(Key.f12)
}

fn reported_key(key int, report string) Event {
	mods := max(0, report.all_before(':').int() - 1)
	action := match if report.contains(':') { report.all_after(':').int() } else { 1 } {
		2 { KeyAction.repeat }
		3 { KeyAction.release }
		else { KeyAction.press }
	}
	return Event{
		key: key
		key_base: key
		key_action: action
		shift: mods & 1 != 0
		alt: mods & 2 != 0
		ctrl: mods & 4 != 0
		key_extra_modifiers: mods & 0xf8
	}
}

fn normalize_reported_key(code int) int {
	return match code {
		13 { int(Key.enter) }
		8 { int(Key.backspace) }
		57348 { int(Key.insert) }
		57349 { int(Key.delete) }
		57350 { int(Key.left) }
		57351 { int(Key.right) }
		57352 { int(Key.up) }
		57353 { int(Key.down) }
		57354 { int(Key.page_up) }
		57355 { int(Key.page_down) }
		57356 { int(Key.home) }
		57357 { int(Key.end) }
		57364...57375 { int(Key.f1) + code - 57364 }
		else { if code >= 57344 && code <= 63743 { kitty_private_key_offset + code } else { code } }
	}
}

fn valid_key_scalar(code int) bool {
	return code >= 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff)
}

fn parse_csi_u(parts []string) ?Event {
	key_field := parts[0]
	code := key_field.all_before(':').int()
	if !valid_key_scalar(code) { return none }
	base := normalize_reported_key(code)
	event := reported_key(base, parts[1] or { '' })
	alternates := if key_field.contains(':') { key_field.all_after(':') } else { '' }
	mut text := ''
	if event.key_action != .release && parts.len > 2 {
		mut builder := strings.new_builder(parts[2].len)
		for field in parts[2].split(':') {
			r := field.int()
			if r >= 32 && valid_key_scalar(r) && !(r >= 0x7f && r <= 0x9f) {
				builder.write_string(rune(r).str())
			}
		}
		text = builder.str()
	}
	if base == 0 && text == '' { return none }
	shifted := alternates.all_before(':').int()
	key := if text != '' && !event.ctrl && !event.alt {
		first, _ := utf8.decode_rune_at(text, 0)
		int(first)
	} else if event.shift && !event.ctrl && shifted >= 32 && valid_key_scalar(shifted) {
		shifted
	} else if event.shift && !event.ctrl && base >= `a` && base <= `z` {
		base - 32
	} else {
		keypad_label(base)
	}
	return Event{ ...event, key: key, text: text, key_alternates: alternates }
}

fn keypad_label(key int) int {
	return match key - kitty_private_key_offset {
		57399...57408 { int(`0`) + key - kitty_private_key_offset - 57399 }
		57409 { int(`.`) }
		57410 { int(`/`) }
		57411 { int(`*`) }
		57412 { int(`-`) }
		57413 { int(`+`) }
		57414 { int(Key.enter) }
		57415 { int(`=`) }
		57416 { int(`,`) }
		57417 { int(Key.left) }
		57418 { int(Key.right) }
		57419 { int(Key.up) }
		57420 { int(Key.down) }
		57421 { int(Key.page_up) }
		57422 { int(Key.page_down) }
		57423 { int(Key.home) }
		57424 { int(Key.end) }
		57425 { int(Key.insert) }
		57426 { int(Key.delete) }
		else { key }
	}
}

fn (e Event) uses_keyboard_report(flags int) bool {
	if flags & kitty_report_all_keys != 0 { return true }
	if flags & (kitty_disambiguate | kitty_report_events) == 0 { return false }
	id := e.key_id()
	return e.ctrl || e.alt || id == int(Key.escape) || id >= 0x110000
}

fn (e Event) keyboard_report(flags int) string {
	key := e.key_id()
	modifiers := 1 + int(e.shift) + 2 * int(e.alt) + 4 * int(e.ctrl) + e.key_extra_modifiers
	action := if flags & kitty_report_events != 0 && e.key_action != .press {
		':${int(e.key_action) + 1}'
	} else {
		''
	}
	for final, id in csi_letter_keys {
		if key == id && final != `R` {
			return '\x1b[1;${modifiers}${action}${final}'
		}
	}
	for number, id in csi_tilde_keys {
		if key == id { return '\x1b[${number};${modifiers}${action}~' }
	}
	code := if e.key_base == 0 && e.text != '' { 0 }
		else if key == int(Key.enter) { 13 }
		else if key >= kitty_private_key_offset + 57344 { key - kitty_private_key_offset }
		else { key }
	if code < 0 || code > 0x10ffff { return '' }
	mut report := '\x1b[${code}'
	if flags & kitty_report_alternates != 0 && e.key_alternates != '' {
		report += ':${e.key_alternates}'
	}
	report += ';${modifiers}${action}'
	if flags & kitty_report_text != 0 && e.key_action != .release {
		if e.text != '' {
			for i, r in e.text.runes() { report += (if i == 0 { ';' } else { ':' }) + int(r).str() }
		} else if !e.ctrl && !e.alt && e.key >= 32 && e.key < 0x110000
			&& !(e.key >= 0x7f && e.key <= 0x9f) {
			report += ';${e.key}'
		}
	}
	return report + 'u'
}

// key_releases_available reports whether the host acknowledged release events for all keys.
pub fn (app &App) key_releases_available() bool {
	required := kitty_report_events | kitty_report_all_keys
	return app.keyboard_flags & required == required
}

fn (app &App) keyboard_recipient() ?&Ctl {
	if !app.terminal_focused || app.popups.len != 0 || app.placement != none || app.finishing
		|| app.manage_mode != .off {
		return none
	}
	window := app.input_window() or { return none }
	if c := app.focus {
		if same_ctl(c.owner_window(), window) && c.visible() && (c.term != none || c.keyboardfn != none) {
			return c
		}
	}
	return if window.keyboardfn != none { window } else { none }
}

fn (mut app App) sync_keyboard_focus() ?&Ctl {
	before := app.keyboard_target
	after := app.keyboard_recipient()
	if same_ctl(before, after) { return after }
	app.keyboard_target = after
	if mut c := before {
		app.report_keyboard_focus(mut c, false)
	}
	if mut c := after {
		if same_ctl(app.keyboard_target, c) && same_ctl(app.keyboard_recipient(), c) {
			app.report_keyboard_focus(mut c, true)
		}
	}
	return after
}

fn (mut app App) report_keyboard_focus(mut c Ctl, focused bool) {
	if !app.can_access(c) || c.destroyed { return }
	if mut term := c.term { term.keyboard_focus(focused) }
	if f := c.keyboardfn {
		if f(mut c, Event{ kind: if focused { .focus_in } else { .focus_out } }, mut app) {
			app.dirty = true
		}
	}
}

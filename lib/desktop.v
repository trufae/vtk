module vtk

import math { max, min }
import os
import strconv
import time

@[params]
pub struct LauncherOptions {
pub:
	category    string
	icon        string
	description string
}

pub fn (mut app App) register(name string, start fn (mut App), options LauncherOptions) {
	app.launchers << Launcher{ name: name, start: start, options: options }
}

pub fn (mut app App) notify(text string, timeout_ms int) &Notice {
	mut notice := &Notice{
		text: text
		due:  if timeout_ms > 0 {
			time.ticks() + timeout_ms
		} else {
			0
		}
	}
	app.notices.insert(0, notice)
	app.dirty = true
	return notice
}

pub fn (mut app App) notice_close(mut notice Notice) {
	if !app.notices.any(it == &notice) { return }
	notice.closed = true
	app.dirty = true
}

fn (app &App) desktop_bar_height() int {
	return int((app.desktop && app.bar_always) || app.windows.any(it.minimized && !it.closed))
}

fn (app &App) bar_height() int {
	return if app.fullscreen_window() == none { app.desktop_bar_height() } else { 0 }
}

fn (app &App) bar_y() int { return if app.bar_top { 0 } else { app.height - 1 } }

fn (app &App) work_area() Rect {
	bar := app.desktop_bar_height()
	return Rect{0, if app.bar_top { bar } else { 0 }, app.width, max(0, app.height - bar)}
}

fn (app &App) display_area() Rect {
	return if app.fullscreen_window() != none { Rect{0, 0, app.width, app.height} } else { app.work_area() }
}

// The clock's drawing and hit area share the same clipped geometry.
fn (app &App) bar_clock_rect() Rect {
	if !app.desktop || !app.bar_clock || app.bar_height() == 0 { return Rect{} }
	return Rect{max(0, app.width - 5), app.bar_y(), min(5, app.width), 1}
}

fn (app &App) bar_start_rect() Rect {
	return Rect{0, app.bar_y(), min(7, app.width), int(app.desktop)}
}

fn (app &App) bar_start_at(x int, y int) bool {
	return app.bar_start_rect().contains(x, y) && !app.bar_clock_rect().contains(x, y)
}

fn (app &App) bar_desktops_rect() Rect {
	if !app.desktop || app.bar_height() == 0 { return Rect{} }
	clock_width := if app.bar_clock { 6 } else { 0 }
	return Rect{8, app.bar_y(), min(app.desktop_count * 3, max(0, app.width - 8 - clock_width)), 1}
}

fn (app &App) bar_buttons_rect() Rect {
	x := if app.desktop { 9 + app.desktop_count * 3 } else { 0 }
	if !app.desktop { return Rect{x, app.bar_y(), app.width, 1} }
	mut slots := app.bar_widget_slots()
	for {
		slots.next() or { break }
	}
	return Rect{x, app.bar_y(), max(0, slots.right - x), 1}
}

fn (app &App) bar_windows() []&Ctl {
	mut windows := app.windows.filter(it.desktop_id == app.active_desktop && !it.closed && (app.desktop || it.minimized))
	windows.sort(a.window_order < b.window_order)
	return windows
}

fn (mut app App) draw_bar() {
	if app.bar_height() == 0 { return }
	t := app.theme
	y := app.bar_y()
	app.screen.fill(Rect{0, y, app.width, 1}, ` `, t.bar_fg, t.bar_bg)
	bar_hover := app.mouse_y == y && app.placement == none && app.popups.len == 0
	hover := bar_hover && app.blocker(none) == none
	if app.desktop {
		app.draw_bar_button(app.bar_start_rect(), '[Start]', bold, app.app_popup != none,
			bar_hover && app.bar_start_at(app.mouse_x, app.mouse_y) && !app.start_menu_blocked())
		old := app.screen.set_clip(app.bar_desktops_rect())
		for i in 1 .. app.desktop_count + 1 {
			active := i == app.active_desktop
			app.draw_bar_button(Rect{8 + (i - 1) * 3, y, 3, 1}, if active { '[${i}]' } else { '[_]' },
				0, active, hover)
		}
		app.screen.restore_clip(old)
	}
	buttons := app.bar_buttons_rect()
	mut x := buttons.x - app.bar_offset
	old := app.screen.set_clip(buttons)
	top := app.input_window()
	for w in app.bar_windows() {
		text := '[= ${w.caption}] '
		width := text_width(text)
		app.draw_bar_button(Rect{x, y, width, 1}, text, 0, same_ctl(top, w), hover)
		x += width
	}
	app.screen.restore_clip(old)
	app.draw_bar_widgets(hover)
	clock := app.bar_clock_rect()
	if clock.w > 0 {
		app.draw_bar_button(clock, time.now().hhmm(), 0, false, hover && app.clock_clicked != none)
	}
}

fn (mut app App) draw_bar_button(r Rect, text string, attr int, selected bool, hover bool) {
	t := app.theme
	fg := if selected { t.sel_fg } else { t.bar_fg }
	base := if selected { t.sel_bg } else { t.bar_bg }
	bg := hover_background(base, fg, hover && app.pointer_in(r) && app.pointer_in(app.screen.clip))
	app.screen.text(r.x, r.y, text, fg, bg, attr)
}

fn (mut app App) layout_notices() {
	area := app.work_area()
	mut y := area.y + area.h - 3
	for mut notice in app.notices {
		if notice.closed { continue }
		w := min(max(20, text_width(notice.text) + 7), max(1, app.width - 2))
		notice.rect = Rect{max(0, app.width - w - 1), y, w, 3}
		y -= 4
	}
}

fn (mut app App) draw_notices() {
	t := app.theme
	for notice in app.notices {
		if notice.closed || !app.screen.paints(notice.rect) { continue }
		y, w := notice.rect.y, notice.rect.w
		if y >= 0 {
			app.screen.fill(notice.rect, ` `, t.fg, t.bg)
			app.screen.frame(notice.rect, false, t.frame, t.bg)
			old := app.screen.set_clip(Rect{notice.rect.x + 2, y + 1, max(0, w - 7), 1})
			app.screen.text(notice.rect.x + 2, y + 1, notice.text, t.fg, t.bg, 0)
			app.screen.restore_clip(old)
			app.screen.text(notice.rect.x + w - 4, y + 1, '[x]', t.btn_bg, t.bg, 0)
		}
	}
}

fn launcher_action(mut c Ctl, mut app App) {
	if c.data >= 0 && c.data < app.launchers.len {
		launcher := app.launchers[int(c.data)]
		launcher.start(mut app)
	}
}

fn desktop_action(mut c Ctl, mut app App) {
	match c.data {
		1 { app.settings_dialog() }
		2 { app.quit() }
		3 {
			app.terminal_window() or {
				app.notify(err.msg(), 3000)
				return
			}
		}
		else {}
	}
}

fn run_command_dialog(mut _ Ctl, mut app App) {
	input := app.prompt_for(none, 'Run', 'Command', '') or { return }
	command := os.split_args(input) or {
		app.notify(err.msg(), 3000)
		return
	}
	if command.len == 0 || command[0] == '' { return }
	if run := app.run_command {
		if run(command, mut app) { return }
	}
	app.terminal_window(command: command, keep_open: true) or {
		app.notify(err.msg(), 3000)
		return
	}
}

fn (launcher Launcher) label(ascii bool) string {
	icon := app_icon(launcher.options.icon)
	if icon == '' || (ascii && !is_ascii(icon)) { return launcher.name }
	return '${icon} ${launcher.name}'
}

pub fn (mut app App) app_menu(x int, y int) {
	if !app.desktop || app.start_menu_blocked() { return }
	anchored := x == 0 && y == app.bar_y() && app.bar_height() > 0
	if anchored && app.app_popup != none {
		app.close_popups()
		return
	}
	if anchored && (app.height < 4 || app.width < 7) { return }
	mut menu := context_menu()
	mut programs := context_menu()
	programs.caption = 'Programs'
	launchers_menu := if app.start_programs { programs } else { menu }
	mut groups := map[string]&Ctl{}
	for i, launcher in app.launchers {
		category := launcher.options.category
		mut target := if category == '' {
			launchers_menu
		} else {
			groups[category] or {
				submenu := programs.add_menu(category)
				groups[category] = submenu
				submenu
			}
		}
		mut item := target.menu_item(launcher.label(app.screen.ascii), launcher_action,
			description: launcher.options.description)
		item.data = i
	}
	category := terminal_info.category_label()
	mut utilities := groups[category] or { programs.add_menu(category) }
	mut terminal_item := utilities.menu_item(terminal_info.name, desktop_action,
		description: terminal_info.description)
	terminal_item.data = 3
	menu.add(mut programs)
	menu.menu_separator()
	mut settings := menu.menu_item('Settings...', desktop_action)
	settings.data = 1
	if info := app.desktop_info {
		menu.menu_item('About', fn [info] (mut _ Ctl, mut app App) {
			app.about_app_for(none, info)
		})
	}
	menu.menu_item('Run...', run_command_dialog)
	menu.menu_separator()
	mut quit := menu.menu_item('Quit', desktop_action)
	quit.data = 2
	app.show_menu(menu, x, y)
	if anchored && app.popups.len > 0 {
		app.app_popup = app.popups[0]
		app.popup_at_bar = true
		app.layout_popups()
	}
}

fn (app &App) bar_scroll_limit(buttons Rect) int {
	mut width := 0
	for w in app.windows {
		if w.desktop_id == app.active_desktop && !w.closed && (app.desktop || w.minimized) {
			width += text_width(w.caption) + 5
		}
	}
	return max(0, width - buttons.w)
}

fn (mut app App) bar_mouse(e Event) bool {
	if app.bar_height() == 0 || e.y != app.bar_y() { return false }
	if e.pressed && !e.motion && e.button in [.left, .middle, .right] && app.bar_start_at(e.x, e.y) {
		app.app_menu(0, e.y)
		return true
	}
	if app.blocker(none) != none { return true }
	if e.button in [.wheel_left, .wheel_right] { return true }
	if e.button in [.wheel_up, .wheel_down] {
		if app.repeats_wheel(e, none) { return true }
		limit := app.bar_scroll_limit(app.bar_buttons_rect())
		offset := int(math.clip(i64(app.bar_offset) + i64(app.wheel_delta(e)), 0, i64(limit)))
		if offset != app.bar_offset {
			app.bar_offset = offset
			app.invalidate_area(Rect{0, app.bar_y(), app.width, 1})
		}
		return true
	}
	if !e.pressed || e.motion { return true }
	if e.button in [.left, .middle, .right] && app.bar_widget_mouse(e) { return true }
	if app.bar_clock_rect().contains(e.x, e.y) {
		if e.button in [.left, .middle, .right] {
			if f := app.clock_clicked {
				app.dirty = true
				f(e, mut app)
			}
		}
		return true
	}
	if e.button == .left && app.bar_desktops_rect().contains(e.x, e.y) {
		app.switch_desktop((e.x - 8) / 3 + 1)
		return true
	}
	buttons := app.bar_buttons_rect()
	if !buttons.contains(e.x, e.y) { return true }
	mut x := buttons.x - app.bar_offset
	for mut w in app.bar_windows() {
		width := text_width(w.caption) + 5
		if e.x >= x && e.x < x + width {
			if e.button == .right || (e.button == .left && e.x == x + 1) {
				app.window_menu(mut w, e.x, e.y)
			} else {
				app.raise(mut w)
			}
			return true
		}
		x += width
	}
	return true
}

pub fn (mut app App) settings_file(path string) { app.settings_path = path }

fn (app &App) settings_filename() string {
	return if app.settings_path != '' {
		app.settings_path
	} else {
		os.join_path(os.home_dir(), 'vtk.ini')
	}
}

pub fn (mut app App) settings_load() ! {
	text := os.read_file(app.settings_filename())!
	mut move, mut resize := app.move_key, app.resize_key
	mut shortcuts := map[WindowShortcut]string{}
	mut bar_preferences := map[string]bool{}
	mut in_section := false
	mut has_wheel_lines := false
	mut theme_fields := map[string]bool{}
	for line in text.split_into_lines() {
		trim := line.trim_space()
		if trim.starts_with('[') {
			in_section = trim == '[vtk]'
			continue
		}
		if !in_section || trim.starts_with('#') || trim.starts_with(';') { continue }
		parts := trim.split_nth('=', 2)
		if parts.len != 2 { continue }
		key, value := parts[0].trim_space(), parts[1].trim_space()
		if action := window_shortcut_setting(key) {
			shortcuts[action] = value
			continue
		}
		if key.starts_with('bar_widget.') {
			id := key['bar_widget.'.len..]
			if valid_bar_widget_id(id) && value in ['0', '1'] { bar_preferences[id] = value == '1' }
			continue
		}
		match key {
			'move_key' { move = parse_binding(value) or { move } }
			'resize_key' { resize = parse_binding(value) or { resize } }
			'bar_always' { app.bar_always = value == '1' }
			'bar_top' { app.bar_top = value == '1' }
			'bar_clock' { app.bar_clock = value == '1' }
			'desktop_count' { app.set_desktop_count(value.int()) }
			'window_shadow' { app.window_shadow = value == '1' }
			'dim_inactive' { app.dim_inactive = value == '1' }
			'title_gradient' { app.title_gradient = value == '1' }
			'macos_buttons' { app.macos_buttons = value == '1' }
			'mouse_cursor' { app.set_mouse_cursor(MouseCursor{ ...app.mouse_cursor, enabled: value == '1' }) }
			'mouse_cursor_transparent' { app.set_mouse_cursor(MouseCursor{ ...app.mouse_cursor, transparent: value == '1' }) }
			'wheel_lines', 'terminal_wheel_lines' {
				if has_wheel_lines && key == 'terminal_wheel_lines' { continue }
				lines := strconv.atoi(value) or { continue }
				if lines > 0 {
					app.wheel_lines = lines
					has_wheel_lines = key == 'wheel_lines'
				}
			}
			'vim_mode' { app.vim_set(value == '1') }
			'ascii' { app.theme.ascii = value == '1' }
			else {
				app.load_theme_field(key, value.int())
				theme_fields[key] = true
			}
		}
	}
	// Older files have only a title foreground and a focus background. Fill in
	// their missing partners without replacing the saved palette or custom colors.
	if theme_fields['title'] && !theme_fields['title_bg'] {
		app.theme.title_bg = if app.theme.title == black { white } else if app.theme.bg == black { blue } else { black }
	}
	if theme_fields['focus_bg'] && !theme_fields['focus_fg'] {
		t := app.theme
		app.theme.focus_fg = if t.focus_bg == t.field_bg { t.field_fg }
			else if t.focus_bg == t.sel_bg { t.sel_fg }
			else if t.focus_bg == t.tool_bg { t.tool_fg }
			else if t.focus_bg == t.bg { t.fg }
			else { t.btn_fg }
	}
	if !theme_fields['title_bg_end'] {
		app.theme.title_bg_end = default_title_gradient_end(app.theme.title_bg, app.theme.title, false)
	}
	if !theme_fields['inactive_title_bg_end'] {
		if app.theme.inactive_title_bg == black {
			t := theme_default()
			app.theme.inactive_title = t.inactive_title
			app.theme.inactive_title_bg = t.inactive_title_bg
		}
		app.theme.inactive_title_bg_end = default_title_gradient_end(app.theme.inactive_title_bg, app.theme.inactive_title, true)
	}
	app.set_keys(move, resize)
	app.bar_widget_preferences = bar_preferences
	app.dirty = true
	app.set_window_keys(shortcuts)!
}

fn window_shortcut_setting(key string) ?WindowShortcut {
	for action, _ in default_window_keys {
		if key == '${action}_key' { return action }
	}
	return none
}
fn (mut app App) load_theme_field(name string, value int) {
	$for field in Theme.fields {
		$if field.typ is int {
			if name == field.name { app.theme.$(field.name) = value }
		}
	}
}

pub fn (app &App) settings_saved() bool {
	text := os.read_file(app.settings_filename()) or { return false }
	start, _ := ini_section(text.split('\n'), '[vtk]')
	return start >= 0
}

pub fn (app &App) settings_save() ! {
	mut lines := ['move_key = ${app.move_key}', 'resize_key = ${app.resize_key}',
		'bar_always = ${int(app.bar_always)}', 'bar_top = ${int(app.bar_top)}',
		'desktop_count = ${app.desktop_count}',
		'bar_clock = ${int(app.bar_clock)}', 'window_shadow = ${int(app.window_shadow)}',
		'dim_inactive = ${int(app.dim_inactive)}', 'mouse_cursor = ${int(app.mouse_cursor.enabled)}',
		'mouse_cursor_transparent = ${int(app.mouse_cursor.transparent)}',
		'wheel_lines = ${max(1, app.wheel_lines)}',
		'title_gradient = ${int(app.title_gradient)}',
		'macos_buttons = ${int(app.macos_buttons)}',
		'vim_mode = ${int(app.vim_mode)}', 'ascii = ${int(app.theme.ascii)}']
	mut ids := app.bar_widget_preferences.keys()
	ids.sort()
	for id in ids {
		lines << 'bar_widget.${id} = ${int(app.bar_widget_preferences[id])}'
	}
	for action, _ in default_window_keys {
		lines << '${action}_key = ${app.window_key(action)}'
	}
	$for field in Theme.fields {
		$if field.typ is int {
			value := app.theme.$(field.name)
			lines << '${field.name} = ${value}'
		}
	}
	path := app.settings_filename()
	mut guard := lock_ini(path)!
	defer { guard.release() }
	text := read_optional_ini(path)!
	save_atomic(path, replace_ini_section(text, '[vtk]', lines))!
}

pub fn (mut app App) settings_reset() ! {
	app.theme = theme_default()
	app.bar_always = true
	app.bar_top = false
	app.bar_clock = true
	app.bar_widget_preferences = map[string]bool{}
	app.window_shadow = true
	app.dim_inactive = true
	app.title_gradient = false
	app.macos_buttons = false
	app.set_desktop_count(1)
	app.set_mouse_cursor(MouseCursor{ ...app.mouse_cursor, enabled: false, transparent: false })
	app.wheel_lines = default_wheel_lines
	app.move_key = default_move_key
	app.resize_key = default_resize_key
	app.window_keys = default_window_keymap()
	app.vim_set(false)
	if app.settings_saved() {
		path := app.settings_filename()
		mut guard := lock_ini(path)!
		defer { guard.release() }
		text := read_optional_ini(path)!
		updated := replace_ini_section(text, '[vtk]', [])
		if updated == '' {
			if os.exists(path) { os.rm(path)! }
		} else {
			save_atomic(path, updated)!
		}
	}
	app.dirty = true
}

@[heap]
struct Settings {
mut:
	palette      Theme
	theme        &Ctl @[required]
	desktop      &Ctl @[required]
	desktop_preview &Ctl @[required]
	bar          &Ctl @[required]
	bar_top      &Ctl @[required]
	clock        &Ctl @[required]
	bar_widgets  &Ctl @[required]
	bar_widget_edits map[string]bool
	desktops     &Ctl @[required]
	desktops_minus &Ctl @[required]
	desktops_plus &Ctl @[required]
	desktops_label &Ctl @[required]
	shadow       &Ctl @[required]
	dim          &Ctl @[required]
	gradient     &Ctl @[required]
	macos_buttons &Ctl @[required]
	mouse_cursor &Ctl @[required]
	mouse_cursor_transparent &Ctl @[required]
	wheel_lines  &Ctl @[required]
	vim          &Ctl @[required]
	move         &Ctl @[required]
	resize       &Ctl @[required]
}

fn (mut s Settings) update_desktop_color() {
	s.desktop.set_text('#${color_as_rgb(s.palette.desk_bg):06x}...')
	s.desktop_preview.value = s.palette.desk_bg
}

fn settings_theme_changed(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	preset := Preset.from(clamp(c.value, 0, theme_names.len - 1)) or { return }
	s.palette = theme_preset(preset)
	if c.value == int(Preset.wineight) { s.gradient.set_value(1, notify: false) }
	s.update_desktop_color()
	app.dirty = true
}

fn settings_desktop_color(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	if rgb := app.color_pick(c.owner_window(), 'Desktop background', color_as_rgb(s.palette.desk_bg)) {
		s.palette.desk_bg = 0x1000000 | rgb
		s.update_desktop_color()
		app.dirty = true
	}
}

fn (mut s Settings) update_desktops(count int) {
	s.desktops.set_value(clamp(count, 1, 4))
	s.desktops_minus.disabled = s.desktops.value == 1
	s.desktops_plus.disabled = s.desktops.value == 4
	s.desktops_label.set_text(s.desktops.value.str())
}

fn settings_desktops_changed(mut c Ctl, mut _ App) {
	mut s := c.context[Settings]() or { return }
	s.update_desktops(s.desktops.value + int(c.data))
}

fn (mut s Settings) rebuild_bar_widgets(mut app App) {
	for mut row in s.bar_widgets.children() { app.destroy_ctl(mut row) }
	if app.bar_widgets.len == 0 {
		mut empty := label('No desktop bar widgets registered')
		s.bar_widgets.add(mut empty)
		return
	}
	for i, widget in app.bar_widgets {
		id := widget.id
		enabled := s.bar_widget_edits[id] or { app.bar_widget_is_enabled(&app.bar_widgets[i]) }
		mut row := box(false)
		mut option := checkbox(widget.options.label, enabled)
		option.expand = true
		option.set_context(s)
		option.changed = fn [id] (mut c Ctl, mut _ App) {
			mut state := c.context[Settings]() or { return }
			state.bar_widget_edits[id] = c.value != 0
		}
		row.add(mut option)
		if widget.options.on_configure != none {
			mut configure := button('Configure...')
			configure.changed = fn [id] (mut c Ctl, mut app App) {
				owner := c.owner_window() or { return }
				at := app.bar_widget_index(id)
				if at < 0 { return }
				if run := app.bar_widgets[at].options.on_configure { run(owner, mut app) }
			}
			row.add(mut configure)
		}
		s.bar_widgets.add(mut row)
	}
}

fn (mut app App) refresh_bar_widget_settings() {
	for w in app.windows {
		if w.closed { continue }
		if mut s := w.context[Settings]() { s.rebuild_bar_widgets(mut app) }
	}
}

fn settings_apply(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	if c.data == 2 {
		app.settings_reset() or { app.notify(err.msg(), 2500) }
		s.palette = app.theme
		s.update_desktop_color()
		s.theme.set_value(0, notify: false)
		s.bar.set_value(int(app.bar_always), notify: false)
		s.bar_top.set_value(int(app.bar_top), notify: false)
		s.clock.set_value(int(app.bar_clock), notify: false)
		s.bar_widget_edits = map[string]bool{}
		s.rebuild_bar_widgets(mut app)
		s.update_desktops(app.desktop_count)
		s.shadow.set_value(int(app.window_shadow), notify: false)
		s.dim.set_value(int(app.dim_inactive), notify: false)
		s.gradient.set_value(int(app.title_gradient), notify: false)
		s.macos_buttons.set_value(int(app.macos_buttons), notify: false)
		s.mouse_cursor.set_value(int(app.mouse_cursor.enabled), notify: false)
		s.mouse_cursor_transparent.set_value(int(app.mouse_cursor.transparent), notify: false)
		s.wheel_lines.set_text(app.wheel_lines.str())
		s.vim.set_value(int(app.vim_mode), notify: false)
		s.move.set_text(app.move_key.str())
		s.resize.set_text(app.resize_key.str())
		return
	}
	lines := strconv.atoi(s.wheel_lines.text().trim_space()) or { 0 }
	if lines < 1 {
		app.notify('Enter a positive mouse wheel step', 2500)
		return
	}
	move := parse_binding(s.move.text()) or {
		app.notify(err.msg(), 2500)
		return
	}
	resize := parse_binding(s.resize.text()) or {
		app.notify(err.msg(), 2500)
		return
	}
	if !app.set_keys(move, resize) {
		app.notify('Move and Resize shortcuts must differ', 2500)
		return
	}
	app.theme = s.palette
	app.bar_always = s.bar.value != 0
	app.bar_top = s.bar_top.value != 0
	app.bar_clock = s.clock.value != 0
	for id, enabled in s.bar_widget_edits { app.set_bar_widget_enabled(id, enabled) }
	s.bar_widget_edits = map[string]bool{}
	app.window_shadow = s.shadow.value != 0
	app.dim_inactive = s.dim.value != 0
	app.title_gradient = s.gradient.value != 0
	app.macos_buttons = s.macos_buttons.value != 0
	app.set_desktop_count(s.desktops.value)
	app.set_mouse_cursor(MouseCursor{
		...app.mouse_cursor
		enabled: s.mouse_cursor.value != 0
		transparent: s.mouse_cursor_transparent.value != 0
	})
	app.wheel_lines = lines
	app.vim_set(s.vim.value != 0)
	if c.data == 1 {
		app.settings_save() or {
			app.notify(err.msg(), 2500)
			return
		}
	}
	app.dirty = true
}

fn add_settings_tab(mut strip Ctl, title string, mut form Ctl) {
	form.measure()
	mut viewport := scroll()
	viewport.min_w = form.pw + int(viewport.scrollbar)
	viewport.min_h = min(form.ph, 10)
	viewport.add(mut form)
	strip.add_tab(title, mut viewport)
}

pub fn (mut app App) settings_dialog() {
	mut s := &Settings{
		palette: app.theme
		theme: combo()
		desktop: button('')
		desktop_preview: canvas(2, 1, draw_color_preview)
		bar: checkbox('Always show window bar', app.bar_always)
		bar_top: checkbox('Window bar at top', app.bar_top)
		clock: checkbox('Clock', app.bar_clock)
		bar_widgets: box(true)
		shadow: checkbox('Window shadows', app.window_shadow)
		dim: checkbox('Dim inactive windows', app.dim_inactive)
		gradient: checkbox('Gradient window titles', app.title_gradient)
		macos_buttons: checkbox('macOS window buttons', app.macos_buttons)
		mouse_cursor: checkbox('Block mouse cursor', app.mouse_cursor.enabled)
		mouse_cursor_transparent: checkbox('Transparent block mouse cursor', app.mouse_cursor.transparent)
		wheel_lines: entry(max(1, app.wheel_lines).str(), 0)
		vim: checkbox('Vim mode', app.vim_mode)
		move: entry(app.move_key.str(), 0)
		resize: entry(app.resize_key.str(), 0)
		desktops_minus: button('-')
		desktops: progress()
		desktops_plus: button('+')
		desktops_label: label('')
	}
	mut appearance := box(true)
	mut desktop := box(true)
	mut input := box(true)
	mut spacer := label('')
	appearance.add(mut spacer)
	s.theme.text_align = .center
	for name in theme_names {
		s.theme.add_item(name)
	}
	s.theme.set_value(0)
	for i in 0 .. theme_names.len {
		preset := theme_preset(Preset.from(i) or { continue })
		if Theme{ ...app.theme, desk_bg: preset.desk_bg } == preset { s.theme.set_value(i) }
	}
	s.theme.set_context(s)
	s.theme.changed = settings_theme_changed
	mut theme_row := box(false)
	mut theme_label := label('Theme:')
	theme_row.add(mut theme_label)
	s.theme.expand = true
	theme_row.add(mut s.theme)
	appearance.add(mut theme_row)
	mut desktop_row := box(false)
	mut desktop_label := label('Desktop background:')
	desktop_row.add(mut desktop_label)
	s.desktop.set_context(s)
	s.desktop.changed = settings_desktop_color
	desktop_row.add(mut s.desktop)
	desktop_row.add(mut s.desktop_preview)
	s.update_desktop_color()
	appearance.add(mut desktop_row)
	s.move.expand = false
	s.move.col = 1
	s.resize.expand = false
	s.resize.col = 1
	s.resize.row = 1
	s.wheel_lines.col = 1
	s.wheel_lines.row = 2
	appearance.add(mut s.shadow)
	appearance.add(mut s.dim)
	appearance.add(mut s.gradient)
	appearance.add(mut s.macos_buttons)
	desktop.add(mut s.bar)
	desktop.add(mut s.bar_top)
	desktop.add(mut s.clock)
	input.add(mut s.mouse_cursor)
	input.add(mut s.mouse_cursor_transparent)
	input.add(mut s.vim)
	mut desktop_count_row := box(false)
	mut desktop_count_label := label('Virtual desktops:')
	s.desktops_minus.set_context(s)
	s.desktops_minus.data = -1
	s.desktops_minus.changed = settings_desktops_changed
	s.desktops.blocky = true
	s.desktops.high = 4
	s.desktops.expand = false
	s.desktops_plus.set_context(s)
	s.desktops_plus.data = 1
	s.desktops_plus.changed = settings_desktops_changed
	s.update_desktops(app.desktop_count)
	desktop_count_row.add(mut desktop_count_label)
	desktop_count_row.add(mut s.desktops_minus)
	desktop_count_row.add(mut s.desktops)
	desktop_count_row.add(mut s.desktops_plus)
	desktop_count_row.add(mut s.desktops_label)
	desktop.add(mut desktop_count_row)
	mut fields := grid()
	mut move_label := label('Move shortcut')
	fields.add(mut move_label)
	fields.add(mut s.move)
	mut resize_label := label('Resize shortcut')
	resize_label.row = 1
	fields.add(mut resize_label)
	fields.add(mut s.resize)
	mut wheel_label := label('Mouse wheel step')
	wheel_label.row = 2
	fields.add(mut wheel_label)
	fields.add(mut s.wheel_lines)
	input.add(mut fields)
	mut strip := tabs()
	strip.set_tab_style(.button)
	add_settings_tab(mut strip, 'Appearance', mut appearance)
	add_settings_tab(mut strip, 'Desktop', mut desktop)
	add_settings_tab(mut strip, 'Input', mut input)
	s.rebuild_bar_widgets(mut app)
	add_settings_tab(mut strip, 'Bar widgets', mut s.bar_widgets)
	mut body := box(true)
	body.add(mut strip)
	mut row := button_bar()
	for i, text in ['Apply', 'Save', 'Reset'] {
		mut b := button(text)
		b.data = i
		b.set_context(s)
		b.changed = settings_apply
		row.add(mut b)
	}
	mut close := dialog_button('Close', false)
	row.add(mut close)
	body.add(mut row)
	mut w := app.dialog('Settings', mut body)
	w.set_context(s)
	app.modal_for(mut w, none, scope: .screen)
	app.destroy_ctl(mut w)
}

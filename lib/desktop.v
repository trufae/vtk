module vtk

import json2
import math { max, min }
import os
import strconv
import time

@[params]
pub struct LauncherOptions {
pub:
	category    string
	icon        string
	icon_id     string
	icon_art    string
	description string
}

pub struct DesktopSurface {
pub:
	directory string
	paint     ?DesktopPaintCallback
	mouse     ?DesktopMouseCallback
	// Receives captured left-button events after mouse handles a press. A
	// missing event cancels the gesture without dropping.
	drag      ?DesktopDragCallback
	refresh   ?fn (mut App)
}

fn (mut app App) cancel_desktop_drag() {
	if drag := app.desktop_drag {
		app.desktop_drag = none
		drag(none, mut app)
	}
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

// desktop_area is the area available to desktop icons behind the windows.
pub fn (app &App) desktop_area() ?Rect {
	if !app.desktop || app.fullscreen_window() != none { return none }
	return app.work_area()
}

fn (app &App) bar_start_rect(end int) Rect {
	return Rect{0, app.bar_y(), min(7, end), int(app.desktop)}
}

fn (app &App) bar_start_at(x int, y int) bool {
	return app.bar_start_rect(app.bar_controls_end()).contains(x, y)
}

fn (app &App) bar_desktops_rect(end int) Rect {
	if !app.desktop || app.bar_height() == 0 { return Rect{} }
	return Rect{8, app.bar_y(), min(app.desktop_count * 3, max(0, end - 8)), 1}
}

fn (app &App) bar_buttons_rect() Rect {
	return app.bar_buttons_until(app.bar_controls_end())
}

fn (app &App) bar_buttons_until(end int) Rect {
	x := if app.desktop { 9 + app.desktop_count * 3 } else { 0 }
	return Rect{x, app.bar_y(), max(0, end - x), 1}
}

fn (app &App) bar_windows() []&Ctl {
	mut windows := app.windows.filter(it.desktop_id == app.active_desktop && !it.closed && (app.desktop || it.minimized))
	windows.sort(a.window_order < b.window_order)
	return windows
}

fn (app &App) bar_window_rect(window &Ctl) ?Rect {
	if window.hidden || window.disabled || app.blocker(window) != none { return none }
	buttons := app.bar_buttons_rect()
	mut x := buttons.x - app.bar_offset
	for w in app.bar_windows() {
		width := text_width(w.caption) + 5
		if same_ctl(w, window) {
			rect := Rect{x, buttons.y, width, 1}.intersection(buttons)
			if rect.w > 0 { return rect }
			return none
		}
		x += width
	}
	return none
}

fn (mut app App) draw_bar() {
	if app.bar_height() == 0 { return }
	t := app.theme
	y := app.bar_y()
	app.screen.fill(Rect{0, y, app.width, 1}, ` `, t.bar_fg, t.bar_bg)
	bar_hover := app.mouse_y == y && app.placement == none && app.popups.len == 0
	hover := bar_hover && app.blocker(none) == none
	end := app.bar_controls_end()
	if app.desktop {
		start := app.bar_start_rect(end)
		old := app.screen.set_clip(start)
		app.draw_bar_button(start, '[Start]', bold, app.app_popup != none,
			bar_hover && !app.start_menu_blocked())
		app.screen.restore_clip(old)
		desktops_clip := app.screen.set_clip(app.bar_desktops_rect(end))
		for i in 1 .. app.desktop_count + 1 {
			active := i == app.active_desktop
			app.draw_bar_button(Rect{8 + (i - 1) * 3, y, 3, 1}, if active { '[${i}]' } else { '[_]' },
				0, active, hover)
		}
		app.screen.restore_clip(desktops_clip)
	}
	buttons := app.bar_buttons_until(end)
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

fn (launcher Launcher) label(app &App) string {
	if launcher.options.icon == '' && launcher.options.icon_id == '' { return launcher.name }
	icon := app.app_icon(launcher.options.icon_id, launcher.name, launcher.options.icon, '', false)
	return '${icon.text()} ${launcher.name}'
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
		mut item := target.menu_item(launcher.label(app), launcher_action,
			description: launcher.options.description)
		item.data = i
	}
	category := terminal_info.category_label()
	mut utilities := groups[category] or { programs.add_menu(category) }
	terminal_label := if icon := app.icon_pack['app-terminal.1x1'] {
		'${icon.text()} ${terminal_info.name}'
	} else {
		terminal_info.name
	}
	mut terminal_item := utilities.menu_item(terminal_label, desktop_action,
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
	app.show_menu(menu, x, y, none)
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

fn (mut app App) clamp_bar_offset() {
	if app.bar_offset > 0 && app.bar_height() > 0 {
		app.bar_offset = min(app.bar_offset, app.bar_scroll_limit(app.bar_buttons_rect()))
	}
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
	end := app.bar_controls_end()
	context_click := e.is_context_click()
	if app.bar_desktops_rect(end).contains(e.x, e.y) {
		desktop_id := (e.x - 8) / 3 + 1
		if context_click {
			app.desktop_button_menu(desktop_id, e.x, e.y)
		} else if e.button == .left {
			app.switch_desktop(desktop_id)
		}
		return true
	}
	buttons := app.bar_buttons_until(end)
	if buttons.contains(e.x, e.y) {
		mut x := buttons.x - app.bar_offset
		for mut w in app.bar_windows() {
			width := text_width(w.caption) + 5
			if e.x >= x && e.x < x + width {
				if context_click || (e.button == .left && e.x == x + 1) {
					app.window_menu(mut w, e.x, e.y)
				} else {
					app.raise(mut w)
				}
				return true
			}
			x += width
		}
	}
	return true
}

fn (mut app App) desktop_button_menu(desktop_id int, x int, y int) {
	mut menu := context_menu()
	mut activate := menu.menu_item('Switch to Desktop ${desktop_id}', fn [desktop_id] (mut _ Ctl, mut app App) {
		app.switch_desktop(desktop_id)
	})
	activate.disabled = desktop_id == app.active_desktop
	if w := app.input_window() {
		mut move := target_menu_item(mut menu, w, 'Move active window here', fn [desktop_id] (mut target Ctl, mut app App) {
			app.move_window_to_desktop(mut target, desktop_id)
		})
		move.disabled = desktop_id == app.active_desktop || w.is_modal()
	}
	app.open_bar_menu(menu, x, y)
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
	mut legacy_clock := ?bool(none)
	mut in_section := false
	mut has_wheel_lines := false
	mut theme_fields := map[string]bool{}
	mut background := DesktopBackground{}
	mut icon_style := default_icon_style
	mut icon_background := true
	mut icon_extensions := false
	mut picture_thumbnails := false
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
			'bar_clock' { legacy_clock = value == '1' }
			'clock_12_hour' { app.clock_12_hour = value == '1' }
			'desktop_count' { app.set_desktop_count(value.int()) }
			'desktop_background' {
				background.kind = match value {
					'gradient' { .gradient }
					'picture' { .picture }
					else { .color }
				}
			}
			'desktop_gradient_end' { background.gradient_end = strconv.atoi(value) or { background.gradient_end } }
			'desktop_picture' { background.picture_path = json2.decode[string](value) or { '' } }
			'icon_style' { icon_style = value }
			'icon_background' { icon_background = value != '0' }
			'icon_extensions' { icon_extensions = value == '1' }
			'picture_thumbnails' { picture_thumbnails = value == '1' }
			'window_border' {
				app.window_border = match value {
					'single' { .single }
					'none' { .none }
					'braille' { .braille }
					'sides' { .sides }
					else { .double }
				}
			}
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
	if enabled := legacy_clock {
		if desktop_clock_id !in bar_preferences { bar_preferences[desktop_clock_id] = enabled }
	}
	app.bar_widget_preferences = bar_preferences
	if background.picture_path != '' {
		if picture := load_desktop_picture(background.picture_path) { background.picture = picture }
	}
	app.background = background
	app.set_icon_style(icon_style)
	app.icon_background = icon_background
	app.icon_extensions = icon_extensions
	app.picture_thumbnails = picture_thumbnails
	app.update_clock_text(time.now())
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
		'desktop_background = ${app.background.kind}',
		'desktop_gradient_end = ${app.background.gradient_end}',
		'icon_style = ${app.icon_style}',
		'icon_background = ${int(app.icon_background)}',
		'icon_extensions = ${int(app.icon_extensions)}',
		'picture_thumbnails = ${int(app.picture_thumbnails)}',
		'window_border = ${app.window_border}',
		'clock_12_hour = ${int(app.clock_12_hour)}', 'window_shadow = ${int(app.window_shadow)}',
		'dim_inactive = ${int(app.dim_inactive)}', 'mouse_cursor = ${int(app.mouse_cursor.enabled)}',
		'mouse_cursor_transparent = ${int(app.mouse_cursor.transparent)}',
		'wheel_lines = ${max(1, app.wheel_lines)}',
		'title_gradient = ${int(app.title_gradient)}',
		'macos_buttons = ${int(app.macos_buttons)}',
		'vim_mode = ${int(app.vim_mode)}', 'ascii = ${int(app.theme.ascii)}']
	if app.background.picture_path != '' {
		lines << 'desktop_picture = ${json2.encode(app.background.picture_path)}'
	}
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
	app.background = DesktopBackground{}
	app.set_icon_style(default_icon_style)
	app.icon_background = true
	app.icon_extensions = false
	app.picture_thumbnails = false
	app.bar_always = true
	app.bar_top = false
	app.clock_12_hour = false
	app.update_clock_text(time.now())
	app.bar_widget_preferences = map[string]bool{}
	app.window_border = .double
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

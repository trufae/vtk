module vtk

import math { max, min }
import os
import strconv

@[heap]
struct Settings {
mut:
	tabs                     &Ctl @[required]
	theme                    &Ctl @[required]
	border                   &Ctl @[required]
	icons                    &Ctl @[required]
	icon_background          &Ctl @[required]
	icon_extensions          &Ctl @[required]
	picture_thumbnails       &Ctl @[required]
	icon_styles              []string
	background_mode          &Ctl @[required]
	background_color         &Ctl @[required]
	gradient_end             &Ctl @[required]
	picture                  &Ctl @[required]
	bar_top                  &Ctl @[required]
	bar_widgets              &Ctl @[required]
	desktops                 &Ctl @[required]
	desktops_minus           &Ctl @[required]
	desktops_plus            &Ctl @[required]
	desktops_label           &Ctl @[required]
	shadow                   &Ctl @[required]
	dim                      &Ctl @[required]
	gradient                 &Ctl @[required]
	macos_buttons            &Ctl @[required]
	mouse_cursor             &Ctl @[required]
	mouse_cursor_transparent &Ctl @[required]
	wheel_lines              &Ctl @[required]
	vim                      &Ctl @[required]
	move                     &Ctl @[required]
	resize                   &Ctl @[required]
}

fn (s &Settings) bind(mut control Ctl, changed Callback) {
	control.set_context(s)
	control.changed = changed
}

fn (w &Ctl) fit_settings_tabs() {
	mut s := w.context[Settings]() or { return }
	// Leave a row for the active page and another for the dialog buttons.
	s.tabs.set_tab_style(if w.content_rect().h >= 5 { .classic } else { .button })
}

fn (mut s Settings) update_background(app &App) {
	kind := app.background.kind
	s.background_mode.set_value(int(kind), notify: false)
	s.background_color.hidden = kind == .picture
	s.gradient_end.hidden = kind != .gradient
	s.picture.hidden = kind != .picture
	name := if kind == .gradient { 'Start' } else { 'Color' }
	s.background_color.set_text('${name} #${color_as_rgb(app.theme.desk_bg):06x}...')
	s.gradient_end.set_text('End #${color_as_rgb(app.background.gradient_end):06x}...')
	s.picture.tooltip = app.background.picture_path
}

fn settings_theme_changed(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	preset := Preset.from(c.value) or { return }
	color := app.theme.desk_bg
	app.theme = theme_preset(preset)
	if app.background.kind != .color { app.theme.desk_bg = color }
	if preset == .wineight { s.gradient.set_value(1) }
	s.update_background(app)
}

fn settings_desktop_color(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	end := c == s.gradient_end
	color := if end { app.background.gradient_end } else { app.theme.desk_bg }
	title := if end { 'Gradient end color' } else { 'Desktop background' }
	rgb := app.color_pick(c.owner_window(), title, color_as_rgb(color)) or { return }
	if end {
		app.background.gradient_end = 0x1000000 | rgb
	} else {
		app.theme.desk_bg = 0x1000000 | rgb
	}
	s.update_background(app)
	app.dirty = true
}

fn (mut app App) choose_desktop_picture(owner ?&Ctl) {
	directory := os.dir(app.background.picture_path)
	path := app.pick_file(owner, 'Choose desktop picture', if os.is_dir(directory) { directory } else { os.home_dir() }, '', false) or { return }
	picture := load_desktop_picture(path) or {
		app.notify('Could not open desktop picture: ${err.msg()}', 3500)
		return
	}
	app.background.picture_path = path
	app.background.picture = picture
	app.background.kind = .picture
	app.dirty = true
}

fn settings_background_changed(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	kind := DesktopBackgroundKind.from(s.background_mode.value) or { return }
	if c == s.picture || (kind == .picture && app.background.picture == none) {
		app.choose_desktop_picture(c.owner_window())
	} else {
		app.background.kind = kind
	}
	s.update_background(app)
}

fn draw_settings_background(mut c Ctl, mut screen Screen) {
	app := c.root().app or { return }
	app.background.draw(mut screen, c.rect(), app.theme.desk_fg, app.theme.desk_bg, ` `)
}

fn draw_settings_icons(mut c Ctl, mut screen Screen) {
	app := c.root().app or { return }
	r := c.rect()
	app.background.draw(mut screen, r, app.theme.desk_fg, app.theme.desk_bg, `▒`)
	extensions := ['', 'txt', 'png', 'mp3']!
	for i, kind in [FileIcon.folder, .text, .image, .audio] {
		icon := app.file_icon(kind, app.large_icons(), extension: extensions[i])
		x := r.x + i * (icon_width + 1)
		icon.draw(mut screen, x, r.y, app.theme.bar_fg, app.theme.bar_bg, 0)
	}
}

fn (mut s Settings) update_desktops(count int) {
	s.desktops.set_value(count)
	s.desktops_minus.disabled = count == 1
	s.desktops_plus.disabled = count == 4
	s.desktops_label.set_text(count.str())
}

fn settings_desktops_changed(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	app.set_desktop_count(app.desktop_count + int(c.data))
	s.update_desktops(app.desktop_count)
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
		mut row := box(false)
		mut option := checkbox(widget.options.label, app.bar_widget_is_enabled(&app.bar_widgets[i]))
		option.expand = true
		option.changed = fn [id] (mut c Ctl, mut app App) {
			app.set_bar_widget_enabled(id, c.value != 0)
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

fn (mut s Settings) sync(app &App) {
	mut selected := int(Preset.ansi)
	for i in 0 .. theme_names.len {
		preset := theme_preset(Preset.from(i) or { continue })
		if Theme{ ...app.theme, desk_bg: preset.desk_bg } == preset { selected = i }
	}
	s.theme.set_value(selected, notify: false)
	s.border.set_value(int(app.window_border), notify: false)
	style := s.icon_styles.index(app.icon_style)
	s.icons.set_value(if style >= 0 { style } else { s.icon_styles.index(default_icon_style) }, notify: false)
	s.icon_background.set_value(int(app.icon_background), notify: false)
	s.icon_extensions.set_value(int(app.icon_extensions), notify: false)
	s.picture_thumbnails.set_value(int(app.picture_thumbnails), notify: false)
	s.update_background(app)
	s.update_desktops(app.desktop_count)
	s.bar_top.set_value(int(app.bar_top), notify: false)
	s.shadow.set_value(int(app.window_shadow), notify: false)
	s.dim.set_value(int(app.dim_inactive), notify: false)
	s.gradient.set_value(int(app.title_gradient), notify: false)
	s.macos_buttons.set_value(int(app.macos_buttons), notify: false)
	s.mouse_cursor.set_value(int(app.mouse_cursor.enabled), notify: false)
	s.mouse_cursor_transparent.set_value(int(app.mouse_cursor.transparent), notify: false)
	s.vim.set_value(int(app.vim_mode), notify: false)
	s.wheel_lines.set_text(max(1, app.wheel_lines).str())
	s.move.set_text(app.move_key.str())
	s.resize.set_text(app.resize_key.str())
}

fn settings_options_changed(mut c Ctl, mut app App) {
	s := c.context[Settings]() or { return }
	old_area := app.work_area()
	app.bar_top = s.bar_top.value != 0
	if old_area != app.work_area() { app.resize_windows(old_area) }
	app.window_shadow = s.shadow.value != 0
	app.dim_inactive = s.dim.value != 0
	app.title_gradient = s.gradient.value != 0
	app.macos_buttons = s.macos_buttons.value != 0
	cursor := MouseCursor{
		...app.mouse_cursor
		enabled: s.mouse_cursor.value != 0
		transparent: s.mouse_cursor_transparent.value != 0
	}
	if cursor != app.mouse_cursor { app.set_mouse_cursor(cursor) }
	vim := s.vim.value != 0
	if vim != app.vim_mode { app.vim_set(vim) }
}

fn settings_wheel_step(mut app App, text string) ! {
	lines := strconv.atoi(text.trim_space()) or { 0 }
	if lines < 1 { return error('Enter a positive mouse wheel step') }
	app.wheel_lines = lines
}

fn (s &Settings) update_shortcuts(mut app App) ! {
	move := parse_binding(s.move.text())!
	resize := parse_binding(s.resize.text())!
	if !app.set_keys(move, resize) { return error('Move and Resize shortcuts must differ') }
}

fn settings_input_changed(mut c Ctl, mut app App) {
	s := c.context[Settings]() or { return }
	if c == s.wheel_lines {
		settings_wheel_step(mut app, c.text()) or {}
	} else {
		s.update_shortcuts(mut app) or {}
	}
}

fn (s &Settings) save(mut app App) ! {
	settings_wheel_step(mut app, s.wheel_lines.text())!
	s.update_shortcuts(mut app)!
	app.settings_save()!
}

fn settings_save_clicked(mut c Ctl, mut app App) {
	s := c.context[Settings]() or { return }
	s.save(mut app) or { app.notify(err.msg(), 2500) }
}

fn settings_reset_clicked(mut c Ctl, mut app App) {
	mut s := c.context[Settings]() or { return }
	old_area := app.work_area()
	app.settings_reset() or { app.notify(err.msg(), 2500) }
	if old_area != app.work_area() { app.resize_windows(old_area) }
	s.sync(app)
	s.rebuild_bar_widgets(mut app)
}

fn add_settings_tab(mut strip Ctl, title string, mut form Ctl) {
	form.measure()
	mut viewport := scroll()
	viewport.min_w = form.pw + int(viewport.scrollbar)
	viewport.min_h = min(form.ph, 10)
	viewport.add(mut form)
	strip.add_tab(title, mut viewport)
}

// settings_dialog opens the desktop settings window or raises the existing one.
pub fn (mut app App) settings_dialog() {
	for i, w in app.windows {
		if w.closed { continue }
		if _ := w.context[Settings]() {
			mut existing := app.windows[i]
			app.raise(mut existing)
			return
		}
	}
	mut s := &Settings{
		tabs: tabs()
		theme: combo()
		border: combo()
		icons: combo()
		icon_background: checkbox('Fill icon backgrounds', true)
		picture_thumbnails: checkbox('Show picture thumbnails', false)
		icon_extensions: checkbox('Show extensions in file icons', false)
		icon_styles: app.icon_styles()
		background_mode: combo()
		background_color: button('')
		gradient_end: button('')
		picture: button('Choose PNG or JPEG...')
		bar_top: checkbox('Window bar at top', false)
		bar_widgets: box(true)
		shadow: checkbox('Window shadows', false)
		dim: checkbox('Dim inactive windows', false)
		gradient: checkbox('Gradient window titles', false)
		macos_buttons: checkbox('macOS window buttons', false)
		mouse_cursor: checkbox('Block mouse cursor', false)
		mouse_cursor_transparent: checkbox('Transparent block mouse cursor', false)
		wheel_lines: entry('', 0)
		vim: checkbox('Vim mode', false)
		move: entry('', 0)
		resize: entry('', 0)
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
	s.bind(mut s.theme, settings_theme_changed)
	mut theme_row := box(false)
	mut theme_label := label('Theme:')
	theme_row.add(mut theme_label)
	theme_row.add(mut s.theme)
	appearance.add(mut theme_row)
	mut border_row := box(false)
	mut border_label := label('Window borders:')
	border_row.add(mut border_label)
	for name in ['Double line', 'Single line', 'No border', 'Thin Braille', 'Side borders only'] {
		s.border.add_item(name)
	}
	s.border.changed = fn (mut c Ctl, mut app App) {
		app.window_border = WindowBorderStyle.from(c.value) or { return }
	}
	border_row.add(mut s.border)
	appearance.add(mut border_row)
	mut icon_row := box(false)
	mut icon_label := label('Icon style:')
	icon_row.add(mut icon_label)
	for i, style in s.icon_styles {
		s.icons.add_item(icon_style_labels[i] or { style.trim_string_left('pack:') })
	}
	s.bind(mut s.icons, fn (mut c Ctl, mut app App) {
		s := c.context[Settings]() or { return }
		app.set_icon_style(s.icon_styles[c.value] or { return })
	})
	icon_row.add(mut s.icons)
	mut icon_form := box(true)
	icon_form.add(mut icon_row)
	s.icon_background.changed = fn (mut c Ctl, mut app App) {
		app.icon_background = c.value != 0
	}
	icon_form.add(mut s.icon_background)
	s.picture_thumbnails.changed = fn (mut c Ctl, mut app App) {
		app.picture_thumbnails = c.value != 0
	}
	s.icon_extensions.changed = fn (mut c Ctl, mut app App) {
		app.icon_extensions = c.value != 0
	}
	icon_form.add(mut s.picture_thumbnails)
	icon_form.add(mut s.icon_extensions)
	mut icon_preview := canvas(4 * (icon_width + 1), icon_height, draw_settings_icons)
	icon_form.add(mut icon_preview)
	mut desktop_row := box(false)
	mut desktop_label := label('Desktop background:')
	desktop_row.add(mut desktop_label)
	for name in ['Color', 'Gradient', 'Picture'] { s.background_mode.add_item(name) }
	s.bind(mut s.background_mode, settings_background_changed)
	desktop_row.add(mut s.background_mode)
	desktop.add(mut desktop_row)
	mut background_options := box(false)
	mut colors := [s.background_color, s.gradient_end]
	for mut color in colors {
		s.bind(mut color, settings_desktop_color)
		background_options.add(mut color)
	}
	s.bind(mut s.picture, settings_background_changed)
	background_options.add(mut s.picture)
	desktop.add(mut background_options)
	mut preview := canvas(24, 3, draw_settings_background)
	desktop.add(mut preview)
	appearance.add(mut s.shadow)
	appearance.add(mut s.dim)
	appearance.add(mut s.gradient)
	appearance.add(mut s.macos_buttons)
	desktop.add(mut s.bar_top)
	input.add(mut s.mouse_cursor)
	input.add(mut s.mouse_cursor_transparent)
	input.add(mut s.vim)
	mut desktop_count_row := box(false)
	mut desktop_count_label := label('Virtual desktops:')
	s.bind(mut s.desktops_minus, settings_desktops_changed)
	s.desktops_minus.data = -1
	s.desktops.blocky = true
	s.desktops.high = 4
	s.desktops.expand = false
	s.bind(mut s.desktops_plus, settings_desktops_changed)
	s.desktops_plus.data = 1
	desktop_count_row.add(mut desktop_count_label)
	desktop_count_row.add(mut s.desktops_minus)
	desktop_count_row.add(mut s.desktops)
	desktop_count_row.add(mut s.desktops_plus)
	desktop_count_row.add(mut s.desktops_label)
	desktop.add(mut desktop_count_row)
	mut fields := grid()
	mut entries := [s.move, s.resize, s.wheel_lines]
	names := ['Move shortcut', 'Resize shortcut', 'Mouse wheel step']
	for i, mut field in entries {
		mut caption := label(names[i])
		caption.row = i
		field.row, field.col = i, 1
		field.expand = field == s.wheel_lines
		s.bind(mut field, settings_input_changed)
		fields.add(mut caption)
		fields.add(mut field)
	}
	input.add(mut fields)
	mut options := [s.shadow, s.dim, s.gradient, s.macos_buttons, s.bar_top, s.mouse_cursor,
		s.mouse_cursor_transparent, s.vim]
	for mut option in options {
		s.bind(mut option, settings_options_changed)
	}
	s.sync(app)
	add_settings_tab(mut s.tabs, 'Appearance', mut appearance)
	add_settings_tab(mut s.tabs, 'Desktop', mut desktop)
	add_settings_tab(mut s.tabs, 'Input', mut input)
	s.rebuild_bar_widgets(mut app)
	add_settings_tab(mut s.tabs, 'Bar widgets', mut s.bar_widgets)
	add_settings_tab(mut s.tabs, 'Icons', mut icon_form)
	mut body := box(true)
	body.add(mut s.tabs)
	mut row := button_bar()
	mut save := button('Save')
	s.bind(mut save, settings_save_clicked)
	row.add(mut save)
	mut reset := button('Reset')
	s.bind(mut reset, settings_reset_clicked)
	row.add(mut reset)
	mut close := dialog_button('Close', false)
	row.add(mut close)
	body.add(mut row)
	mut w := app.dialog('Settings', mut body)
	w.set_context(s)
	app.focus_first(w)
}

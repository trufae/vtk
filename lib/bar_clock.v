module vtk

import time

const desktop_clock_id = 'vtk.clock'

fn (mut app App) install_desktop_clock() {
	app.register_bar_widget(desktop_clock_id, label: 'Clock', on_click: desktop_clock_click,
		on_configure: configure_desktop_clock) or { panic(err) }
	refresh_desktop_clock(mut app)
}

fn (app &App) clock_text(now time.Time) string {
	if !app.clock_12_hour { return now.hhmm() }
	hour := (now.hour + 11) % 12 + 1
	period := if now.hour < 12 { 'AM' } else { 'PM' }
	return '${hour}:${now.minute:02} ${period}'
}

fn (mut app App) update_clock_text(now time.Time) {
	index := app.bar_widget_index(desktop_clock_id)
	if index < 0 || app.bar_widgets[index].timer == 0 { return }
	app.set_bar_widget_text(desktop_clock_id, app.clock_text(now))
}

fn refresh_desktop_clock(mut app App) {
	index := app.bar_widget_index(desktop_clock_id)
	if index < 0 { return }
	now := time.now()
	delay := 60000 - now.unix_milli() % 60000
	timer := app.after(int(delay), refresh_desktop_clock)
	app.bar_widgets[index].timer = timer
	app.update_clock_text(now)
}

fn desktop_clock_click(e Event, mut app App) {
	if !e.is_context_click() { return }
	mut menu := context_menu()
	menu.menu_item('Calendar...', fn (mut _ Ctl, mut app App) {
		app.date_pick(app.top_window(), 'Calendar', time.now()) or {}
	})
	menu.menu_item('Clock format...', fn (mut _ Ctl, mut app App) {
		clock_format(app.top_window(), mut app)
	})
	app.open_bar_menu(menu, e.x, e.y)
}

fn configure_desktop_clock(owner &Ctl, mut app App) { clock_format(owner, mut app) }

fn clock_format(owner ?&Ctl, mut app App) {
	mut body := box(true)
	mut format := checkbox('Use 12-hour time', app.clock_12_hour)
	body.add(mut format)
	mut buttons := button_bar()
	mut ok := dialog_button('OK', true)
	mut cancel := dialog_button('Cancel', false)
	buttons.add(mut ok)
	buttons.add(mut cancel)
	body.add(mut buttons)
	mut dialog := app.dialog('Clock format', mut body)
	dialog.default_button = ok
	if app.modal_for(mut dialog, owner) == 1 {
		app.clock_12_hour = format.value != 0
		app.update_clock_text(time.now())
	}
	app.destroy_ctl(mut dialog)
}

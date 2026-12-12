module music

import math
import os
import vtk
import vtk.app.programs.common
import vtk.app.programs.music.audio

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Music'
	icon:        '~'
	description: 'Play audio with a playlist and equalizer'
	category:    'multimedia'
}

const player_width = 54
const player_height = 9
const min_player_width = 47
const seek_steps = 1000
const meter_columns = 14
const meter_blocks = [`─`, `▁`, `▂`, `▃`, `▄`, `▅`, `▆`, `▇`, `█`]!

@[heap]
struct Player {
mut:
	backend        audio.Backend @[required]
	window         &vtk.Ctl      @[required]
	display        &vtk.Ctl      @[required]
	seek           &vtk.Ctl      @[required]
	play_button    &vtk.Ctl      @[required]
	playlist       &vtk.Ctl      @[required]
	panels         &vtk.Ctl      @[required]
	playlist_panel &vtk.Ctl      @[required]
	eq_panel       &vtk.Ctl      @[required]
	directory      string
	tracks         []string
	current        int = -1
	shuffle        bool
	shuffle_order  []int
	shuffle_cursor int = -1
	levels         [meter_columns]int
	level_head     int
	mix            audio.Mix
	status         audio.Playback
	hook           int
	workspace_rows int
}

pub fn run_args(args []string) {
	if common.forward_launch('music', args) { return }
	mut app := vtk.new_app()
	common.run(mut app, fn [args] (mut app vtk.App) {
		launch_request(mut app, common.LaunchRequest{ program: 'music', args: args })
	})
}

pub fn launch_request(mut app vtk.App, request common.LaunchRequest) {
	open_paths(mut app, request.args.filter(it != '--').map(request.resolve(it)))
}

pub fn open_file(mut app vtk.App, path string) {
	open_paths(mut app, [path])
}

fn open_paths(mut app vtk.App, paths []string) {
	mut player := new_player(mut app, audio.new_backend())
	player.add_paths(paths, true, mut app)
}

fn new_player(mut app vtk.App, backend audio.Backend) &Player {
	mut player := &Player{
		backend:        backend
		window:         app.window('VTK Music', player_width, player_height,
			application_id: 'vtk.music'
			floating:       true
		)
		display:        vtk.canvas(28, 2, paint_display)
		seek:           vtk.slider(0, seek_steps)
		play_button:    vtk.toolbutton('►')
		playlist:       vtk.table(playlist_cell, 0)
		panels:         vtk.scroll()
		playlist_panel: vtk.group('Playlist')
		eq_panel:       vtk.group('Equalizer')
		directory:      os.getwd()
	}
	player.window.controls &= ~vtk.window_maximize
	player.window.set_context(player)
	player.window.on_closed = close_player
	player.window.destroy = close_player
	player.window.keyboardfn = player_key
	player.build_file_menu()
	player.display.set_context(player)
	player.playlist_panel.hidden = true
	player.eq_panel.hidden = true
	player.build_playlist()
	player.build_equalizer()

	mut body := vtk.box(true)
	body.set_padding(vtk.Insets{ left: 1, right: 1 })
	body.add(mut player.display)
	player.seek.expand = false
	player.seek.slider_style = .thin
	player.seek.disabled = true
	player.seek.set_tooltip('Seek through the track')
	player.seek.changed = fn [mut player] (mut seek vtk.Ctl, mut _ vtk.App) {
		player.backend.seek(player.status.duration_ms * seek.get_value() / seek_steps)
		player.update()
	}
	body.add(mut player.seek)
	body.add(mut player.transport())
	body.add(mut player.mixer_row())
	mut panels := vtk.box(true)
	panels.add(mut player.playlist_panel)
	panels.add(mut player.eq_panel)
	player.panels.add(mut panels)
	body.add(mut player.panels)
	player.window.add(mut body)
	player.fit_panels(mut app)
	player.backend.configure(player.mix)
	player.hook = app.every(100, fn [mut player] (mut app vtk.App) {
		if !player.panels.hidden && player.workspace_rows != workspace_rows(app) {
			player.fit_panels(mut app)
		}
		player.update()
		player.record_level()
	})
	app.set_focus(player.play_button)
	return player
}

fn action_button(label string, tooltip string, callback vtk.Callback) &vtk.Ctl {
	mut button := vtk.toolbutton(label)
	button.changed = callback
	button.set_tooltip(tooltip)
	return button
}

fn (mut player Player) build_file_menu() {
	mut file := player.window.add_menu('File')
	mut open := file.menu_item('Open...', open_audio, shortcut: 'Ctrl+O')
	open.set_context(player)
	file.menu_item('Add to playlist...', fn [mut player] (mut _ vtk.Ctl, mut app vtk.App) {
		player.choose_file(false, mut app)
	})
	file.menu_item('Save playlist...', fn [mut player] (mut _ vtk.Ctl, mut app vtk.App) {
		player.save_tracks(mut app)
	})
	file.menu_separator()
	file.menu_item('Close', fn [mut player] (mut _ vtk.Ctl, mut app vtk.App) {
		app.close(mut player.window)
	}, shortcut: 'Ctrl+Q')
}

fn open_audio(mut control vtk.Ctl, mut app vtk.App) {
	mut player := control.context[Player]() or { return }
	player.choose_file(true, mut app)
}

fn (mut player Player) transport() &vtk.Ctl {
	mut row := vtk.box(false)
	row.add(mut action_button('|◄', 'Previous track (Ctrl+Left)', fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.play(player.adjacent_track(-1))
	}))
	player.play_button.min_w = 4
	player.play_button.set_tooltip('Play or pause (Space)')
	player.play_button.changed = fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.toggle_play()
	}
	row.add(mut player.play_button)
	row.add(mut action_button('■', 'Stop playback', fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.backend.stop()
		player.update()
	}))
	row.add(mut action_button('►|', 'Next track (Ctrl+Right)', fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.play(player.adjacent_track(1))
	}))
	mut open := action_button('Open', 'Open audio or an M3U playlist (Ctrl+O)', open_audio)
	open.set_context(player)
	row.add(mut open)
	mut shuffle := vtk.checkbox('Shuffle', false)
	shuffle.changed = fn [mut player] (mut control vtk.Ctl, mut _ vtk.App) {
		player.set_shuffle(control.get_value() != 0)
	}
	row.add(mut shuffle)
	return row
}

fn (mut player Player) mixer_row() &vtk.Ctl {
	mut row := vtk.box(false)
	mut volume := vtk.slider(0, 100)
	volume.slider_style = .thin
	mut percent := vtk.label(volume_text(player.mix.volume))
	volume.set_value(player.mix.volume, notify: false)
	volume.set_tooltip('Playback volume')
	volume.changed = fn [mut player, mut percent] (mut slider vtk.Ctl, mut _ vtk.App) {
		player.mix.volume = slider.get_value()
		percent.set_text(volume_text(player.mix.volume))
		player.backend.configure(player.mix)
	}
	row.add(mut vtk.label('Vol'))
	row.add(mut volume)
	row.add(mut percent)
	for i, label in ['Playlist', 'EQ'] {
		mut panel := if i == 0 { player.playlist_panel } else { player.eq_panel }
		mut toggle := vtk.checkbox(label, false)
		toggle.changed = fn [mut player, mut panel, i] (mut control vtk.Ctl, mut app vtk.App) {
			panel.hidden = control.get_value() == 0
			player.fit_panels(mut app)
			_, playlist_rows := player.playlist_panel.preferred_size()
			player.panels.top = if i == 1 && !panel.hidden && !player.playlist_panel.hidden {
				playlist_rows
			} else {
				0
			}
		}
		row.add(mut toggle)
	}
	return row
}

fn volume_text(volume int) string {
	return '${volume:3}%'
}

fn workspace_rows(app &vtk.App) int {
	_, rows := app.size()
	return rows - int(app.desktop)
}

fn (mut player Player) fit_panels(mut app vtk.App) {
	player.panels.hidden = player.playlist_panel.hidden && player.eq_panel.hidden
	player.workspace_rows = workspace_rows(app)
	mut height := player_height
	if !player.panels.hidden {
		mut contents := player.panels.children()[0]
		contents.measure()
		_, rows := contents.preferred_size()
		height = math.max(player_height, math.min(height + rows, player.workspace_rows))
	}
	app.set_size_limits(mut player.window, min_player_width, height, 0, height)
	if !player.window.is_maximized() {
		bounds := player.window.rect()
		top := int(app.desktop && app.bar_top)
		app.move(mut player.window, bounds.x, math.min(bounds.y, top + math.max(0, player.workspace_rows - height)))
	}
}

fn player_key(mut ctl vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
	if event.kind != .key || event.key_action != .press || !event.ctrl || event.alt || event.shift {
		return false
	}
	mut player := ctl.context[Player]() or { return false }
	match event.key {
		`o` { player.choose_file(true, mut app) }
		`q` { app.close(mut player.window) }
		int(vtk.Key.left) { player.play(player.adjacent_track(-1)) }
		int(vtk.Key.right) { player.play(player.adjacent_track(1)) }
		else { return false }
	}
	return true
}

fn (mut player Player) toggle_play() {
	match player.status.state {
		.playing, .starting { player.backend.pause() }
		.paused { player.backend.resume() }
		.ended {
			if player.shuffle && player.tracks.len > 1 {
				player.set_shuffle(true)
				player.play(player.adjacent_track(1))
				return
			}
			player.play(player.current)
			return
		}
		else {
			index := if player.shuffle && player.current < 0 {
				player.adjacent_track(1)
			} else {
				math.max(0, player.playlist.get_value())
			}
			player.play(index)
			return
		}
	}
	player.update()
}

fn (mut player Player) play(index int) {
	if index < 0 || index >= player.tracks.len { return }
	player.select_shuffle_track(index)
	player.current = index
	player.levels = [meter_columns]int{}
	player.level_head = 0
	player.playlist.table_select(0, index, 0, index)
	player.playlist.invalidate_paint()
	player.backend.play(player.tracks[index])
	player.sync(player.backend.poll())
	player.display.invalidate_paint()
}

fn (mut player Player) update() {
	next := player.backend.poll()
	if next.state == .ended && player.status.state != .ended {
		index := player.adjacent_track(1)
		if index >= 0 && index < player.tracks.len {
			player.play(index)
			return
		}
	}
	player.sync(next)
}

fn (mut player Player) sync(next audio.Playback) {
	previous := player.status
	player.status = next
	if previous.state != next.state && next.state in [.stopped, .failed] {
		player.levels = [meter_columns]int{}
		player.level_head = 0
	}
	if previous.state != next.state || previous.message != next.message
		|| previous.duration_ms != next.duration_ms || previous.position_ms / 1000 != next.position_ms / 1000 {
		player.display.invalidate_paint()
	}
	active := next.state in [.playing, .starting]
	player.play_button.set_text(if active { '||' } else { '►' })
	disabled := next.duration_ms <= 0 || next.state !in [.playing, .starting, .paused]
	if player.seek.disabled != disabled {
		player.seek.disabled = disabled
		player.seek.invalidate()
	}
	player.seek.set_value(if next.duration_ms > 0 {
		int(next.position_ms * seek_steps / next.duration_ms)
	} else {
		0
	}, notify: false)
}

fn (mut player Player) record_level() {
	if player.status.state != .playing { return }
	level := vtk.clamp(player.status.level, 0, 100)
	if !player.levels.any(it != level) { return }
	player.levels[player.level_head] = level
	player.level_head = (player.level_head + 1) % meter_columns
	player.display.invalidate_paint()
}

fn close_player(mut ctl vtk.Ctl, mut app vtk.App) {
	mut player := ctl.context[Player]() or { return }
	if player.hook == 0 { return }
	app.cancel_hook(player.hook)
	player.hook = 0
	player.backend.stop()
}

fn clock_text(ms i64) string {
	seconds := ms / 1000
	return '${seconds / 60}:${seconds % 60:02}'
}

fn paint_display(mut control vtk.Ctl, mut screen vtk.Screen) {
	player := control.context[Player]() or { return }
	bounds := control.content_rect()
	clip := screen.set_clip(bounds)
	defer { screen.restore_clip(clip) }
	green := if screen.ascii { vtk.green } else { vtk.color_rgb(138, 241, 161) }
	fg := if player.status.state == .failed { vtk.yellow } else { green }
	bg := vtk.black
	x, y := bounds.x + 1, bounds.y
	screen.fill(bounds, ` `, fg, bg)
	meter_x := bounds.x + bounds.w - meter_columns - 1
	text_right := if player.status.state == .failed { bounds.x + bounds.w - 1 } else { meter_x - 2 }
	text_clip := screen.set_clip(vtk.Rect{ x: x, y: y, w: text_right - x, h: bounds.h })
	name := if player.current >= 0 {
		track_name(player.tracks[player.current])
	} else if player.tracks.len > 0 {
		'${player.tracks.len} queued'
	} else {
		'Playlist empty'
	}
	screen.text(x, y, name, green, bg, vtk.bold)
	time_text := clock_text(player.status.position_ms) + ' / ' + if player.status.duration_ms > 0 {
		clock_text(player.status.duration_ms)
	} else {
		'--:--'
	}
	state := match player.status.state {
		.stopped { 'Stopped' }
		.starting { 'Loading' }
		.playing { 'Playing' }
		.paused { 'Paused' }
		.ended { 'Finished' }
		.failed { player.status.message }
	}
	screen.text(x, y + 1, state, fg, bg, 0)
	if player.status.state != .failed && x + vtk.text_width(state) + 1 + vtk.text_width(time_text) <= text_right {
		screen.text(text_right - vtk.text_width(time_text), y + 1, time_text, green, bg, 0)
	}
	screen.restore_clip(text_clip)
	if player.status.state != .failed {
		paint_meter(player, mut screen, meter_x, y, green)
	}
}

fn paint_meter(player &Player, mut screen vtk.Screen, x int, y int, green int) {
	dim := if screen.ascii { vtk.gray } else { vtk.color_rgb(57, 91, 73) }
	screen.fill(vtk.Rect{ x: x - 1, y: y, w: 1, h: 2 }, `│`, dim, vtk.black)
	for i in 0 .. meter_columns {
		bars := player.levels[(player.level_head + i) % meter_columns] * 16 / 100
		lower := math.min(8, bars)
		if screen.ascii {
			screen.put(x + i, y + 1, if lower == 0 {
				`-`
			} else if lower < 5 {
				`+`
			} else {
				`#`
			},
				if lower == 0 { dim } else { green }, vtk.black, 0)
		} else {
			screen.put(x + i, y + 1, meter_blocks[lower], if lower == 0 { dim } else { green },
				vtk.black, 0)
		}
		if bars > 8 {
			screen.put(x + i, y, if screen.ascii { `#` } else { meter_blocks[bars - 8] },
				green, vtk.black, 0)
		}
	}
}

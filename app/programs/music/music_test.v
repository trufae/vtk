module music

import os
import io.util
import vtk
import vtk.app.programs.music.audio

@[heap]
struct TestBackend {
mut:
	track  string
	mix    audio.Mix
	status audio.Playback
	stops  int
}

fn (mut backend TestBackend) play(path string) {
	backend.track = path
	backend.status = audio.Playback{ state: .playing, duration_ms: 120000 }
}

fn (mut backend TestBackend) pause() { backend.status.state = .paused }

fn (mut backend TestBackend) resume() { backend.status.state = .playing }

fn (mut backend TestBackend) stop() {
	backend.stops++
	backend.status = audio.Playback{}
}

fn (mut backend TestBackend) seek(position_ms i64) { backend.status.position_ms = position_ms }

fn (mut backend TestBackend) configure(mix audio.Mix) { backend.mix = mix }

fn (mut backend TestBackend) poll() audio.Playback { return backend.status }

fn test_transport_autoadvances_and_close_stops_backend() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut backend := &TestBackend{}
	mut player := new_player(mut app, backend)
	player.tracks = ['first.wav', 'second.flac']
	player.refresh_playlist(0)
	player.toggle_play()
	assert backend.track == 'first.wav'
	assert player.play_button.text() == '||'
	player.seek.set_value(seek_steps / 2)
	assert backend.status.position_ms == 60000
	player.toggle_play()
	assert backend.status.state == .paused
	player.toggle_play()
	assert backend.status.state == .playing
	backend.status.state = .ended
	player.update()
	assert backend.track == 'second.flac'
	assert player.playlist.get_value() == 1
	backend.status.state = .ended
	player.update()
	assert player.status.state == .ended
	assert app.close(mut player.window)
	assert backend.stops == 1
}

fn test_playlist_and_equalizer_panels_open_and_mix_updates() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{ kind: .resize, width: 80, height: 24 })
	backend := &TestBackend{}
	player := new_player(mut app, backend)
	assert player.playlist_panel.hidden && player.eq_panel.hidden

	mut body := player.window.children().filter(it.kind == .box)[0]
	mut mixer := body.children()[3]
	mut playlist_toggle := mixer.children()[3]
	mut eq_toggle := mixer.children()[4]
	playlist_toggle.set_value(1)
	eq_toggle.set_value(1)
	app.redraw()
	assert !player.playlist_panel.hidden && !player.eq_panel.hidden
	assert player.window.rect().h == 23
	snapshot := app.snapshot()
	assert snapshot.contains('Equalizer') && snapshot.contains('16k'), snapshot

	eq := player.eq_panel.children()[0]
	controls := eq.children()[0]
	mut enable := controls.children()[0]
	mut flat := controls.children()[1]
	faders := eq.children()[1]
	mut slider := faders.children()[0].children()[1]
	assert slider.vertical
	enable.set_value(1)
	slider.set_value(8)
	assert backend.mix.eq_enabled && backend.mix.gain_db[0] == 8
	flat.fire()
	assert backend.mix.gain_db[0] == 0 && slider.get_value() == 0
	eq_toggle.set_value(0)
	assert !player.playlist_panel.hidden && player.eq_panel.hidden
}

fn choose_test_file(path string, mut app vtk.App) {
	app.after(0, fn [path] (mut app vtk.App) {
		picker := app.top_window() or { panic('missing file picker') }
		assert picker.text() == 'Open file'
		body := picker.children()[0]
		types := body.children()[2].children()[1]
		assert types.kind == .combo && types.get_value() == 0
		assert types.children().map(it.text()) == ['Audio and playlists', 'Audio files', 'Playlists',
			'All files']
		files := body.children()[1].children()[1].children()[0]
		names := files.children().map(it.text())
		assert os.file_name(path) in names && 'mix.m3u' in names && 'notes.txt' !in names
		mut field := body.children()[0].children()[1]
		field.set_text(path)
		mut open := body.children().last().children()[0]
		open.fire()
	})
}

fn test_main_open_button_and_file_menu_append_audio_to_closed_playlist() ! {
	directory := util.temp_dir(pattern: 'vtk-music-open-')!
	defer { os.rmdir_all(directory) or {} }
	first := os.join_path(directory, 'first song.wav')
	second := os.join_path(directory, 'second song.flac')
	os.write_file(first, 'fixture')!
	os.write_file(second, 'fixture')!
	os.write_file(os.join_path(directory, 'mix.m3u'), '#EXTM3U\n')!
	os.write_file(os.join_path(directory, 'notes.txt'), 'fixture')!
	mut app := vtk.new_app()
	app.rendering = vtk.RenderOptions{ backend: .memory }
	app.init()!
	defer { app.fini() }
	backend := &TestBackend{}
	mut player := new_player(mut app, backend)
	player.directory = directory
	app.redraw()
	assert player.playlist_panel.hidden && app.snapshot().contains('File')
	body := player.window.children().filter(it.kind == .box)[0]
	mut open := body.children()[2].children().filter(it.text() == 'Open')[0]
	choose_test_file(first, mut app)
	open.fire()
	assert backend.track == first
	app.redraw()
	app.dispatch(vtk.Event{ key: int(vtk.Key.f10) })
	choose_test_file(second, mut app)
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	assert backend.track == second
	assert player.tracks == [first, second]
	assert player.playlist.row_count == 2 && player.playlist_panel.hidden
}

fn test_shuffle_autoadvances_without_repeating_and_previous_follows_history() {
	mut app := vtk.new_app()
	defer { app.fini() }
	mut backend := &TestBackend{}
	mut player := new_player(mut app, backend)
	player.tracks = ['first.wav', 'second.flac', 'third.mp3', 'fourth.ogg']
	player.refresh_playlist(0)
	player.play(0)
	player.set_shuffle(true)
	mut played := [player.current]
	for _ in 1 .. player.tracks.len {
		backend.status.state = .ended
		player.update()
		assert player.current !in played
		played << player.current
	}
	assert player.adjacent_track(1) == -1
	assert player.adjacent_track(-1) == played[played.len - 2]
	player.play(player.adjacent_track(-1))
	assert player.adjacent_track(1) == played.last()

	player.tracks << 'fifth.wav'
	player.add_shuffle_tracks(4)
	player.playlist.set_value(0, notify: false)
	player.remove_selected()
	assert player.shuffle_order.sorted() == [0, 1, 2, 3]
	assert player.shuffle_order[player.shuffle_cursor] == player.current
}

fn test_local_m3u_import_and_save_round_trip() ! {
	directory := util.temp_dir(pattern: 'vtk-music-')!
	defer { os.rmdir_all(directory) or {} }
	source := os.join_path(directory, 'list.m3u8')
	os.write_file(source, '\uFEFF#EXTM3U\r\n#EXTINF:42,Title\r\nfolder/été song.wav\r\nhttps://example.test/stream\r\nnext.flac\r\n')!
	tracks := playlist_paths(source)!
	assert tracks == [os.join_path(directory, 'folder', 'été song.wav'),
		os.join_path(directory, 'next.flac')]
	saved := os.join_path(directory, 'saved.m3u')
	save_playlist(saved, tracks)!
	assert playlist_paths(saved)! == tracks
}

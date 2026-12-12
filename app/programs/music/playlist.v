module music

import os
import rand
import vtk

const playlist_extensions = ['.m3u', '.m3u8']
const audio_extensions = ['.aac', '.ac3', '.aif', '.aiff', '.alac', '.amr', '.ape', '.au', '.caf',
	'.dts', '.flac', '.m4a', '.m4b', '.mka', '.mp2', '.mp3', '.mpc', '.oga', '.ogg', '.opus', '.spx',
	'.tta', '.wav', '.weba', '.wma', '.wv']

pub fn supports_file(path string) bool {
	ext := os.file_ext(path).to_lower()
	return ext in audio_extensions || ext in playlist_extensions
}

fn local_file(path string) bool {
	info := os.stat(path) or { return false }
	return info.get_filetype() == .regular
}

fn playlist_paths(path string) ![]string {
	absolute := os.abs_path(path)
	if !local_file(absolute) {
		return error('File unavailable: ${os.file_name(path)}')
	}
	if os.file_ext(absolute).to_lower() !in playlist_extensions {
		return [absolute]
	}
	mut tracks := []string{}
	for raw in os.read_lines(absolute)! {
		line := raw.trim_string_left('\uFEFF').trim_right('\r')
		if line.trim_space() == '' || line.starts_with('#') || line.contains('://') {
			continue
		}
		tracks << if os.is_abs_path(line) { line } else { os.join_path(os.dir(absolute), line) }
	}
	if tracks.len == 0 {
		return error('The playlist has no local track paths.')
	}
	return tracks
}

fn save_playlist(path string, tracks []string) ! {
	if tracks.any(it.contains_any('\r\n')) {
		return error('A track path contains a line break and cannot be saved in M3U.')
	}
	vtk.save_atomic(path, '#EXTM3U\n' + tracks.join('\n') + '\n')!
}

fn track_name(path string) string {
	return os.file_name(path).replace_each(['\n', ' ', '\r', ' ', '\t', ' '])
}

fn playlist_cell(c &vtk.Ctl, row int, column int) string {
	player := c.context[Player]() or { return '' }
	if row < 0 || row >= player.tracks.len { return '' }
	if column == 0 {
		return if row == player.current { '>' } else { '' }
	}
	return track_name(player.tracks[row])
}

fn (mut player Player) add_paths(paths []string, autoplay bool, mut app vtk.App) {
	first := player.tracks.len
	mut message := ''
	for path in paths {
		player.tracks << (playlist_paths(path) or {
			if message == '' { message = err.msg() }
			continue
		})
	}
	if player.tracks.len > first {
		player.add_shuffle_tracks(first)
		player.refresh_playlist(first)
		if autoplay {
			player.play(first)
		} else {
			player.display.invalidate_paint()
		}
	}
	if message != '' { app.notify(message, 4500) }
}

fn (mut player Player) choose_file(autoplay bool, mut app vtk.App) {
	mut supported := audio_extensions.clone()
	supported << playlist_extensions
	if path := app.file_pick_for(player.window, player.directory,
		filters: [
			vtk.FileFilter{ label: 'Audio and playlists', extensions: supported },
			vtk.FileFilter{ label: 'Audio files', extensions: audio_extensions },
			vtk.FileFilter{ label: 'Playlists', extensions: playlist_extensions },
		]
	) {
		player.directory = os.dir(path)
		player.add_paths([path], autoplay, mut app)
	}
}

fn (mut player Player) save_tracks(mut app vtk.App) {
	if player.tracks.len == 0 { return }
	if chosen := app.file_save_for(player.window, 'Save playlist', os.join_path(player.directory,
		'playlist.m3u')) {
		path := if os.file_ext(chosen) == '' { chosen + '.m3u' } else { chosen }
		if os.exists(path) && !app.confirm_for(player.window, 'Replace playlist?', os.file_name(path)) {
			return
		}
		save_playlist(path, player.tracks) or {
			app.notify(err.msg(), 4500)
			return
		}
		player.directory = os.dir(path)
		app.notify('Saved ${os.file_name(path)}', 2000)
	}
}

fn (mut player Player) refresh_playlist(selection int) {
	player.playlist.row_count = player.tracks.len
	player.playlist.table_refresh()
	if selection < 0 {
		player.playlist.set_value(-1, notify: false)
	} else {
		player.playlist.table_select(0, selection, 0, selection)
	}
}

fn (mut player Player) remove_selected() {
	row := player.playlist.get_value()
	if row < 0 || row >= player.tracks.len { return }
	player.tracks.delete(row)
	player.remove_shuffle_track(row)
	if row == player.current {
		player.backend.stop()
		player.current = -1
		player.update()
		player.display.invalidate_paint()
	} else if row < player.current {
		player.current--
	}
	player.refresh_playlist(if player.tracks.len > 0 {
		vtk.clamp(row, 0, player.tracks.len - 1)
	} else {
		-1
	})
}

fn (mut player Player) set_shuffle(enabled bool) {
	player.shuffle = enabled
	player.shuffle_order = []
	player.shuffle_cursor = -1
	if !enabled { return }
	if player.current >= 0 {
		player.shuffle_order << player.current
		player.shuffle_cursor = 0
	}
	player.add_shuffle_tracks(0)
}

fn (mut player Player) add_shuffle_tracks(first int) {
	if !player.shuffle { return }
	for index in first .. player.tracks.len {
		if index != player.current {
			player.shuffle_order << index
		}
	}
	// Draw without replacement and keep the tracks already visited in order.
	start := player.shuffle_cursor + 1
	if player.shuffle_order.len - start > 1 {
		rand.shuffle(mut player.shuffle_order, start: start) or {}
	}
}

fn (mut player Player) select_shuffle_track(index int) {
	if !player.shuffle { return }
	at := player.shuffle_order.index(index)
	if at < 0 { return }
	if at > player.shuffle_cursor + 1 {
		// Move a track picked directly in the playlist into the current slot.
		player.shuffle_cursor++
		player.shuffle_order.delete(at)
		player.shuffle_order.insert(player.shuffle_cursor, index)
	} else {
		player.shuffle_cursor = at
	}
}

fn (mut player Player) remove_shuffle_track(index int) {
	if !player.shuffle { return }
	at := player.shuffle_order.index(index)
	if at < 0 { return }
	player.shuffle_order.delete(at)
	if at <= player.shuffle_cursor { player.shuffle_cursor-- }
	for i, entry in player.shuffle_order {
		if entry > index { player.shuffle_order[i]-- }
	}
}

fn (player &Player) adjacent_track(direction int) int {
	if !player.shuffle { return player.current + direction }
	at := player.shuffle_cursor + direction
	return if at >= 0 && at < player.shuffle_order.len { player.shuffle_order[at] } else { -1 }
}

fn (mut player Player) build_playlist() {
	player.playlist.set_context(player)
	player.playlist.table_column('', width: 3)
	player.playlist.table_column('Track', width: 120)
	player.playlist.table.accent_headers = true
	player.playlist.set_value(-1, notify: false)
	player.playlist.submit = fn [mut player] (mut table vtk.Ctl, mut _ vtk.App) {
		player.play(table.get_value())
	}
	player.playlist.keyfn = fn [mut player] (mut _ vtk.Ctl, event vtk.Event, mut _ vtk.App) bool {
		if event.key != int(vtk.Key.delete) || event.ctrl || event.alt || event.shift {
			return false
		}
		player.remove_selected()
		return true
	}
	mut buttons := vtk.box(false)
	buttons.add(mut action_button('Add', 'Add audio or an M3U playlist', fn [mut player] (mut _ vtk.Ctl, mut app vtk.App) {
		player.choose_file(false, mut app)
	}))
	buttons.add(mut action_button('Play track', 'Play the selected track (Enter)', fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.play(player.playlist.get_value())
	}))
	buttons.add(mut action_button('Remove', 'Remove the selected track (Delete)', fn [mut player] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.remove_selected()
	}))
	buttons.add(mut action_button('Save', 'Save the playlist as M3U', fn [mut player] (mut _ vtk.Ctl, mut app vtk.App) {
		player.save_tracks(mut app)
	}))
	mut body := vtk.box(true)
	body.add(mut buttons)
	body.add(mut player.playlist)
	player.playlist_panel.add(mut body)
}

module audio

import math
import os
import strconv
import time

const adjustment_delay_ms = 150
const rms_key = 'lavfi.astats.Overall.RMS_level='

struct LevelSample {
	time_ms i64
	level   int
}

@[heap]
struct Ffplay {
mut:
	child          ?&AudioProcess
	path           string
	mix            Mix
	status         Playback
	partial_line   string
	diagnostic     string
	input_start_ms i64
	has_clock      bool
	pending_seek   bool
	restart_at     i64
	level_time_ms  ?i64
	pending_levels []LevelSample
}

fn ffplay_args(path string, position_ms i64, mix Mix) []string {
	mut args := ['-hide_banner', '-loglevel', 'info', '-stats', '-nodisp', '-autoexit', '-vn',
		'-sn', '-volume', '${math.clip(mix.volume, 0, 100)}', '-protocol_whitelist', 'file']
	if position_ms > 0 {
		args << ['-ss', '${f64(position_ms) / 1000.0:.3f}']
	}
	mut filters := []string{}
	if mix.eq_enabled {
		for i, frequency in band_frequencies {
			gain := math.clip(mix.gain_db[i], -max_gain_db, max_gain_db)
			if gain != 0 {
				filters << 'equalizer=f=${frequency}:t=o:w=1:g=${gain}'
			}
		}
	}
	if filters.len > 0 {
		// All ten bands need a rate above 32 kHz, including with low-rate inputs.
		filters.prepend('aresample=48000,aformat=sample_fmts=fltp')
	}
	filters << [
		'astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level',
		'ametadata=mode=print:key=lavfi.astats.Overall.RMS_level',
	]
	args << ['-af', filters.join(',')]
	args << ['-i', path]
	return args
}

fn (mut backend Ffplay) fail(message string) {
	backend.status.state = .failed
	backend.status.message = message
}

fn (mut backend Ffplay) start() {
	backend.close_child()
	if backend.status.duration_ms > 0 && backend.status.position_ms >= backend.status.duration_ms {
		backend.ended()
		return
	}
	file := os.stat(backend.path) or {
		backend.fail('File unavailable.')
		return
	}
	if file.get_filetype() != .regular {
		backend.fail('File unavailable.')
		return
	}
	executable := os.find_abs_path_of_executable('ffplay') or {
		backend.fail('Install ffplay and add it to PATH.')
		return
	}
	backend.partial_line = ''
	backend.diagnostic = ''
	backend.input_start_ms = 0
	backend.has_clock = false
	backend.level_time_ms = none
	backend.pending_levels.clear()
	backend.status.level = 0
	backend.child = start_audio_process(executable, ffplay_args(backend.path,
		backend.status.position_ms, backend.mix)) or {
		backend.fail('Cannot start ffplay. ${err.msg()}')
		return
	}
	backend.status.state = .starting
}

fn (mut backend Ffplay) play(path string) {
	backend.status = Playback{}
	backend.path = os.abs_path(path)
	backend.start()
}

fn (mut backend Ffplay) pause() {
	if mut child := backend.child {
		backend.drain(mut child)
		backend.close_child()
		backend.status.state = .paused
	}
}

fn (mut backend Ffplay) resume() {
	if backend.status.state == .paused {
		backend.start()
	}
}

fn (mut backend Ffplay) stop() {
	backend.close_child()
	backend.status = Playback{}
}

fn (mut backend Ffplay) seek(position_ms i64) {
	if backend.status.state !in [.starting, .playing, .paused] || backend.status.duration_ms <= 0 {
		return
	}
	backend.status.position_ms = math.clip(position_ms, i64(0), backend.status.duration_ms)
	if backend.child != none {
		backend.pending_seek = true
		backend.restart_at = time.ticks() + adjustment_delay_ms
	}
}

fn (mut backend Ffplay) configure(mix Mix) {
	old := backend.mix
	backend.mix = mix
	old_gains := if old.eq_enabled { old.gain_db } else { [10]int{} }
	gains := if mix.eq_enabled { mix.gain_db } else { [10]int{} }
	if backend.child != none && (old.volume != mix.volume || old_gains != gains) {
		backend.restart_at = time.ticks() + adjustment_delay_ms
	}
}

fn (mut backend Ffplay) close_child() {
	if mut child := backend.child {
		child.close()
		backend.child = none
	}
	backend.restart_at = 0
	backend.pending_seek = false
}

fn (mut backend Ffplay) ended() {
	backend.status.state = .ended
	if backend.status.duration_ms > 0 {
		backend.status.position_ms = backend.status.duration_ms
	}
}

fn (mut backend Ffplay) poll() Playback {
	if mut child := backend.child {
		backend.drain(mut child)
		if code := child.exit_code() {
			backend.drain(mut child)
			backend.read_line(backend.partial_line)
			if backend.pending_seek {
				backend.start()
			} else {
				backend.close_child()
				if code == 0 && backend.has_clock {
					backend.ended()
				} else {
					backend.fail(if backend.diagnostic != '' {
						backend.diagnostic
					} else {
						'Could not play audio from this file.'
					})
				}
			}
		} else if backend.restart_at > 0 && time.ticks() >= backend.restart_at {
			backend.start()
		}
	}
	backend.update_level()
	return backend.status
}

fn duration_ms(text string) i64 {
	parts := text.split(':')
	if parts.len != 3 { return 0 }
	seconds := strconv.atof64(parts[2]) or { return 0 }
	return i64(math.round((parts[0].int() * 3600 + parts[1].int() * 60 + seconds) * 1000))
}

fn (mut backend Ffplay) read_line(raw string) {
	line := raw.trim_space()
	if line == '' || line == '\x1b[2K' {
		return
	}
	if line.starts_with('[Parsed_ametadata_') {
		backend.read_level(line)
	} else if line.starts_with('[Parsed_astats_') {
		return
	} else if line.starts_with('Duration: ') {
		fields := line['Duration: '.len..].split(', ')
		backend.status.duration_ms = duration_ms(fields[0])
		for field in fields[1..] {
			if field.starts_with('start: ') {
				backend.input_start_ms = i64(math.round(field['start: '.len..].f64() * 1000))
			}
		}
	} else if line.contains(' fd=') && line.contains(' aq=') {
		// ffplay's stats use CR separators and report the input timestamp.
		seconds := strconv.atof64(line.all_before(' ')) or { return }
		if !math.is_finite(seconds) { return }
		backend.has_clock = true
		backend.status.state = .playing
		if !backend.pending_seek {
			elapsed_ms := i64(math.round(seconds * 1000)) - backend.input_start_ms
			backend.status.position_ms = math.max(backend.status.position_ms, elapsed_ms)
			if backend.status.duration_ms > 0 {
				backend.status.position_ms = math.min(backend.status.position_ms,
					backend.status.duration_ms)
			}
		}
	} else {
		backend.diagnostic = line
	}
}

fn (mut backend Ffplay) read_level(line string) {
	if line.contains(' pts_time:') {
		seconds := strconv.atof64(line.all_after(' pts_time:')) or {
			backend.level_time_ms = none
			return
		}
		backend.level_time_ms = if math.is_finite(seconds) {
			i64(math.round(seconds * 1000))
		} else {
			none
		}
	} else if line.contains(rms_key) {
		stamp := backend.level_time_ms or { return }
		rms := strconv.atof64(line.all_after(rms_key)) or { math.inf(-1) }
		gain_db := 20.0 * math.log10(f64(math.clip(backend.mix.volume, 0, 100)) / 100.0)
		db := rms + gain_db
		level := if math.is_finite(db) { int(math.clip((db + 55.0) * 2.0, 0.0, 100.0)) } else { 0 }
		if backend.pending_levels.len >= 256 { backend.pending_levels.delete(0) }
		backend.pending_levels << LevelSample{ time_ms: stamp, level: level }
	}
}

fn (mut backend Ffplay) update_level() {
	if backend.status.state != .playing || backend.pending_seek { return }
	playhead := backend.status.position_ms + backend.input_start_ms
	mut count := 0
	for sample in backend.pending_levels {
		if sample.time_ms > playhead { break }
		backend.status.level = sample.level
		count++
	}
	if count > 0 { backend.pending_levels.delete_many(0, count) }
}

fn (mut backend Ffplay) drain(mut child AudioProcess) {
	// Bound work per tick even if a decoder is producing output continuously.
	for _ in 0 .. 8 {
		chunk := child.read()
		if chunk == '' { break }
		lines := (backend.partial_line + chunk).replace('\r', '\n').split('\n')
		for line in lines[..lines.len - 1] {
			backend.read_line(line)
		}
		backend.partial_line = lines.last()
		if backend.partial_line.len > 4096 {
			backend.partial_line = ''
		}
	}
}

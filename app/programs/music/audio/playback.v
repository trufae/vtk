module audio

pub const band_frequencies = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]!
pub const max_gain_db = 12

pub struct Mix {
pub mut:
	volume     int = 75
	eq_enabled bool
	gain_db    [10]int
}

pub enum PlaybackState {
	stopped
	starting
	playing
	paused
	ended
	failed
}

pub struct Playback {
pub mut:
	state       PlaybackState
	position_ms i64
	duration_ms i64
	level       int // Audio level from 0 to 100.
	message     string
}

// Drive poll from the UI event loop. Commands and poll share that thread.
// A duration of zero means unknown. Ended and failed persist until a command.
pub interface Backend {
mut:
	play(path string)
	pause()
	resume()
	stop()
	seek(position_ms i64)
	configure(mix Mix)
	poll() Playback
}

pub fn new_backend() Backend {
	return &Ffplay{}
}

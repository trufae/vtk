module audio

fn test_ffplay_translates_seek_volume_and_enabled_eq() {
	mut mix := Mix{ volume: 60 }
	mix.gain_db[0] = 4
	path := '/music/a song.wav'
	bypass := ffplay_args(path, 1432, mix)
	assert bypass[bypass.index('-volume') + 1] == '60'
	assert bypass[bypass.index('-ss') + 1] == '1.432'
	assert bypass.last() == path
	assert !bypass[bypass.index('-af') + 1].contains('equalizer=')
	mix.eq_enabled = true
	mix.gain_db[9] = -20
	eq := ffplay_args(path, 0, mix)
	assert eq[eq.index('-af') + 1].starts_with('aresample=48000,aformat=sample_fmts=fltp,equalizer=f=31:t=o:w=1:g=4,equalizer=f=16000:t=o:w=1:g=-12,astats=')
}

fn test_ffplay_clock_uses_media_start_and_preserves_pending_seek() {
	mut backend := Ffplay{}
	backend.read_line('  Duration: 00:01:02.30, start: 0.250000, bitrate: 192 kb/s')
	backend.read_line('   1.50 M-A: 0.000 fd= 0 aq= 8KB')
	assert backend.status.duration_ms == 62300
	assert backend.status.position_ms == 1250
	assert backend.status.state == .playing
	backend.read_line('[Parsed_ametadata_1 @ 0] frame:4 pts:50 pts_time:1.55')
	backend.read_line('[Parsed_ametadata_1 @ 0] lavfi.astats.Overall.RMS_level=-10')
	backend.update_level()
	assert backend.status.level == 0
	backend.read_line('   1.56 M-A: 0.000 fd= 0 aq= 8KB')
	backend.update_level()
	assert backend.status.level > 0
	backend.pending_seek = true
	backend.status.position_ms = 900
	backend.read_line('   1.60 M-A: 0.000 fd= 0 aq= 8KB')
	assert backend.status.position_ms == 900
}

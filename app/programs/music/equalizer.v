module music

import vtk
import vtk.app.programs.music.audio

fn (mut player Player) build_equalizer() {
	mut body := vtk.box(true)
	mut controls := vtk.box(false)
	mut enabled := vtk.checkbox('Enabled', player.mix.eq_enabled)
	enabled.changed = fn [mut player] (mut button vtk.Ctl, mut _ vtk.App) {
		player.mix.eq_enabled = button.get_value() != 0
		player.backend.configure(player.mix)
	}
	controls.add(mut enabled)
	mut faders := vtk.box(false)
	mut sliders := []&vtk.Ctl{cap: audio.band_frequencies.len}
	mut levels := []&vtk.Ctl{cap: audio.band_frequencies.len}
	for band, frequency in audio.band_frequencies {
		heading := if frequency >= 1000 { '${frequency / 1000}k' } else { '${frequency}' }
		mut column := vtk.box(true)
		column.expand = true
		mut label := vtk.label(heading)
		label.text_align = .center
		mut level := vtk.label('0')
		level.min_w = 3
		level.text_align = .center
		mut slider := vtk.slider(-audio.max_gain_db, audio.max_gain_db)
		slider.vertical = true
		slider.slider_style = .thin
		slider.expand = false
		slider.set_value(0, notify: false)
		slider.set_tooltip('${frequency} Hz gain in dB')
		slider.changed = fn [mut player, mut level, band] (mut ctl vtk.Ctl, mut _ vtk.App) {
			gain := ctl.get_value()
			player.mix.gain_db[band] = gain
			level.set_text(if gain > 0 { '+${gain}' } else { '${gain}' })
			player.backend.configure(player.mix)
		}
		column.add(mut label)
		column.add(mut slider)
		column.add(mut level)
		faders.add(mut column)
		sliders << slider
		levels << level
	}
	controls.add(mut action_button('Flat', 'Reset all gains to 0 dB', fn [mut player, mut sliders, levels] (mut _ vtk.Ctl, mut _ vtk.App) {
		player.mix.gain_db = [10]int{}
		for i, mut slider in sliders {
			slider.set_value(0, notify: false)
			mut level := levels[i]
			level.set_text('0')
		}
		player.backend.configure(player.mix)
	}))
	body.add(mut controls)
	body.add(mut faders)
	player.eq_panel.add(mut body)
}

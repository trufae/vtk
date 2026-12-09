module slides

import math
import time
import vtk

fn (mut deck Deck) start_presenter_clock(mut app vtk.App) {
	deck.presentation_started = time.ticks()
	deck.presentation_clock = app.every(1000, fn [mut deck] (mut app vtk.App) {
		if deck.presenter_view { app.invalidate() }
	})
}

fn (mut deck Deck) stop_presenter_clock(mut app vtk.App) {
	if deck.presentation_clock > 0 {
		app.cancel_hook(deck.presentation_clock)
		deck.presentation_clock = 0
	}
}

fn presenter_time(started i64) string {
	seconds := math.max(i64(0), time.ticks() - started) / 1000
	return '${seconds / 60:02d}:${seconds % 60:02d}'
}

fn presenter_note_rows(notes string, width int) []string {
	mut rows := []string{}
	for line in notes.split('\n') {
		if line == '' {
			rows << ''
		} else {
			rows << wrap_text(line, math.max(1, width))
		}
	}
	return rows
}

fn presenter_notes_rect(area vtk.Rect) vtk.Rect {
	preview_height := math.max(2, (area.h - 4) * 55 / 100)
	top := area.y + preview_height + 3
	return vtk.Rect{area.x + 2, top, math.max(0, area.w - 4), math.max(0, area.y + area.h - 1 - top)}
}

fn paint_presenter(mut screen vtk.Screen, area vtk.Rect, deck &Deck) {
	index := deck.presentation_index
	slide := deck.slides[index] or { return }
	bg := slide_background()
	fg := slide_foreground()
	screen.fill(area, ` `, fg, bg)
	paint := deck.presentation_paint(index)
	header := '${presenter_time(deck.presentation_started)}    Slide ${paint.page} / ${paint.pages}'
	screen.text(area.x + 2, area.y, truncate_plain(header, area.w - 2), fg, bg, vtk.bold)
	notes := presenter_notes_rect(area)
	left_width := math.max(1, area.w * 58 / 100)
	panes := [
		vtk.Rect{area.x + 2, area.y + 2, math.max(0, left_width - 3), math.max(0, notes.y - area.y - 3)},
		vtk.Rect{area.x + left_width + 1, area.y + 2, math.max(0, area.w - left_width - 3), math.max(0, notes.y - area.y - 3)},
	]
	next := deck.visible_slide_from(index + 1, 1) or { -1 }
	for i, pane in panes {
		screen.text(pane.x, pane.y - 1, if i == 0 { 'Current slide' } else { 'Next slide' }, slide_dim(), bg, vtk.bold)
		preview := if i == 0 { index } else { next }
		if current := deck.slides[preview] {
			draw_slide(mut screen, fit_slide(pane), current.body, SlidePaint{
				presentation: true
				cache:        &deck.images
				base_dir:     deck.base_dir()
			})
		} else {
			screen.text(pane.x, pane.y, 'End of deck', slide_dim(), bg, 0)
		}
	}
	screen.text(notes.x, notes.y - 1, 'Speaker notes', slide_accent(), bg, vtk.bold)
	rows := presenter_note_rows(if slide.notes.trim_space() == '' {
		'No notes for this slide.'
	} else {
		slide.notes
	}, notes.w)
	first := vtk.clamp(deck.presenter_notes_top, 0, math.max(0, rows.len - notes.h))
	for i in 0 .. math.min(notes.h, rows.len - first) {
		screen.text(notes.x, notes.y + i, rows[first + i], fg, bg, 0)
	}
	hint := '← →  Navigate   P  Audience view   B  Blank   Esc  Exit'
	screen.text(area.x + 2, area.y + area.h - 1, truncate_plain(hint, area.w - 2), slide_dim(), bg, 0)
}

fn presenter_pointer(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut deck := c.context[Deck]() or { return false }
	notes := presenter_notes_rect(c.content_rect())
	if !deck.presenter_view || !notes.contains(e.x, e.y) || e.button !in [.wheel_up, .wheel_down] {
		return false
	}
	slide := deck.slides[deck.presentation_index] or { return false }
	rows := presenter_note_rows(slide.notes, notes.w)
	deck.presenter_notes_top = vtk.clamp(deck.presenter_notes_top + app.wheel_delta(e), 0,
		math.max(0, rows.len - notes.h))
	app.invalidate()
	return true
}

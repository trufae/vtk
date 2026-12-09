module slides

import time
import vtk

enum DeckEditKind {
	body
	notes
	insert
	remove
	move
	visibility
}

struct DeckEdit {
	kind   DeckEditKind
	from   int
	to     int
	before Slide
	after  Slide
mut:
	revision int
}

fn (mut deck Deck) reset_history() {
	deck.undo_stack = []
	deck.redo_stack = []
	deck.saved_revision = 0
	deck.next_revision = 0
	deck.last_text_edit = 0
	deck.dirty = false
}

fn (deck &Deck) revision() int {
	return if deck.undo_stack.len == 0 { 0 } else { deck.undo_stack.last().revision }
}

fn (mut deck Deck) record(mut edit DeckEdit, group_same_field bool) {
	deck.next_revision++
	edit.revision = deck.next_revision
	if group_same_field && deck.undo_stack.len > 0 {
		prev := deck.undo_stack.last()
		if prev.kind == edit.kind && prev.from == edit.from && prev.revision != deck.saved_revision {
			edit = DeckEdit{...edit, before: prev.before}
			deck.undo_stack[deck.undo_stack.len - 1] = edit
		} else {
			deck.undo_stack << edit
		}
	} else {
		deck.undo_stack << edit
	}
	deck.redo_stack = []
	deck.dirty = true
}

fn (mut deck Deck) change_text(kind DeckEditKind, text string, mut app vtk.App) {
	before := deck.slides[deck.current] or { return }
	mut after := before
	if kind == .notes { after.notes = text } else { after.body = text }
	if before.body == after.body && before.notes == after.notes { return }
	deck.slides[deck.current] = after
	now := time.ticks()
	mut edit := DeckEdit{kind: kind, from: deck.current, before: before, after: after}
	deck.record(mut edit, deck.last_text_edit > 0 && now - deck.last_text_edit < 600)
	deck.last_text_edit = now
	deck.refresh()
	app.invalidate()
}

fn pop_deck_edit(mut edits []DeckEdit) DeckEdit {
	edit := edits.last()
	edits[edits.len - 1] = DeckEdit{}
	edits.delete_last()
	return edit
}

fn (mut deck Deck) apply_edit(edit DeckEdit, reverse bool, mut app vtk.App) {
	index := edit.from
	mut selected := index
	match edit.kind {
		.body, .notes, .visibility {
			deck.slides[index] = if reverse { edit.before } else { edit.after }
		}
		.insert, .remove {
			if reverse == (edit.kind == .insert) {
				deck.slides.delete(index)
			} else {
				deck.slides.insert(index, if edit.kind == .insert { edit.after } else { edit.before })
			}
		}
		.move {
			from := if reverse { edit.to } else { index }
			selected = if reverse { index } else { edit.to }
			slide := deck.slides[from]
			deck.slides.delete(from)
			deck.slides.insert(selected, slide)
		}
	}
	if edit.kind in [.insert, .remove, .move] { deck.rebuild_thumbnails(mut app) }
	if edit.kind !in [.body, .notes] { deck.sync_presentation(mut app) }
	deck.dirty = deck.revision() != deck.saved_revision
	if edit.kind == .visibility && selected == deck.current {
		deck.last_text_edit = 0
		deck.refresh()
		app.invalidate()
		return
	}
	deck.select(selected, mut app)
	if edit.kind == .notes && deck.notes_visible { app.set_focus(deck.notes) }
}

fn (mut deck Deck) edit_deck(mut edit DeckEdit, mut app vtk.App) {
	deck.record(mut edit, false)
	deck.apply_edit(edit, false, mut app)
}

fn (mut deck Deck) undo_deck(mut app vtk.App) {
	if deck.undo_stack.len == 0 { return }
	edit := pop_deck_edit(mut deck.undo_stack)
	deck.redo_stack << edit
	deck.apply_edit(edit, true, mut app)
}

fn (mut deck Deck) redo_deck(mut app vtk.App) {
	if deck.redo_stack.len == 0 { return }
	edit := pop_deck_edit(mut deck.redo_stack)
	deck.undo_stack << edit
	deck.apply_edit(edit, false, mut app)
}

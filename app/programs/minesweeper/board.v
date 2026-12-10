module minesweeper

import math { max, min }
import rand

const board_side = 9
const cell_count = board_side * board_side
const mine_count = 10

enum Phase {
	ready
	playing
	won
	lost
}

enum Visibility {
	covered
	flagged
	open
}

struct Tile {
mut:
	mine     bool
	adjacent int
	state    Visibility
}

struct Board {
mut:
	tiles     [cell_count]Tile
	phase     Phase
	safe_left int = cell_count - mine_count
	flags     int
}

fn neighbors(index int) []int {
	col, row := index % board_side, index / board_side
	mut result := []int{cap: 8}
	for y in max(0, row - 1) .. min(board_side, row + 2) {
		for x in max(0, col - 1) .. min(board_side, col + 2) {
			other := y * board_side + x
			if other != index { result << other }
		}
	}
	return result
}

fn (mut b Board) add_mine(index int) {
	b.tiles[index].mine = true
	for other in neighbors(index) {
		b.tiles[other].adjacent++
	}
}

fn (mut b Board) seed(first int) {
	safe := neighbors(first)
	mut candidates := []int{cap: cell_count}
	for index in 0 .. cell_count {
		if index != first && index !in safe { candidates << index }
	}
	// The fixed board always has room for all mines outside the opening.
	rand.shuffle(mut candidates) or { panic(err) }
	for index in candidates[..mine_count] {
		b.add_mine(index)
	}
	b.phase = .playing
}

fn (mut b Board) toggle_flag(index int) {
	if b.phase in [.won, .lost] { return }
	match b.tiles[index].state {
		.covered {
			b.tiles[index].state = .flagged
			b.flags++
		}
		.flagged {
			b.tiles[index].state = .covered
			b.flags--
		}
		.open {}
	}
}

// Every neighbor of a zero is safe. Mark cells before visiting their neighbors
// so overlapping empty areas are counted only once.
fn (mut b Board) uncover(index int) {
	if b.tiles[index].state != .covered { return }
	b.tiles[index].state = .open
	b.safe_left--
	if b.tiles[index].adjacent == 0 {
		for other in neighbors(index) {
			b.uncover(other)
		}
	}
}

fn (mut b Board) reveal(index int) {
	if b.phase in [.won, .lost] || b.tiles[index].state != .covered { return }
	if b.phase == .ready { b.seed(index) }
	if b.tiles[index].mine {
		b.tiles[index].state = .open
		b.phase = .lost
		return
	}
	b.uncover(index)
	if b.safe_left == 0 { b.phase = .won }
}

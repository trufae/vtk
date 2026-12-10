module irc

import vtk

enum MemberChangeKind {
	join
	leave
	rename
}

struct MemberChange {
	kind MemberChangeKind
	nick string
	next string
}

struct NamesReply {
mut:
	names   map[string]string
	changes []MemberChange
}

struct Roster {
	view &vtk.Ctl
mut:
	names map[string]string
	reply ?&NamesReply
	dirty bool
	lines []ChatLine
}

fn (change MemberChange) apply(mut names map[string]string, casemapping string) bool {
	key := irc_key(change.nick, casemapping)
	match change.kind {
		.join {
			if names[key] == change.nick { return false }
			names[key] = change.nick
		}
		.leave, .rename {
			if key !in names { return false }
			names.delete(key)
			if change.kind == .rename { names[irc_key(change.next, casemapping)] = change.next }
		}
	}
	return true
}

fn (mut roster Roster) change(change MemberChange, casemapping string) {
	if !is_target(change.nick) { return }
	if change.apply(mut roster.names, casemapping) { roster.dirty = true }
	if mut reply := roster.reply { reply.changes << change }
}

fn (mut roster Roster) names_chunk(text string, prefixes string, casemapping string) {
	if roster.reply == none { roster.reply = &NamesReply{} }
	mut reply := roster.reply or { return }
	for token in text.split(' ') {
		nick := token.trim_left(prefixes).all_before('!')
		if is_target(nick) { reply.names[irc_key(nick, casemapping)] = nick }
	}
}

fn (mut roster Roster) finish_names(casemapping string) {
	mut reply := roster.reply or { return }
	// Membership events interleaved with NAMES take precedence over its snapshot.
	for change in reply.changes { change.apply(mut reply.names, casemapping) }
	roster.names = reply.names
	roster.reply = none
	roster.dirty = true
}

fn (mut roster Roster) flush() {
	if !roster.dirty { return }
	roster.dirty = false
	mut keys := roster.names.keys()
	keys.sort()
	roster.lines = keys.map(nick_line('', roster.names[it], ''))
	mut view := roster.view
	view.set_text(roster.lines.map(it.text).join('\n'))
}

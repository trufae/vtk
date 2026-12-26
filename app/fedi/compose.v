module fedi

import net.urllib
import os
import vtk

const audiences = ['public', 'unlisted', 'private', 'direct']

@[heap]
struct Composer {
mut:
	text       &vtk.Ctl
	visibility &vtk.Ctl
	files      &vtk.Ctl
	options    &vtk.Ctl
	duration   &vtk.Ctl
	message    &vtk.Ctl
	paths      []string
}

fn dropped(text string) []string {
	mut paths := []string{}
	for line in text.trim_space().split_into_lines() {
		mut path := line.trim_space().trim('"\'').replace('\\ ', ' ')
		if path.starts_with('file://') {
			path = urllib.path_unescape(path[7..]) or { return [] }
		}
		if !os.is_abs_path(path) || !os.is_file(path) { return [] }
		paths << path
	}
	return paths
}

fn (mut f Composer) attach(paths []string) {
	for path in paths {
		if path in f.paths { continue }
		if f.paths.len >= 4 || os.file_ext(path).to_lower() !in ['.png', '.jpg', '.jpeg', '.gif',
			'.webp'] {
			f.message.set_text('Choose up to four PNG, JPEG, GIF or WebP files')
			break
		}
		f.paths << path
	}
	f.files.set_text(if f.paths.len == 0 {
		'Drop pictures into the editor'
	} else {
		'${f.paths.len} attached · ' + f.paths.map(os.file_name(it)).join(' · ')
	})
}

fn (f &Composer) draft(mode string, target Status) !Draft {
	text := f.text.text().trim_space()
	visibility := audiences[f.visibility.get_value()]
	if text == '' && f.paths.len == 0 { return error('Write a post or attach a picture') }
	if mode == 'Reply' && audiences.index(visibility) < audiences.index(target.visibility) {
		return error('Choose the same or a narrower audience for this reply')
	}
	mut poll := ?NewPoll(none)
	if f.options.text().trim_space() != '' {
		choices := f.options.text().split('|').map(it.trim_space())
		if choices.len < 2 || choices.len > 4 || choices.any(it == '') {
			return error('Enter 2–4 poll choices separated by |')
		}
		if f.paths.len > 0 { return error('Remove pictures before adding a poll') }
		poll = NewPoll{choices, [3600, 86400, 259200, 604800][f.duration.get_value()]}
	}
	return Draft{
		status:           text
		visibility:       visibility
		in_reply_to_id:   if mode == 'Reply' { target.id } else { '' }
		quoted_status_id: if mode == 'Quote' { target.id } else { '' }
		poll:             poll
	}
}

fn (mut c Client) compose(mode string, target Status, mut app vtk.App) {
	a := c.accounts[c.active]
	if mode == 'Quote' && target.visibility !in ['public', 'unlisted'] {
		c.status.set_text('Only public and unlisted posts can be quoted')
		return
	}
	mut f := &Composer{
		text:       vtk.multiline('')
		visibility: vtk.combo()
		files:      vtk.label('Drop pictures into the editor')
		options:    vtk.entry('', 1024)
		duration:   vtk.combo()
		message:    vtk.label('')
	}
	for item in audiences { f.visibility.add_item(item) }
	f.visibility.set_value(if mode == 'Reply' {
		vtk.clamp(audiences.index(target.visibility), 0, 3)
	} else {
		0
	})
	for item in ['1 hour', '1 day', '3 days', '7 days'] { f.duration.add_item(item) }
	f.duration.set_value(1)
	f.text.set_wrap_mode(.word)
	f.text.min_w = 54
	f.text.min_h = 5
	if mode == 'Reply' { f.text.replace_selection('@${target.account.acct} ') }
	f.text.keyfn = fn [mut f] (mut _ vtk.Ctl, e vtk.Event, mut _ vtk.App) bool {
		if e.kind != .paste { return false }
		paths := dropped(e.text)
		if paths.len == 0 { return false }
		f.attach(paths)
		return true
	}
	mut body := vtk.box(true)
	body.add(mut vtk.label('@' + a.handle))
	if target.id != '' { body.add(mut vtk.label(mode + ' · @' + target.account.acct)) }
	body.add(mut f.text)
	body.add(mut f.files)
	mut tools := vtk.toolbar()
	mut attach := vtk.toolbutton('Attach… Ctrl+O')
	attach.changed = fn [mut f] (mut b vtk.Ctl, mut app vtk.App) {
		if path := app.file_pick_for(b.owner_window(), os.home_dir()) { f.attach([path]) }
	}
	tools.add(mut attach)
	mut remove := vtk.toolbutton('Remove last')
	remove.changed = fn [mut f] (mut _ vtk.Ctl, mut _ vtk.App) {
		if f.paths.len > 0 {
			f.paths.delete_last()
			f.attach([])
		}
	}
	tools.add(mut remove)
	tools.add(mut vtk.label('Audience'))
	tools.add(mut f.visibility)
	body.add(mut tools)
	body.add(mut vtk.label('Poll (optional) · separate choices with |'))
	mut poll := vtk.box(false)
	poll.add(mut f.options)
	poll.add(mut f.duration)
	body.add(mut poll)
	body.add(mut f.message)
	mut send := form_buttons(mut body, 'Publish (Ctrl+Enter)')
	mut dialog := app.dialog(mode, mut body)
	// Handle modified Enter before the focused control treats it as a click or newline.
	dialog.keyboardfn = fn [mut send, mut attach] (mut _ vtk.Ctl, e vtk.Event, mut _ vtk.App) bool {
		if e.kind != .key || !e.ctrl || e.alt || e.shift { return false }
		match e.key {
			int(vtk.Key.enter) {
				if e.key_action == .press { send.fire() }
			}
			`o`, `O` {
				if e.key_action == .press { attach.fire() }
			}
			else { return false }
		}
		return true
	}
	initial := f.text.text()
	dialog.closing = fn [c, f, initial] (mut w vtk.Ctl, mut app vtk.App) bool {
		if c.writing { return false }
		if w.dialog_result == 1 { return true }
		if f.text.text() == initial && f.paths.len == 0 && f.options.text() == '' { return true }
		return app.confirm_for(&w, 'Discard draft?', 'Discard this post and its attachments?')
	}
	send.changed = fn [mut f, mut c, mode, target, a, mut body, mut dialog] (mut _ vtk.Ctl, mut app vtk.App) {
		if c.writing { return }
		draft := f.draft(mode, target) or {
			f.message.set_text(err.msg())
			return
		}
		paths := f.paths.clone()
		f.message.set_text('Publishing…')
		body.disabled = true
		c.start(mut app, true, fn [a, draft, paths] () !Result {
			a.publish(draft, paths)!
			return Result{}
		}, fn [mut c, mut f, mut body, mut dialog] (result Result, mut app vtk.App) {
			body.disabled = false
			if result.failure != '' {
				f.message.set_text(result.failure)
				app.set_focus(f.text)
				return
			}
			dialog.dialog_result = 1
			app.close(mut dialog)
			app.notify('Published', 2200)
			c.fetch_page(false, mut app)
		})
	}
	app.set_focus(f.text)
	app.modal_for(mut dialog, c.window)
}

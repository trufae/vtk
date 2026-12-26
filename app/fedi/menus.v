module fedi

import vtk

const instructions = 'Ctrl+N   New post     Ctrl+R / F5   Refresh\nCtrl+K   Switch account     Ctrl+Q   Close\nCtrl+1–5   Switch timelines in sidebar order\nF10   File menu     Esc   Return to timeline\n\nTimeline\n↑ ↓ or J K   Select     Home / End   First / last\nPgUp / PgDn   Scroll     M   Post menu\nEnter   Reply     L   Like     B   Boost     Q   Quote\nCtrl+C   Copy text     Ctrl+L   Copy link\nS   Reveal or hide     P   Open pictures\n← →   Browse pictures     Esc   Close viewer\n\nComposer\nCtrl+O   Attach a picture     Ctrl+Enter   Publish\nEnter   New line     Esc   Cancel'

const file_keys = {
	'New post':       vtk.Binding{ key: `n`, ctrl: true }
	'Refresh':        vtk.Binding{ key: `r`, ctrl: true }
	'Switch account': vtk.Binding{ key: `k`, ctrl: true }
	'Close':          vtk.Binding{ key: `q`, ctrl: true }
}

const post_keys = {
	'Reply':         vtk.Binding{ key: int(vtk.Key.enter) }
	'Like':          vtk.Binding{ key: `l` }
	'Boost':         vtk.Binding{ key: `b` }
	'Quote':         vtk.Binding{ key: `q` }
	'Reveal':        vtk.Binding{ key: `s` }
	'View pictures': vtk.Binding{ key: `p` }
	'Copy text':     vtk.Binding{ key: `c`, ctrl: true }
	'Copy link':     vtk.Binding{ key: `l`, ctrl: true }
}

fn shortcut(keys map[string]vtk.Binding, command string) string {
	binding := keys[command] or { return '' }
	if binding.key == int(vtk.Key.enter) { return 'Enter' }
	return (if binding.ctrl { 'Ctrl+' } else { '' }) + rune(binding.key).str().to_upper()
}

fn (mut c Client) file_command(command string, mut app vtk.App) {
	if command == 'Close' {
		app.close(mut c.window)
		return
	}
	c.action(command, mut app)
}

fn (mut c Client) setup_menus() {
	mut file := c.window.add_menu('File')
	for command in ['New post', 'Refresh', '', 'Add account', 'Switch account', 'Sign out', '',
		'Close'] {
		if command == '' {
			file.menu_separator()
			continue
		}
		file.menu_item(command, fn [mut c, command] (mut _ vtk.Ctl, mut app vtk.App) {
			c.file_command(command, mut app)
		}, shortcut: shortcut(file_keys, command))
	}
	mut view := c.window.add_menu('View')
	for i, section in sections {
		view.menu_item(section, fn [mut c, section] (mut _ vtk.Ctl, mut app vtk.App) {
			c.action(section, mut app)
		}, shortcut: 'Ctrl+${i + 1}')
	}
	mut help := c.window.add_menu('Help')
	help.menu_item('Using Fedi', fn [c] (mut _ vtk.Ctl, mut app vtk.App) {
		app.msgbox_for(c.window, 'Using Fedi', instructions)
	}, shortcut: 'F1')
	help.menu_item('About', fn [c] (mut _ vtk.Ctl, mut app vtk.App) {
		app.about_app_for(c.window, app_info)
	})
	c.window.keyfn = fn [mut c] (mut _ vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		if e.kind != .key || e.alt || e.shift { return false }
		if e.ctrl {
			for command, binding in file_keys {
				if !binding.matches(e) { continue }
				if e.key_action == .press { c.file_command(command, mut app) }
				return true
			}
			index := e.key - int(`1`)
			if index < 0 || index >= sections.len { return false }
			if e.key_action == .press { c.action(sections[index], mut app) }
			return true
		}
		if e.key_action != .press { return false }
		match e.key {
			int(vtk.Key.f1) { app.msgbox_for(c.window, 'Using Fedi', instructions) }
			int(vtk.Key.f5) { c.action('Refresh', mut app) }
			int(vtk.Key.escape) { app.set_focus(c.feed) }
			else { return false }
		}
		return true
	}
	c.feed.prepare_context_menu = fn [mut c] (mut _ vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		c.select_at(e, mut app) or { return false }
		c.post_menu()
		return true
	}
}

fn (card &Card) caption(command string) string {
	match command {
		'Like' {
			if card.post.favourited { return 'Unlike' }
		}
		'Boost' {
			if card.post.reblogged { return 'Undo boost' }
		}
		'Reveal' {
			if card.shown { return 'Hide' }
		}
		else {}
	}
	return command
}

fn (mut c Client) post_menu() &vtk.Ctl {
	card := c.cards[c.selected]
	id := card.post.id
	mut menu := vtk.context_menu()
	for command in ['Reply', 'Like', 'Boost', 'Quote', 'Reveal', 'View pictures', 'View avatar',
		'Copy text', 'Copy link'] {
		if !card.offers(command) { continue }
		menu.menu_item(card.caption(command), fn [mut c, command, id] (mut _ vtk.Ctl, mut app vtk.App) {
			if c.selected >= c.cards.len || c.cards[c.selected].post.id != id {
				c.status.set_text('The timeline changed. Select the post again.')
				return
			}
			c.action(command, mut app)
		}, shortcut: shortcut(post_keys, command))
	}
	c.feed.set_menu(mut menu)
	return menu
}

const toolbar_commands = ['Reply', 'Boost', 'Like', 'Quote', 'View pictures', 'Refresh']

fn (card &Card) offers(command string) bool {
	match command {
		'Reveal' { return card.warned() }
		'View avatar' { return card.post.account.avatar_static != '' }
		'View pictures' { return card.shown && card.post.media_attachments.len > 0 }
		'Copy link' { return card.post.url != '' }
		'Copy text' { return card.shown && card.text != '' }
		'Boost', 'Quote' { return card.post.visibility in ['public', 'unlisted'] }
		else { return true }
	}
}

fn (mut c Client) sync_tools() {
	for i, mut button in c.tools.children() {
		command := toolbar_commands[i]
		if command == 'Refresh' { continue }
		if c.selected >= c.cards.len {
			button.disabled = true
			button.set_text(command)
		} else {
			card := c.cards[c.selected]
			button.disabled = !card.offers(command)
			button.set_text(card.caption(command))
		}
	}
	c.tools.invalidate_paint()
}

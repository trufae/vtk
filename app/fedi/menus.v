module fedi

import vtk

const instructions = 'Click Reply, Boost or the star under a post.\nClick a picture to fill the screen. Esc closes it.\nRight-click a post or choose More for all actions.\n\n↑ / ↓   Select a post    Enter   Reply\nN   New post    R   Refresh    P   Pictures\n\nAdd accounts from File. Switch account changes\nboth the timeline and the identity you post as.'

fn (mut c Client) setup_menus() {
	mut file := c.window.add_menu('File')
	for command in ['New post', 'Refresh', '', 'Add account', 'Switch account', 'Sign out', '',
		'Close'] {
		if command == '' {
			file.menu_separator()
			continue
		}
		file.menu_item(command, fn [mut c, command] (mut _ vtk.Ctl, mut app vtk.App) {
			if command == 'Close' {
				app.close(mut c.window)
				return
			}
			c.action(command, mut app)
		})
	}
	mut view := c.window.add_menu('View')
	for section in sections {
		view.menu_item(section, fn [mut c, section] (mut _ vtk.Ctl, mut app vtk.App) {
			c.action(section, mut app)
		})
	}
	mut help := c.window.add_menu('Help')
	help.menu_item('Using Fedi', fn [c] (mut _ vtk.Ctl, mut app vtk.App) {
		app.msgbox_for(c.window, 'Using Fedi', instructions)
	}, shortcut: 'F1')
	help.menu_item('About', fn [c] (mut _ vtk.Ctl, mut app vtk.App) {
		app.about_app_for(c.window, app_info)
	})
	c.window.keyfn = fn [c] (mut _ vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		if e.key != int(vtk.Key.f1) { return false }
		app.msgbox_for(c.window, 'Using Fedi', instructions)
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
		})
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

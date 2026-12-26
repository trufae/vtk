module fedi

import json2
import os
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'VTK Fedi'
	description: 'Read and publish on Mastodon'
	category:    'network'
}

pub fn run_args(args []string) {
	if common.forward_launch('fedi', args) { return }
	mut app := vtk.new_app()
	app.ctrl_c = .copy
	defer { app.fini() }
	common.run(mut app, fn [args] (mut app vtk.App) { launch(mut app, args) })
}

@[heap]
struct Client {
mut:
	window      &vtk.Ctl
	feed        &vtk.Ctl
	tools       &vtk.Ctl
	title       &vtk.Ctl
	status      &vtk.Ctl
	side        &vtk.Ctl
	accounts    []Account
	active      int
	section     int
	last_id     string
	cards       []Card
	selected    int
	width       int
	timer       int
	writing     bool
	images      map[string]Preview
	image_timer int
}

pub fn launch(mut app vtk.App, _ []string) {
	mut c := new_client(mut app)
	if os.exists(config_path()) {
		c.accounts = load_accounts() or {
			c.status.set_text(err.msg())
			[]Account{}
		}
	}
	c.navigate(0, 0, mut app)
}

fn load_accounts() ![]Account {
	accounts := json2.decode[[]Account](os.read_file(config_path())!)!
	for a in accounts {
		checked := account(a.server, a.token)!
		if checked.server != a.server || a.handle == '' { return error('Invalid saved account') }
	}
	return accounts
}

fn new_client(mut app vtk.App) &Client {
	mut c := &Client{
		window: app.window(app_info.name, 96, 32, application_id: 'vtk.fedi')
		tools:  vtk.toolbar()
		feed:   vtk.canvas(42, 12, none)
		title:  vtk.label('Welcome to Fedi')
		side:   vtk.box(true)
		status: vtk.statusbar('Add an account to begin')
	}
	mut body := vtk.box(true)
	mut main := vtk.box(false)
	mut center := vtk.box(true)
	mut bar := vtk.toolbar()
	bar.add(mut c.title)
	center.add(mut bar)
	c.setup_feed(mut app)
	c.setup_menus()
	center.add(mut c.feed)

	for label in toolbar_commands {
		mut b := vtk.toolbutton(label)
		b.changed = fn [mut c, label] (mut _ vtk.Ctl, mut app vtk.App) { c.action(label, mut app) }
		c.tools.add(mut b)
	}
	center.add(mut c.tools)
	center.expand = true
	c.side.min_w = 17
	c.side.max_w = 20
	main.expand = true
	main.add(mut c.side)
	main.add(mut center)
	body.add(mut main)
	body.add(mut c.status)
	c.window.add(mut body)
	app.set_default_focus(mut c.window, c.feed)
	cleanup := fn [mut c] (mut _ vtk.Ctl, mut app vtk.App) {
		c.cancel(mut app)
		c.clear_images(mut app)
	}
	c.window.destroy = cleanup
	c.window.on_closed = cleanup
	c.window.closing = fn [c] (mut _ vtk.Ctl, mut app vtk.App) bool {
		if c.writing { app.notify('Waiting for the server…', 2000) }
		return !c.writing
	}
	return c
}

fn (mut c Client) navigate(index int, section int, mut app vtk.App) {
	if c.writing { return }
	c.cancel(mut app)
	c.clear_images(mut app)
	c.active = index
	c.section = section
	c.cards = []
	c.selected = 0
	c.feed.top = 0
	c.feed.row_count = 0
	c.tools.hidden = c.accounts.len == 0
	c.sync_tools()
	for menu in c.window.children() {
		if menu.kind != .menu || menu.text() == 'Help' { continue }
		for mut item in menu.children() {
			item.disabled = c.accounts.len == 0 && item.text() !in ['Add account', 'Close']
		}
	}
	c.side.clear()
	c.side.add(mut vtk.label('  F E D I'))
	labels := if c.accounts.len == 0 {
		['Add account']
	} else {
		['New post', ...sections, 'Older posts', 'Switch account', 'Add account', 'Sign out']
	}
	for label in labels {
		if label == 'Older posts' && section >= 3 { continue }
		if label == 'Home' { c.side.add(mut vtk.label('  TIMELINES')) }
		if label == 'Switch account' { c.side.add(mut vtk.label('  ACCOUNTS')) }
		name := if label == 'New post' {
			'+ New post'
		} else if label == sections[section] {
			'› ' + label
		} else {
			label
		}
		mut b := vtk.toolbutton(name)
		b.changed = fn [mut c, label] (mut _ vtk.Ctl, mut app vtk.App) { c.action(label, mut app) }
		c.side.add(mut b)
	}
	c.feed.invalidate()
	app.set_focus(c.feed)
	if c.accounts.len == 0 {
		c.title.set_text('Welcome to Fedi')
		return
	}
	a := c.accounts[index]
	c.title.set_text('${sections[section]}   ·   @${a.handle}')
	path := a.timeline_path(endpoints[section])
	if raw := os.read_file(path) {
		if items := json2.decode[[]Status](raw) { c.display(items) }
	}
	c.fetch_page(false, mut app)
}

struct Result {
	items   []Status
	user    Author
	message string
	failure string
}

fn worker(task fn () !Result, ready chan Result) {
	result := task() or { Result{ failure: err.msg() } }
	ready <- result
}

fn (mut c Client) cancel(mut app vtk.App) {
	if c.timer != 0 { app.cancel_hook(c.timer) }
	c.timer = 0
}

fn (mut c Client) start(mut app vtk.App, writing bool, task fn () !Result, done fn (Result, mut vtk.App)) {
	c.cancel(mut app)
	c.writing = writing
	ready := chan Result{cap: 1}
	spawn worker(task, ready)
	c.timer = app.every(40, fn [mut c, ready, done] (mut app vtk.App) {
		select {
			result := <-ready {
				c.cancel(mut app)
				c.writing = false
				done(result, mut app)
			}
			else {
			}
		}
	})
}

fn (mut c Client) fetch_page(older bool, mut app vtk.App) {
	a := c.accounts[c.active]
	endpoint := endpoints[c.section]
	mut path := endpoint
	if older {
		if c.cards.len == 0 || c.last_id == '' {
			c.status.set_text('No older posts')
			return
		}
		separator := if endpoint.contains('?') { '&' } else { '?' }
		path += separator + 'max_id=' + c.last_id
	}
	c.feed.invalidate_paint()
	c.status.set_text(if c.cards.len > 0 {
		'Refreshing…'
	} else {
		'Loading…'
	})
	c.start(mut app, false, fn [a, path, older] () !Result {
		raw := a.api(path, '')!
		items := json2.decode[[]Status](raw)!
		if !older {
			save(a.timeline_path(path), raw) or { return Result{ items: items, message: 'Could not save offline copy' } }
			trim_media(os.join_path(a.cache_dir(), 'media'))
		}
		count := if items.len == 1 { '1 post' } else { '${items.len} posts' }
		return Result{ items: items, message: count + ' · Click pictures to enlarge · Right-click for actions · F1 Help' }
	}, fn [mut c, older] (result Result, mut app vtk.App) {
		if result.failure != '' {
			c.feed.invalidate_paint()
			c.status.set_text(if result.failure.starts_with('HTTP 401') {
				'Sign in again with File → Add account'
			} else if result.failure.starts_with('HTTP') {
				'Could not load posts · ' + result.failure
			} else {
				'Offline · ' + result.failure + ' · Refresh to retry'
			})
			return
		}
		if older && result.items.len == 0 {
			c.status.set_text('No older posts')
			return
		}
		c.clear_images(mut app)
		c.display(result.items)
		c.status.set_text(result.message)
	})
}

fn (mut c Client) action(label string, mut app vtk.App) {
	if c.writing {
		app.notify('Waiting for the server…', 1500)
		return
	}
	if label == 'Add account' || (label == 'New post' && c.accounts.len == 0) {
		c.login(mut app)
		if label == 'New post' && c.accounts.len > 0 { c.compose(label, Status{}, mut app) }
		return
	}
	if c.accounts.len == 0 {
		c.status.set_text('Choose Add account to sign in first')
		return
	}
	a := c.accounts[c.active]
	if label in sections {
		c.navigate(c.active, sections.index(label), mut app)
		return
	}
	match label {
		'Switch account' {
			i := app.list_choice_for(c.window, 'Accounts', c.accounts.map(it.handle), c.active)
			if i >= 0 { c.navigate(i, c.section, mut app) }
		}
		'Sign out' {
			if app.confirm_for(c.window, 'Sign out', 'Remove @${a.handle} from this device?') {
				mut next := c.accounts.clone()
				next.delete(c.active)
				c.store_accounts(next, 0, mut app)
			}
		}
		'Refresh', 'Older posts' { c.fetch_page(label == 'Older posts', mut app) }
		'New post' { c.compose(label, Status{}, mut app) }
		else {
			if c.selected >= c.cards.len {
				c.status.set_text('Select a post first')
				return
			}
			post := c.cards[c.selected].post
			match label {
				'Copy text', 'Copy link' {
					app.clipboard_set(if label == 'Copy text' {
						c.cards[c.selected].text
					} else {
						post.url
					})
					c.status.set_text('Copied to clipboard')
				}
				'View pictures' { c.view_pictures(0, mut app) }
				'View avatar' {
					open_gallery(a, [Media{ url: post.account.avatar_static, description: '@' + post.account.acct }], 0, mut app)
				}
				'Reply', 'Quote' { c.compose(label, post, mut app) }
				'Reveal' {
					if !c.cards[c.selected].warned() { return }
					c.cards[c.selected].shown = !c.cards[c.selected].shown
					c.width = 0
					c.sync_tools()
					c.feed.invalidate()
				}
				'Boost', 'Like' {
					if label == 'Boost' && post.visibility !in ['public', 'unlisted'] {
						c.status.set_text('Only public and unlisted posts can be boosted')
						return
					}
					verb := if label == 'Like' {
						if post.favourited { 'unfavourite' } else { 'favourite' }
					} else {
						if post.reblogged { 'unreblog' } else { 'reblog' }
					}
					c.status.set_text('Saving…')
					c.start(mut app, true, fn [a, post, verb] () !Result {
						raw := a.api('/statuses/${post.id}/${verb}', '{}')!
						return Result{ items: [json2.decode[Status](raw)!] }
					}, fn [mut c, verb] (r Result, mut app vtk.App) {
						if r.failure != '' {
							c.status.set_text(r.failure)
							return
						}
						s := r.items[0]
						actual := s.reblog or { &s }
						for mut card in c.cards {
							if card.post.id == actual.id {
								card.post = Status{ ...card.post, favourited: actual.favourited, reblogged: actual.reblogged, favourites_count: actual.favourites_count, reblogs_count: actual.reblogs_count }
							}
						}
						c.width = 0
						c.sync_tools()
						c.feed.invalidate_paint()
						c.status.set_text(match verb {
							'favourite' { 'Liked' }
							'unfavourite' { 'Like removed' }
							'reblog' { 'Boosted' }
							else { 'Boost removed' }
						})
					})
				}
				else {}
			}
		}
	}
}

fn (mut c Client) store_accounts(next []Account, index int, mut app vtk.App) {
	if os.exists(config_path()) || c.accounts.len > 0 {
		existing := load_accounts() or {
			c.status.set_text(err.msg())
			return
		}
		if existing != c.accounts {
			c.status.set_text('Accounts changed in another window. Reopen Fedi.')
			return
		}
	}
	save(config_path(), json2.encode(next)) or {
		c.status.set_text(err.msg())
		return
	}
	c.accounts = next.clone()
	c.status.set_text('Add an account to begin')
	c.navigate(index, 0, mut app)
}

fn form_buttons(mut body vtk.Ctl, title string) &vtk.Ctl {
	mut buttons := vtk.button_bar()
	mut cancel := vtk.button('Cancel')
	cancel.changed = fn (mut b vtk.Ctl, mut app vtk.App) {
		mut dialog := b.owner_window() or { return }
		app.close(mut dialog)
	}
	buttons.add(mut cancel)
	mut submit := vtk.button(title)
	buttons.add(mut submit)
	body.add(mut buttons)
	return submit
}

fn (mut c Client) login(mut app vtk.App) {
	mut box := vtk.box(true)
	mut server := vtk.entry('', 255)
	mut token := vtk.entry('', 2048)
	token.secret = true
	box.add(mut vtk.label('Server name (e.g. mastodon.social)'))
	box.add(mut server)
	box.add(mut vtk.label('Access token · Preferences → Development · read + write'))
	box.add(mut token)
	box.add(mut vtk.label('On your server, create an application and copy its token.'))
	mut message := vtk.label('')
	box.add(mut message)
	mut connect := form_buttons(mut box, 'Connect')
	mut d := app.dialog('Add Mastodon account', mut box)
	d.closing = fn [c] (mut _ vtk.Ctl, mut _ vtk.App) bool { return !c.writing }
	connect.changed = fn [mut c, mut server, mut token, mut box, mut message, mut d] (mut _ vtk.Ctl, mut app vtk.App) {
		if c.writing { return }
		a := account(server.text(), token.text().trim_space()) or {
			message.set_text(err.msg())
			return
		}
		message.set_text('Checking account…')
		box.disabled = true
		c.start(mut app, true, fn [a] () !Result {
			return Result{ user: json2.decode[Author](a.api('/accounts/verify_credentials', '')!)! }
		}, fn [mut c, a, mut box, mut message, mut d, mut token] (r Result, mut app vtk.App) {
			box.disabled = false
			if r.failure != '' || r.user.acct == '' {
				message.set_text(if r.failure.starts_with('HTTP 401') {
					'Check the access token and try again.'
				} else {
					'Check the server and token. ' + r.failure
				})
				app.set_focus(token)
				return
			}
			app.close(mut d)
			handle := r.user.acct + '@' + a.server
			mut next := c.accounts.filter(it.handle != handle)
			next << Account{ ...a, handle: handle }
			c.store_accounts(next, next.len - 1, mut app)
		})
	}
	app.set_default_button(mut d, connect)
	app.set_focus(server)
	app.modal_for(mut d, c.window)
}

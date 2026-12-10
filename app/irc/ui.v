module irc

import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'IRC'
	description: 'Chat on IRC servers'
	category:    'network'
}

const help = '/join #channel, /part, /msg nickname message, /me action, /nick nickname, /close, /quit, /quote command'
const max_history = 300
const max_tabs = 32

struct Transcript {
	page   &vtk.Ctl
	view   &vtk.Ctl
	roster ?&Roster
mut:
	target string
	lines  []ChatLine
	dirty  bool
}

@[heap]
struct Client {
mut:
	window        &vtk.Ctl
	address       &vtk.Ctl
	nick          &vtk.Ctl
	button        &vtk.Ctl
	tabs          &vtk.Ctl
	entry         &vtk.Ctl
	status        &vtk.Ctl
	logs          []Transcript
	session       ?Session
	timer         int
	registered    bool
	server_host   string
	current_nick  string
	casemapping   string
	chantypes     string = '#&+!'
	name_prefixes string = '@+'
}

pub fn run_args(args []string) {
	if common.forward_launch('irc', args) { return }
	mut app := vtk.new_app()
	defer { app.fini() }
	common.run(mut app, fn [args] (mut app vtk.App) { launch(mut app, args) })
}

pub fn launch(mut app vtk.App, args []string) {
	mut window := app.window(app_info.name, 82, 27, application_id: 'vtk.irc')
	mut client := &Client{
		window:  window
		address: vtk.entry(args[0] or { '' }, 512)
		nick:    vtk.entry(args[1] or { '' }, 64)
		button:  vtk.toolbutton('Connect')
		tabs:    vtk.tabs()
		entry:   vtk.entry('', max_command)
		status:  vtk.statusbar('Enter a server and nickname to connect. Type /help for commands.')
	}
	mut body := vtk.box(true)
	mut bar := vtk.toolbar()
	bar.add(mut vtk.label('Server'))
	bar.add(mut client.address)
	bar.add(mut vtk.label('Nick'))
	client.nick.max_w = 18
	bar.add(mut client.nick)
	bar.add(mut client.button)
	body.add(mut bar)
	client.add_log('')
	body.add(mut client.tabs)
	mut compose := vtk.toolbar()
	compose.add(mut vtk.label('Message'))
	compose.add(mut client.entry)
	mut send := vtk.toolbutton('Send')
	submit := fn [mut client] (mut _ vtk.Ctl, mut app vtk.App) {
		client.submit(mut app)
	}
	client.entry.submit = submit
	send.changed = submit
	compose.add(mut send)
	body.add(mut compose)
	body.add(mut client.status)
	window.add(mut body)
	toggle := fn [mut client] (mut _ vtk.Ctl, mut app vtk.App) {
		if client.session == none {
			client.start(mut app)
		} else {
			client.stop(mut app, 'Disconnected.')
		}
	}
	client.button.changed = toggle
	connect_from_field := fn [mut client] (mut _ vtk.Ctl, mut app vtk.App) {
		if client.session == none { client.start(mut app) }
	}
	client.address.submit = connect_from_field
	client.nick.submit = connect_from_field
	window.closing = fn [client] (mut owner vtk.Ctl, mut app vtk.App) bool {
		question := if client.session == none {
			'Close the IRC window?'
		} else {
			'Disconnect and close the IRC window?'
		}
		focus := app.focused_ctl()
		if app.confirm_for(&owner, 'Close IRC', question) { return true }
		if previous := focus {
			if current := app.focused_ctl() {
				if current.owner_window() == ?&vtk.Ctl(&owner)
					&& previous.owner_window() == current.owner_window() {
					app.set_focus(previous)
				}
			}
		}
		return false
	}
	cleanup := fn [mut client] (mut _ vtk.Ctl, mut app vtk.App) {
		client.stop(mut app, '')
	}
	window.on_closed = cleanup
	window.destroy = cleanup
	app.set_focus(client.address)
	if args.len >= 2 { client.start(mut app) }
}

fn (mut c Client) start(mut app vtk.App) {
	server := parse_server(c.address.text().trim_space()) or {
		c.status.set_text(err.msg())
		app.set_focus(c.address)
		return
	}
	nick := c.nick.text().trim_space()
	if !is_target(nick) || nick.contains_any('!@#&+*') {
		c.status.set_text('Enter a valid IRC nickname.')
		app.set_focus(c.nick)
		return
	}
	for c.logs.len > 1 { c.remove_log(mut app, c.logs.len - 1) }
	c.logs[0].lines = []
	mut server_view := c.logs[0].view
	server_view.set_text('')
	c.current_nick = nick
	c.registered = false
	c.server_host = log_text(server.host)
	c.casemapping = ''
	c.chantypes = '#&+!'
	c.name_prefixes = '@+'
	session := Session{}
	c.session = session
	c.button.set_text('Disconnect')
	c.status.set_text('Connecting to ${c.server_host}…')
	app.set_focus(c.entry)
	spawn run_session(server, nick, session)
	c.timer = app.every(50, fn [mut c, session] (mut app vtk.App) {
		for _ in 0 .. 64 {
			mut update := Update{}
			if session.updates.try_pop(mut update) != .success { break }
			if update.kind == .disconnected {
				c.append(0, update.problem)
				c.stop(mut app, 'Disconnected.')
				break
			}
			c.receive(mut app, update)
		}
		c.flush()
	})
}

fn (mut c Client) stop(mut app vtk.App, status string) {
	if session := c.session {
		session.stop.try_push(true)
		c.session = none
		c.registered = false
		app.cancel_hook(c.timer)
		c.window.set_text(app_info.name)
		c.button.set_text('Connect')
		c.status.set_text(status)
		if status != '' {
			for log in c.logs {
				if mut roster := log.roster {
					roster.names = map[string]string{}
					roster.reply = none
					roster.dirty = true
					roster.flush()
				}
			}
		}
	}
}

fn (mut c Client) add_log(target string) int {
	mut view := vtk.multiline('')
	view.readonly = true
	view.scrollbar = true
	view.set_wrap_mode(.word)
	mut content := view
	mut roster := ?&Roster(none)
	if c.is_channel(target) {
		mut names := vtk.multiline('')
		names.readonly = true
		names.scrollbar = true
		click_nick := fn [mut c] (mut ctl vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
			return c.query_click(mut ctl, event, mut app)
		}
		view.mousefn = click_nick
		names.mousefn = click_nick
		mut sidebar := vtk.box(true)
		sidebar.min_w = 10
		sidebar.add(mut vtk.label('Members'))
		sidebar.add(mut names)
		mut panes := vtk.split(false, 750)
		panes.resizable = true
		panes.add(mut view)
		panes.add(mut sidebar)
		content = panes
		roster = &Roster{ view: names }
	}
	c.logs << Transcript{
		page:   c.tabs.add_tab(if target == '' { 'Server' } else { log_text(target) }, mut content)
		view:   view
		roster: roster
		target: target
	}
	return c.logs.len - 1
}

fn (c &Client) find_log(target string) ?int {
	key := irc_key(target, c.casemapping)
	for i, log in c.logs {
		if irc_key(log.target, c.casemapping) == key { return i }
	}
	return none
}

fn (mut c Client) chat_log(target string) int {
	if index := c.find_log(target) { return index }
	return if is_target(target) && c.logs.len < max_tabs { c.add_log(target) } else { 0 }
}

fn (mut c Client) query_click(mut ctl vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
	if event.button != .left || !event.pressed || event.motion
		|| event.ctrl || event.shift || event.alt {
		return false
	}
	offset := ctl.text_offset_at(event.x, event.y) or { return false }
	log := c.logs[c.tabs.get_value()]
	roster := log.roster or { return false }
	lines := if &ctl == roster.view { roster.lines } else { log.lines }
	nick := nick_at(lines, offset) or { return false }
	if !is_target(nick) || c.is_channel(nick) { return false }
	index := c.chat_log(nick)
	if index == 0 {
		c.status.set_text('Close a tab before opening another conversation.')
	} else {
		c.tabs.set_value(index)
		app.set_focus(c.entry)
	}
	return true
}

fn (mut c Client) remove_log(mut app vtk.App, index int) {
	active := c.tabs.get_value()
	mut page := c.logs[index].page
	app.destroy_ctl(mut page)
	c.logs.delete(index)
	c.tabs.set_value(if active == index { 0 } else { active - int(index < active) })
}

fn (mut c Client) append(index int, text string) {
	c.append_line(index, ChatLine{ text: log_text(text) })
}

fn (mut c Client) append_line(index int, line ChatLine) {
	mut log := &c.logs[index]
	log.lines << line
	log.dirty = true
}

fn log_text(text string) string {
	return text.runes().filter(it >= 32 && (it < 127 || it > 159)).string()
}

fn (mut c Client) flush() {
	for mut log in c.logs {
		if mut roster := log.roster { roster.flush() }
		if !log.dirty { continue }
		log.dirty = false
		if log.lines.len > max_history { log.lines.delete_many(0, log.lines.len - max_history) }
		mut view := log.view
		text := log.lines.map(it.text).join('\n')
		view.set_text(text)
		if !view.scroll_hold { view.cursor = text.len }
	}
}

fn (c &Client) is_channel(target string) bool {
	return target != '' && c.chantypes.index_u8(target[0]) >= 0
}

fn (mut c Client) submit(mut app vtk.App) {
	input := c.entry.text()
	if input.trim_space() == '' { return }
	index := c.tabs.get_value()
	target := c.logs[index].target
	match input.to_lower() {
		'/help' {
			c.append(index, help)
			c.flush()
		}
		'/close' {
			if index == 0 { return }
			if c.session != none && c.is_channel(target) {
				if !c.send('PART ${target}') { return }
			} else {
				c.remove_log(mut app, index)
			}
		}
		else {
			command := command_line(input, target) or {
				c.status.set_text(err.msg())
				return
			}
			if !c.send(command) { return }
		}
	}
	c.entry.set_text('')
	app.set_focus(c.entry)
}

fn (mut c Client) send(command string) bool {
	session := c.session or {
		c.status.set_text('Connect to a server first.')
		return false
	}
	encode_command(command) or {
		c.status.set_text(err.msg())
		return false
	}
	if session.commands.try_push(command) != .success {
		c.status.set_text('The send queue is full. Try again.')
		return false
	}
	c.show_session_status()
	return true
}

fn (mut c Client) show_session_status() {
	c.status.set_text(if c.registered {
		'Connected as ${log_text(c.current_nick)}'
	} else {
		'Waiting for server registration…'
	})
}

fn (mut c Client) update_nick(nick string) {
	c.current_nick = nick
	if c.registered {
		c.window.set_text('${log_text(nick)}@${c.server_host} - ${app_info.name}')
	}
	c.show_session_status()
}

fn (mut c Client) receive(mut app vtk.App, update Update) {
	msg := update.message
	target := msg.params[0] or { '' }
	own := irc_key(msg.sender, c.casemapping) == irc_key(c.current_nick, c.casemapping)
	match msg.command {
		'001' {
			c.registered = true
			c.update_nick(if target != '' { target } else { c.current_nick })
		}
		'005' {
			for param in msg.params {
				if param.starts_with('CASEMAPPING=') { c.casemapping = param.all_after('=') }
				if param.starts_with('CHANTYPES=') { c.chantypes = param.all_after('=') }
				if param.starts_with('PREFIX=(') { c.name_prefixes = param.all_after(')') }
			}
		}
		'353', '366' {
			channel_param := if msg.command == '353' { 2 } else { 1 }
			room_name := msg.params[channel_param] or { '' }
			if roster_index := c.find_log(room_name) {
				if mut roster := c.logs[roster_index].roster {
					if msg.command == '353' {
						names := msg.params[3] or { return }
						roster.names_chunk(names, c.name_prefixes, c.casemapping)
					} else {
						roster.finish_names(c.casemapping)
					}
					return
				}
			}
		}
		'PRIVMSG', 'NOTICE' {
			if msg.params.len < 2 { return }
			text := msg.params[1]
			sent := update.kind == .sent
			sender := if sent { c.current_nick } else { msg.sender }
			room := if c.is_channel(target) || sent {
				target
			} else if msg.command == 'PRIVMSG' {
				sender
			} else {
				''
			}
			index := c.chat_log(room)
			if sent && !c.is_channel(target) && index != 0 { c.tabs.set_value(index) }
			c.append_line(index, if text.starts_with('\x01ACTION ') && text.ends_with('\x01') {
				nick_line('* ', sender, ' ' + text[8..text.len - 1])
			} else if msg.command == 'NOTICE' {
				nick_line('-', sender, '- ' + text)
			} else {
				nick_line('<', sender, '> ' + text)
			})
			return
		}
		'JOIN', 'PART', 'KICK', 'TOPIC' {
			index := if msg.command == 'JOIN' && own && c.is_channel(target) {
				channel := c.chat_log(target)
				c.tabs.set_value(channel)
				channel
			} else {
				c.find_log(target) or { 0 }
			}
			if index > 0 && ((msg.command == 'PART' && own) || (msg.command == 'KICK'
				&& irc_key(msg.params[1] or { '' }, c.casemapping) == irc_key(c.current_nick, c.casemapping))) {
				c.remove_log(mut app, index)
			} else if index > 0 {
				if mut roster := c.logs[index].roster {
					match msg.command {
						'JOIN' {
							roster.change(MemberChange{ kind: .join, nick: msg.sender }, c.casemapping)
						}
						'PART' {
							roster.change(MemberChange{ kind: .leave, nick: msg.sender }, c.casemapping)
						}
						'KICK' {
							kicked := msg.params[1] or { '' }
							roster.change(MemberChange{ kind: .leave, nick: kicked }, c.casemapping)
						}
						else {}
					}
				}
				c.append_line(index, nick_line('', msg.sender, ' ${msg.command} ${msg.params.join(' ')}'))
				return
			}
		}
		'NICK' {
			if !is_target(target) { return }
			c.change_channel_members(MemberChange{ kind: .rename, nick: msg.sender, next: target })
			if own {
				c.update_nick(target)
			} else if index := c.find_log(msg.sender) {
				if index > 0 && c.find_log(target) == none {
					c.logs[index].target = target
					mut page := c.logs[index].page
					page.set_text(log_text(target))
					c.append(index, '${msg.sender} is now ${target}')
				}
			}
		}
		'QUIT' { c.change_channel_members(MemberChange{ kind: .leave, nick: msg.sender }) }
		else {}
	}
	c.append(0, '${msg.command} ${msg.params.join(' ')}')
}

fn (mut c Client) change_channel_members(change MemberChange) {
	for log in c.logs {
		if mut roster := log.roster { roster.change(change, c.casemapping) }
	}
}

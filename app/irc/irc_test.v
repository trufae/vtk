module irc

import net
import time
import vtk

fn test_server_addresses_and_command_framing() ! {
	assert parse_server('chat.example')! == Server{'chat.example', 6697, true}
	assert parse_server('irc://localhost')! == Server{'localhost', 6667, false}
	assert parse_server('ircs://[::1]:7000')! == Server{'::1', 7000, true}
	for invalid in ['', 'irc://', 'https://chat.example', 'irc://nick@host', 'irc://host/#room',
		'irc://host:', 'irc://host:65536', 'irc://host:0', 'irc://host:abc'] {
		if _ := parse_server(invalid) {
			assert false, invalid
		}
	}
	assert encode_command(command_line('/msg Alice hello there', '')!)! == 'PRIVMSG Alice :hello there\r\n'
	assert command_line('//hello', '#chat')! == 'PRIVMSG #chat :/hello'
	assert command_line('/me waves', '#chat')! == 'PRIVMSG #chat :\x01ACTION waves\x01'
	assert command_line('/part', '#chat')! == 'PART #chat'
	for invalid in ['PING\nQUIT', 'PING\rQUIT', 'PING\x00QUIT', 'a'.repeat(max_command + 1)] {
		if _ := encode_command(invalid) {
			assert false, invalid
		}
	}
}

fn irc_peer(mut listener net.TcpListener) ! {
	mut conn := listener.accept()!
	defer { conn.close() or {} }
	conn.set_read_timeout(4 * time.second)
	assert conn.read_line() == 'NICK Guest\r\n'
	assert conn.read_line() == 'USER Guest 0 * :VTK IRC\r\n'
	conn.write_string(':test 001 Guest :Wel')!
	time.sleep(2 * poll_timeout)
	conn.write_string('come\r\n:test 005 Guest PREFIX=(ov)!+ :are supported\r\nPING :heartbeat\r\n')!
	assert conn.read_line() == 'PONG :heartbeat\r\n'
	assert conn.read_line() == 'JOIN #chat\r\n'
	conn.write_string(':Guest!g@host JOIN #chat\r\n' +
		':test 353 Guest = #CHAT :!Alice Guest +Bob\r\n' +
		':Bob!b@host NICK :Bobby\r\n:Dylan!d@host PART #chat\r\n' +
		':test 353 Guest = #chat :+Dylan Carol\r\n:test 366 Guest #chat :End of NAMES\r\n' +
		'@time=now :Alice!a@host PRIVMSG #CHAT :Hello there\r\n')!
	assert conn.read_line() == 'PRIVMSG Alice :Private hello\r\n'
	assert conn.read_line() == 'PRIVMSG #chat :Hi Alice\r\n'
	conn.write_string(':Carol!c@host QUIT :Leaving\r\n:Eve!e@host JOIN #CHAT\r\n' +
		':Alice!a@host KICK #chat Bobby :Bye\r\n:Alice!a@host NICK :Alicia\r\n' +
		':Alicia!a@host PRIVMSG Guest :Private message\r\n')!
	assert conn.read_line() == 'PART #chat\r\n'
	conn.write_string(':Guest!g@host PART #CHAT\r\n')!
	assert conn.read_line() == 'NICK NewGuest\r\n'
	conn.write_string(':Guest!g@host NICK :NewGuest\r\n')!
	assert conn.read_line() == 'QUIT :Leaving\r\n'
}

fn wait_for_text(mut app vtk.App, control &vtk.Ctl, text string) ! {
	deadline := time.ticks() + 3000
	for !control.text().contains(text) && time.ticks() < deadline {
		app.step(25)
	}
	if !control.text().contains(text) { return error('Expected ${text}, got ${control.text()}') }
}

fn click(mut app vtk.App, control &vtk.Ctl, column int, row int) {
	area := control.content_rect()
	event := vtk.Event{ kind: .mouse, x: area.x + column, y: area.y + row, button: .left }
	app.dispatch(vtk.Event{ ...event, pressed: true })
	app.dispatch(event)
}

fn answer_close(mut app vtk.App, window &vtk.Ctl, accept bool) {
	app.after(0, fn [window, accept] (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing IRC close dialog') }
		assert dialog.text() == 'Close IRC' && dialog.get_modal_owner() == ?&vtk.Ctl(window)
		assert dialog.children()[0].children()[0].text() == 'Disconnect and close the IRC window?'
		if accept { app.dispatch(vtk.Event{ key: int(vtk.Key.tab) }) }
		app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	})
}

fn test_chat_window_exchanges_irc_messages_and_disconnects_on_close() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	defer { listener.close() or {} }
	listener.set_accept_timeout(4 * time.second)
	address := listener.addr()!.str()
	peer := spawn irc_peer(mut listener)
	mut app := vtk.new_app()
	defer { app.fini() }
	app.rendering = vtk.RenderOptions{ backend: .memory }
	app.init()!
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	launch(mut app, ['irc://${address}', 'Guest'])
	mut window := app.top_window() or { panic('missing IRC window') }
	assert window.text() == 'IRC'
	body := window.children()[0].children()
	tabs, compose, status := body[1], body[2], body[3]
	wait_for_text(mut app, status, 'Connected as Guest')!
	assert window.text() == 'Guest@127.0.0.1 - IRC'
	mut input := compose.children()[1]
	assert input.has_focus()
	input.set_text('/join #chat')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	deadline := time.ticks() + 3000
	for tabs.children().len < 2 && time.ticks() < deadline { app.step(25) }
	assert tabs.children().map(it.text()) == ['Server', '#chat']
	assert tabs.get_value() == 1
	page := tabs.children()[1]
	panes := page.children()[0].children()
	chat := panes[0]
	members := panes[1].children()[1]
	assert chat.is_readonly() && members.is_readonly()
	wait_for_text(mut app, chat, '<Alice> Hello there')!
	assert members.text() == 'Alice\nBobby\nCarol\nGuest'
	app.redraw()
	assert page.rect().y == tabs.rect().y + 2
	assert members.rect().x > chat.rect().x + chat.rect().w
	assert app.snapshot().contains('Members')
	message_row := chat.text().split('\n').index('<Alice> Hello there')
	assert message_row >= 0
	click(mut app, chat, 8, message_row)
	assert tabs.get_value() == 1
	click(mut app, chat, 2, message_row)
	assert tabs.children().map(it.text()) == ['Server', '#chat', 'Alice']
	assert tabs.get_value() == 2 && input.has_focus()
	query := tabs.children()[2].children()[0]
	input.set_text('Private hello')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	wait_for_text(mut app, query, '<Guest> Private hello')!

	app.dispatch(vtk.Event{ key: `2`, ctrl: true })
	app.redraw()
	assert tabs.get_value() == 1
	click(mut app, members, 7, 0)
	assert tabs.get_value() == 1
	click(mut app, members, 2, 0)
	assert tabs.children().len == 3 && tabs.get_value() == 2 && input.has_focus()

	app.dispatch(vtk.Event{ key: `2`, ctrl: true })
	input.set_text('Hi Alice')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	wait_for_text(mut app, chat, '<Guest> Hi Alice')!
	wait_for_text(mut app, members, 'Alicia\nEve\nGuest')!
	assert members.text() == 'Alicia\nEve\nGuest'
	input.set_text('/part')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	server := tabs.children()[0].children()[0]
	wait_for_text(mut app, server, 'PART #CHAT')!
	assert tabs.children().map(it.text()) == ['Server', 'Alicia']
	assert tabs.children()[1].children()[0].text().contains('<Alicia> Private message')
	answer_close(mut app, window, false)
	assert !app.close(mut window) && !window.is_closed()
	assert input.has_focus()
	input.set_text('/nick NewGuest')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	wait_for_text(mut app, window, 'NewGuest@127.0.0.1 - IRC')!
	answer_close(mut app, window, true)
	assert app.close(mut window)
	assert window.text() == 'IRC'
	peer.wait()!
}

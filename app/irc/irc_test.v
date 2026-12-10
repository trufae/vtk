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
	conn.write_string('come\r\nPING :heartbeat\r\n')!
	assert conn.read_line() == 'PONG :heartbeat\r\n'
	assert conn.read_line() == 'JOIN #chat\r\n'
	conn.write_string(':Guest!g@host JOIN #chat\r\n@time=now :Alice!a@host PRIVMSG #CHAT :Hello there\r\n')!
	assert conn.read_line() == 'PRIVMSG #chat :Hi Alice\r\n'
	conn.write_string(':Alice!a@host PRIVMSG Guest :Private message\r\n')!
	assert conn.read_line() == 'PART #chat\r\n'
	conn.write_string(':Guest!g@host PART #CHAT\r\n')!
	assert conn.read_line() == 'QUIT :Leaving\r\n'
}

fn wait_for_text(mut app vtk.App, control &vtk.Ctl, text string) ! {
	deadline := time.ticks() + 3000
	for !control.text().contains(text) && time.ticks() < deadline {
		app.step(25)
	}
	if !control.text().contains(text) { return error('Expected ${text}, got ${control.text()}') }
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
	body := window.children()[0].children()
	tabs, compose, status := body[1], body[2], body[3]
	wait_for_text(mut app, status, 'Connected as Guest')!
	mut input := compose.children()[1]
	assert input.has_focus()
	input.set_text('/join #chat')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	deadline := time.ticks() + 3000
	for tabs.children().len < 2 && time.ticks() < deadline { app.step(25) }
	assert tabs.children().map(it.text()) == ['Server', '#chat']
	assert tabs.get_value() == 1
	chat := tabs.children()[1].children()[0]
	assert chat.is_readonly()
	wait_for_text(mut app, chat, '<Alice> Hello there')!
	input.set_text('Hi Alice')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	wait_for_text(mut app, chat, '<Guest> Hi Alice')!
	input.set_text('/part')
	app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
	server := tabs.children()[0].children()[0]
	wait_for_text(mut app, server, 'PART #CHAT')!
	assert tabs.children().map(it.text()) == ['Server', 'Alice']
	assert tabs.children()[1].children()[0].text().contains('<Alice> Private message')
	assert app.close(mut window)
	peer.wait()!
}

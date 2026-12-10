module irc

import io
import net
import net.mbedtls
import net.urllib
import time

const poll_timeout = 100 * time.millisecond

enum UpdateKind {
	received
	sent
	disconnected
}

struct Update {
	kind    UpdateKind
	message Message
	problem string
}

struct Session {
	stop     chan bool   = chan bool{cap: 1}
	commands chan string = chan string{cap: 32}
	updates  chan Update = chan Update{cap: 128}
}

fn (session Session) publish(update Update) bool {
	select {
		_ := <-session.stop {
			return false
		}
		session.updates <- update {
			return true
		}
	}
	return false
}

fn run_session(server Server, nick string, session Session) {
	connect(server, nick, session) or {
		session.publish(Update{ kind: .disconnected, problem: err.msg() })
	}
}

fn connect(server Server, nick string, session Session) ! {
	mut tcp := net.dial_tcp(urllib.join_host_port(server.host, server.port.str()))!
	defer { tcp.close() or {} }
	mut stopped := false
	if session.stop.try_pop(mut stopped) == .success { return }
	if server.tls {
		tcp.set_read_timeout(10 * time.second)
		mut tls := mbedtls.new_ssl_conn(validate: true)!
		defer { tls.close() or {} }
		tls.connect(mut tcp, server.host)!
		tcp.set_blocking(false)!
		tls.set_read_timeout(poll_timeout)
		exchange(mut tls, nick, session)!
	} else {
		tcp.set_blocking(false)!
		tcp.set_read_timeout(poll_timeout)
		tcp.set_write_timeout(5 * time.second)
		exchange(mut tcp, nick, session)!
	}
}

fn write_command(mut conn net.Connection, command string) ! {
	wire := encode_command(command)!
	if conn.write(wire.bytes())! != wire.len {
		return error('Incomplete IRC write.')
	}
}

fn exchange(mut conn net.Connection, nick string, session Session) ! {
	mut stopped := false
	if session.stop.try_pop(mut stopped) == .success { return }
	write_command(mut conn, 'NICK ${nick}')!
	write_command(mut conn, 'USER ${nick} 0 * :VTK IRC')!
	mut buffer := []u8{len: 4096}
	mut pending := []u8{cap: max_line}
	for {
		if session.stop.try_pop(mut stopped) == .success {
			write_command(mut conn, 'QUIT :Leaving') or {}
			return
		}
		for _ in 0 .. session.commands.cap {
			mut command := ''
			if session.commands.try_pop(mut command) != .success { break }
			write_command(mut conn, command)!
			message := parse_message(command)
			if message.command == 'PRIVMSG' && !session.publish(Update{
				kind:    .sent
				message: message
			}) {
				return
			}
		}
		count := conn.read(mut buffer) or {
			if err.code() == net.err_timed_out_code || err.code() == C.MBEDTLS_ERR_SSL_TIMEOUT {
				continue
			}
			if err is io.Eof { return error('Server closed the connection.') }
			return err
		}
		if count == 0 { return error('Server closed the connection.') }
		for byte in buffer[..count] {
			if byte != `\n` {
				if pending.len >= max_line { return error('Server sent an oversized IRC line.') }
				pending << byte
				continue
			}
			line := pending.bytestr().trim_string_right('\r')
			pending.clear()
			message := parse_message(line)
			if message.command == 'PING' && message.params.len > 0 {
				token := message.params.last()
				prefix := message.params[..message.params.len - 1].join(' ')
				write_command(mut conn, if prefix == '' {
					'PONG :${token}'
				} else {
					'PONG ${prefix} :${token}'
				})!
			} else if message.command != '' && !session.publish(Update{ message: message }) {
				return
			}
		}
	}
}

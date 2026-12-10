module irc

import net.urllib

const max_command = 510 // 512 bytes on the wire, including CRLF
const max_line = 8191 + 512 // IRCv3 tags can precede a regular IRC line

struct Server {
	host string
	port int
	tls  bool
}

fn parse_server(address string) !Server {
	if address == '' || address.bytes().any(it <= 32 || it == 127) {
		return error('Enter an IRC server address.')
	}
	url := urllib.parse(if address.contains('://') { address } else { 'ircs://' + address })!
	if url.scheme !in ['irc', 'ircs'] || url.hostname() == '' || url.host.contains('@')
		|| url.path !in ['', '/'] || address.contains_any('@?#') {
		return error('Use ircs://host[:port] or irc://host[:port].')
	}
	port := url.port()
	if url.host.ends_with(':') || (port != '' && (port.len > 5 || port.int() !in 1 .. 65536)) {
		return error('Invalid IRC port.')
	}
	tls := url.scheme == 'ircs'
	return Server{
		host: url.hostname()
		port: if port != '' {
			port.int()
		} else if tls {
			6697
		} else {
			6667
		}
		tls:  tls
	}
}

struct Message {
	sender  string
	command string
	params  []string
}

fn take_word(text string) (string, string) {
	space := text.index_u8(` `)
	if space < 0 { return text, '' }
	return text[..space], text[space + 1..].trim_left(' ')
}

fn parse_message(line string) Message {
	mut rest := line
	mut prefix := ''
	if rest.starts_with('@') {
		_, rest = take_word(rest)
	}
	if rest.starts_with(':') {
		prefix, rest = take_word(rest[1..])
	}
	command, arguments := take_word(rest)
	rest = arguments
	mut params := []string{}
	for rest != '' {
		if rest.starts_with(':') {
			params << rest[1..]
			break
		}
		word, tail := take_word(rest)
		params << word
		rest = tail
	}
	return Message{prefix.all_before('!').all_before('@'), command.to_upper(), params}
}

fn irc_key(name string, casemapping string) string {
	lower := name.to_lower_ascii()
	return match casemapping {
		'ascii' { lower }
		'strict-rfc1459', 'rfc1459-strict' { lower.replace_each(['[', '{', ']', '}', '\\', '|']) }
		else { lower.replace_each(['[', '{', ']', '}', '\\', '|', '^', '~']) }
	}
}

fn is_target(text string) bool {
	return text != '' && !text.starts_with(':') && !text.bytes().any(it <= 32 || it == 127 || it == `,`)
}

fn encode_command(line string) !string {
	if line == '' || line.len > max_command || line.contains_any('\r\n\x00') {
		return error('IRC commands must fit on one line of at most ${max_command} bytes.')
	}
	return line + '\r\n'
}

fn message_command(target string, text string) !string {
	if !is_target(target) || text.trim_space() == '' {
		return error('Enter a recipient and message.')
	}
	return 'PRIVMSG ${target} :${text}'
}

fn command_line(input string, target string) !string {
	if !input.starts_with('/') || input.starts_with('//') {
		if target == '' { return error('Select a channel or use /msg nickname message.') }
		return message_command(target, if input.starts_with('//') { input[1..] } else { input })
	}
	command, args := take_word(input[1..])
	return match command.to_lower() {
		'msg' {
			recipient, text := take_word(args)
			message_command(recipient, text)!
		}
		'me' {
			if args == '' { return error('Enter an action after /me.') }
			message_command(target, '\x01ACTION ${args}\x01')!
		}
		'part' {
			if args == '' && target != '' { 'PART ${target}' } else { 'PART ${args}' }
		}
		'quote' { args }
		'quit' {
			if args == '' { 'QUIT' } else { 'QUIT :${args}' }
		}
		else {
			if command == '' || !command.bytes().all(it.is_letter()) {
				return error('Enter an IRC command, such as /join #channel.')
			}
			if args == '' { command.to_upper() } else { '${command.to_upper()} ${args}' }
		}
	}
}

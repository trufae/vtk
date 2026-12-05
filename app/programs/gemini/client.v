module gemini

import encoding.utf8
import io
import net.ssl
import net.urllib
import time

const gemini_port = 1965
const max_url = 1024
const max_header = 1029 // status, space, up to 1024 bytes of metadata, and CRLF
const max_body = 1024 * 1024
const max_redirects = 5
const request_timeout = 10 * time.second
const mbedtls_certificate_verify_failed = -0x2700

struct Response {
	address string
	status  int
	meta    string
	body    string
}

fn parse_address(address string) !urllib.URL {
	if address.bytes().any(it <= 32 || it == 127) { return error('Invalid URL characters') }
	mut url := urllib.parse(address)!
	if url.scheme != 'gemini' { return error('Only Gemini URLs can open here') }
	authority := address.all_after('://').all_before('/').all_before('?').all_before('#')
	if url.hostname() == '' || authority.contains('@') || url.opaque != '' {
		return error('Expected a Gemini host without user information')
	}
	port := url.port()
	if (port != '' && (port.len > 5 || port.bytes().any(it < `0` || it > `9`)
		|| port.int() < 1 || port.int() > 65535)) || url.host.ends_with(':') {
		return error('Invalid Gemini port')
	}
	url.fragment = ''
	if url.path == '' { url.path = '/' }
	if url.str().len > max_url { return error('Gemini URL is too long') }
	return url
}

fn resolve_address(base string, reference string) !string {
	if reference == '' || reference.bytes().any(it <= 32 || it == 127) {
		return error('Invalid Gemini link')
	}
	url := urllib.parse(base)!
	return url.parse(reference)!.str()
}

fn parse_header(line string) !(int, string) {
	if line.len < 4 || line.len > max_header || !line.ends_with('\r\n')
		|| line[0] < `1` || line[0] > `6` || line[1] < `0` || line[1] > `9` {
		return error('Invalid Gemini response header')
	}
	status := line[..2].int()
	if line.len == 4 && status >= 40 { return status, '' }
	if line[2] != ` ` { return error('Invalid Gemini response header') }
	meta := line[3..line.len - 2]
	if !utf8.validate_str(meta) || meta.bytes().any(it < 32 || it == 127) {
		return error('Invalid Gemini response metadata')
	}
	return status, meta
}

fn fetch(address string, ca_file string) !Response {
	mut location := address
	for i in 0 .. max_redirects + 1 {
		url := parse_address(location)!
		response := request(url, ca_file)!
		if response.status / 10 != 3 { return response }
		if i == max_redirects { return error('Too many Gemini redirects') }
		location = resolve_address(response.address, response.meta)!
	}
	return error('Too many Gemini redirects')
}

fn request(url urllib.URL, ca_file string) !Response {
	address := url.str()
	port := if url.port() == '' { gemini_port } else { url.port().int() }
	mut conn := ssl.new_ssl_conn(validate: true, verify: ca_file, read_timeout: request_timeout) or {
		return error('Could not load the TLS trust store. Use CA to choose a PEM file.\n\n${err.msg()}')
	}
	defer { conn.close() or {} }
	conn.dial(url.hostname(), port) or {
		if err.code() == mbedtls_certificate_verify_failed {
			return error('Certificate verification failed for ${url.hostname()}. Use CA to select a trusted PEM certificate or CA bundle for this capsule.')
		}
		return err
	}
	conn.set_read_deadline(time.now().add(request_timeout))
	conn.write_string(address + '\r\n')!
	mut buffer := []u8{len: 4096}
	mut header := []u8{cap: max_header}
	for header.len < max_header {
		n := conn.read(mut buffer)!
		if n == 0 { break }
		newline := buffer[..n].index(u8(`\n`))
		if newline >= 0 {
			header << buffer[..newline + 1]
			status, meta := parse_header(header.bytestr())!
			body := if status / 10 == 2 && meta.to_lower().starts_with('text/') {
				read_body(mut conn, buffer[newline + 1..n])!
			} else {
				''
			}
			return Response{address, status, meta, body}
		}
		header << buffer[..n]
	}
	return error('Missing or oversized Gemini response header')
}

fn read_body(mut conn ssl.SSLConn, initial []u8) !string {
	mut body := initial.clone()
	mut buffer := []u8{len: 4096}
	for {
		n := conn.read(mut buffer) or {
			if err is io.Eof { break }
			return err
		}
		if n == 0 { break }
		if body.len + n > max_body { return error('Gemini page is larger than 1 MiB') }
		body << buffer[..n]
	}
	text := body.bytestr()
	if !utf8.validate_str(text) { return error('Gemini page is not UTF-8') }
	return text.trim_string_left('\xef\xbb\xbf')
}

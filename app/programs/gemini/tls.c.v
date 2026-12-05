module gemini

import crypto.sha256
import net.mbedtls
import net.urllib
import time

@[typedef]
struct C.mbedtls_x509_buf {
	len uint
	p   &u8
}

@[typedef]
struct C.mbedtls_x509_time {
	year int
	mon  int
	day  int
	hour int
	min  int
	sec  int
}

@[typedef]
struct C.mbedtls_x509_crt {
	raw      C.mbedtls_x509_buf
	valid_to C.mbedtls_x509_time
}

fn C.mbedtls_ssl_conf_authmode(&C.mbedtls_ssl_config, int)
fn C.mbedtls_ssl_get_verify_result(&C.mbedtls_ssl_context) u32
fn C.mbedtls_ssl_get_peer_cert(&C.mbedtls_ssl_context) &C.mbedtls_x509_crt

fn capsule_port(url urllib.URL) int {
	return if url.port() == '' { gemini_port } else { url.port().int() }
}

fn capsule_origin(url urllib.URL) string {
	return urllib.join_host_port(url.hostname().to_lower(), capsule_port(url).str())
}

fn dial_capsule(url urllib.URL, ca_file string, pins_file string) !&mbedtls.SSLConn {
	mut conn := mbedtls.new_ssl_conn(
		validate:     ca_file != ''
		verify:       ca_file
		read_timeout: request_timeout
	) or {
		return error('Could not initialize TLS.\n\n${err.msg()}')
	}
	mut accepted := false
	defer {
		if !accepted { conn.close() or {} }
	}
	if ca_file == '' {
		// Finish the handshake so we can inspect the leaf. The request starts
		// only after the remaining verification flags and the saved pin match.
		C.mbedtls_ssl_conf_authmode(&conn.conf, C.MBEDTLS_SSL_VERIFY_OPTIONAL)
	}
	conn.dial(url.hostname(), capsule_port(url)) or {
		if err.code() == C.MBEDTLS_ERR_X509_CERT_VERIFY_FAILED {
			return error('Certificate verification failed for ${capsule_origin(url)}. Check the custom bundle in CA.')
		}
		return err
	}
	if ca_file == '' {
		origin := capsule_origin(url)
		certificate := peer_certificate(conn, origin)!
		remember_certificate(pins_file, origin, certificate, time.now().unix())!
	}
	accepted = true
	return conn
}

fn peer_certificate(conn &mbedtls.SSLConn, origin string) !CertificatePin {
	flags := C.mbedtls_ssl_get_verify_result(&conn.ssl) & ~u32(C.MBEDTLS_X509_BADCERT_NOT_TRUSTED)
	if flags != 0 {
		mut reason := 'verification flags 0x${flags.hex()}'
		if flags & u32(C.MBEDTLS_X509_BADCERT_CN_MISMATCH) != 0 {
			reason = 'the hostname does not match'
		} else if flags & u32(C.MBEDTLS_X509_BADCERT_EXPIRED | C.MBEDTLS_X509_BADCERT_FUTURE) != 0 {
			reason = 'the certificate is outside its validity dates'
		}
		return error('Invalid certificate for ${origin}: ${reason}.')
	}
	peer := C.mbedtls_ssl_get_peer_cert(&conn.ssl)
	if unsafe { peer == nil } || peer.raw.len == 0 {
		return error('Missing server certificate for ${origin}.')
	}
	der := unsafe { peer.raw.p.vbytes(int(peer.raw.len)) }
	end := peer.valid_to
	expiry := time.new(time.Time{
		year:   end.year
		month:  end.mon
		day:    end.day
		hour:   end.hour
		minute: end.min
		second: end.sec
	})
	return CertificatePin{sha256.sum(der).hex(), expiry.as_utc().unix()}
}

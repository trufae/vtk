module gemini

import json2
import os
import os.filelock
import sync
import time
import vtk

struct CertificatePin {
	fingerprint string
	expires     i64
}

const certificate_store_mutex = sync.new_mutex()

fn certificate_store_path() !string {
	return os.join_path(os.config_dir()!, 'vtk', 'gemini-certificates.json')
}

fn read_certificates(path string) !map[string]CertificatePin {
	text := os.read_file(path) or {
		if os.exists(path) || os.is_link(path) { return err }
		return map[string]CertificatePin{}
	}
	return json2.decode[map[string]CertificatePin](text)
}

fn lock_certificates(path string) !filelock.FileLock {
	os.mkdir_all(os.dir(path))!
	sidecar := path + '.lock'
	mut file := os.open_append(sidecar)!
	file.close()
	mut guard := filelock.new_file(sidecar)
	if !guard.wait_acquire(500 * time.millisecond) {
		return error('Could not lock the Gemini certificate store.')
	}
	return guard
}

fn remember_certificate(path string, origin string, observed CertificatePin, now i64) ! {
	if observed.expires <= now { return error('The certificate for ${origin} has expired.') }
	mut mutex := certificate_store_mutex
	mutex.lock()
	defer { mutex.unlock() }
	mut guard := lock_certificates(path)!
	defer { guard.release() }
	mut pins := read_certificates(path)!
	if saved := pins[origin] {
		if saved.fingerprint == observed.fingerprint { return }
		if saved.expires > now || saved.expires <= 0 {
			return error('Certificate changed for ${origin}.\n\nSaved SHA-256: ${saved.fingerprint}\nPresented SHA-256: ${observed.fingerprint}\n\nVerify the new certificate before choosing Forget Site in CA.')
		}
	}
	pins[origin] = observed
	vtk.save_atomic(path, json2.encode(pins))!
}

fn forget_certificate(path string, origin string) ! {
	mut mutex := certificate_store_mutex
	mutex.lock()
	defer { mutex.unlock() }
	mut guard := lock_certificates(path)!
	defer { guard.release() }
	mut pins := read_certificates(path)!
	if origin !in pins { return }
	pins.delete(origin)
	vtk.save_atomic(path, json2.encode(pins))!
}

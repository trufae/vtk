module common

import json2
import os
import os.filelock
import rand
import vtk

const session_env = 'VTK_DESKTOP_SESSION'

pub struct LaunchRequest {
pub:
	program   string
	args      []string
	directory string
}

pub fn (request LaunchRequest) resolve(path string) string {
	if path == '' || request.directory == '' || os.is_abs_path(path) {
		return path
	}
	return os.join_path(request.directory, path)
}

pub fn (request LaunchRequest) first_path() ?string {
	for arg in request.args {
		if !arg.starts_with('--') {
			return request.resolve(arg)
		}
	}
	return none
}

pub struct DesktopSession {
	directory string
	previous  ?string
mut:
	lease filelock.FileLock
}

pub fn start_desktop_session() !DesktopSession {
	directory := os.join_path(os.temp_dir(), 'vtk-desktop-${rand.uuid_v4()}')
	os.mkdir(directory, mode: 0o700)!
	owner := os.join_path(directory, 'owner')
	mut lease := filelock.new_file(owner)
	mut ready := false
	defer {
		if !ready {
			lease.release()
			os.rmdir_all(directory) or {}
		}
	}
	os.write_file(owner, '')!
	if !lease.try_acquire() {
		return error('Cannot lock the VTK desktop session.')
	}
	previous := os.getenv_opt(session_env)
	if os.setenv(session_env, directory, true) != 0 {
		return error('Cannot publish the VTK desktop session.')
	}
	ready = true
	return DesktopSession{ directory: directory, previous: previous, lease: lease }
}

pub fn (mut session DesktopSession) close() {
	if previous := session.previous {
		os.setenv(session_env, previous, true)
	} else {
		os.unsetenv(session_env)
	}
	session.lease.release()
	os.rmdir_all(session.directory) or {}
}

pub fn (session &DesktopSession) requests() []LaunchRequest {
	mut names := os.ls(session.directory) or { return [] }
	names.sort()
	mut requests := []LaunchRequest{}
	for name in names {
		if !name.ends_with('.json') {
			continue
		}
		path := os.join_path(session.directory, name)
		text := os.read_file(path) or { continue }
		os.rm(path) or { continue }
		requests << (json2.decode[LaunchRequest](text) or { continue })
	}
	return requests
}

// Applications launched in a desktop terminal inherit its session directory.
// The lease distinguishes a live desktop from a directory left after a crash.
pub fn forward_launch(program string, args []string) bool {
	directory := os.getenv(session_env)
	if directory == '' {
		return false
	}
	owner := os.join_path(directory, 'owner')
	if !os.is_file(owner) {
		return false
	}
	mut lease := filelock.new_file(owner)
	if lease.try_acquire() {
		lease.release()
		return false
	}
	request := LaunchRequest{ program: program, args: args, directory: os.getwd() }
	path := os.join_path(directory, '${os.getpid()}-${rand.uuid_v4()}.json')
	vtk.save_atomic(path, json2.encode(request, escape_unicode: true, time_as_unix: true)) or {
		eprintln('Cannot reach the VTK desktop: ${err.msg()}')
	}
	return true
}

module vtk

import os
import os.filelock
import time

fn read_optional_ini(path string) !string {
	return os.read_file(path) or {
		if os.exists(path) || os.is_link(path) { return err }
		''
	}
}

fn ini_section(lines []string, section string) (int, int) {
	mut start := -1
	for i, line in lines {
		header := line.trim_space()
		if !header.starts_with('[') || !header.ends_with(']') { continue }
		if start >= 0 { return start, i }
		if header == section { start = i }
	}
	return start, lines.len
}

fn replace_ini_section(text string, section string, entries []string) string {
	lines := text.split('\n')
	start, end := ini_section(lines, section)
	head := lines[..if start >= 0 { start } else { end }].join('\n').trim_right('\r\n')
	tail := lines[end..].join('\n').trim_right('\r\n')
	mut sections := []string{cap: 3}
	if head != '' { sections << head }
	if entries.len > 0 { sections << section + '\n' + entries.join('\n') }
	if tail != '' { sections << tail }
	return if sections.len > 0 { sections.join('\n\n') + '\n' } else { '' }
}

// Lock a stable sidecar because the settings file is replaced atomically.
fn lock_ini(path string) !filelock.FileLock {
	sidecar := path + '.lock'
	mut file := os.open_append(sidecar)!
	file.close()
	mut guard := filelock.new_file(sidecar)
	if !guard.wait_acquire(500 * time.millisecond) { return error('Cannot lock settings file ${path}.') }
	return guard
}

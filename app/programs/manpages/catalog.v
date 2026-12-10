module manpages

import compress.gzip
import os

const compression = {
	'.gz':   'gzip'
	'.Z':    'gzip'
	'.bz2':  'bzip2'
	'.xz':   'xz'
	'.lzma': 'xz'
	'.zst':  'zstd'
}

struct Page {
	name    string
	section string
	path    string
	root    string
}

fn (page Page) title() string {
	return if page.section == '' { page.name } else { '${page.name}(${page.section})' }
}

fn manual_stem(filename string) string {
	return if os.file_ext(filename) in compression { filename.all_before_last('.') } else { filename }
}

fn page_from_path(path string) Page {
	stem := manual_stem(os.file_name(path))
	section := os.file_ext(stem).trim_left('.')
	dir := os.dir(path)
	folder := os.file_name(dir)
	in_manual_tree := folder.starts_with('man') && folder.len > 3 && section.starts_with(folder[3..])
	if in_manual_tree || (section != '' && (section[0].is_digit() || section in ['l', 'n'])) {
		return Page{stem.all_before_last('.'), section, path, if in_manual_tree { os.dir(dir) } else { dir }}
	}
	return Page{name: stem, path: path, root: dir}
}

fn manual_paths() []string {
	paths := os.getenv('MANPATH')
	configured := paths.split(os.path_delimiter)
	if '' !in configured { return configured }
	mut defaults := ['/usr/local/share/man', '/usr/local/man', '/usr/share/man']
	if executable := os.find_abs_path_of_executable('manpath') {
		result := os.exec([executable, '-q'])
		if result.exit_code == 0 && result.output.trim_space() != '' {
			return result.output.trim_space().split(os.path_delimiter)
		}
	}
	mut roots := []string{}
	for path in configured {
		if path == '' { roots << defaults } else { roots << path }
	}
	return roots
}

fn read_catalog(paths []string) []Page {
	mut pages := []Page{}
	mut visited := map[string]bool{}
	mut indexed := map[string]bool{}
	for path in paths {
		if path == '' || !os.is_dir(path) { continue }
		root := os.real_path(path)
		if root in visited { continue }
		visited[root] = true
		for section_dir in os.ls(root) or { continue } {
			if !section_dir.starts_with('man') || section_dir.len <= 3 { continue }
			section := section_dir[3..]
			dir := os.join_path(root, section_dir)
			for filename in os.ls(dir) or { continue } {
				stem := manual_stem(filename)
				page_section := os.file_ext(stem).trim_left('.')
				if page_section == '' || !page_section.starts_with(section) { continue }
				name := stem.all_before_last('.')
				if name == '' || name.starts_with('.') { continue }
				file := os.join_path(dir, filename)
				page := Page{name, page_section, file, root}
				key := page.title()
				if key in indexed || !os.is_file(file) { continue }
				indexed[key] = true
				pages << page
			}
		}
	}
	pages.sort_with_compare(fn (a &Page, b &Page) int {
		order := a.name.to_lower().compare(b.name.to_lower())
		return if order == 0 { a.section.compare(b.section) } else { order }
	})
	return pages
}

fn search_pages(pages []Page, query string, selected_section string) []int {
	text := query.to_lower().trim_space()
	mut words := text.fields()
	mut section := ''
	if text.ends_with(')') {
		if start := text.last_index('(') {
			section = text[start + 1..text.len - 1].trim_space()
			words = text[..start].fields()
		}
	} else if words.len > 0 && words[0][0].is_digit()
		&& (words[0].bytes().all(it.is_digit()) || pages.any(it.section.to_lower() == words[0])) {
		section = words[0]
		words = words[1..]
	}
	mut exact := []int{}
	mut matches := []int{}
	for i, page in pages {
		if selected_section != '' && page.section != selected_section { continue }
		if section != '' && page.section.to_lower() != section { continue }
		name := if words.len == 0 { '' } else { page.name.to_lower() }
		if !words.all(name.contains(it)) { continue }
		if words.len > 0 && name in words {
			exact << i
		} else {
			matches << i
		}
	}
	exact << matches
	return exact
}

fn read_source(path string) !string {
	info := os.stat(path)!
	if info.get_mode().typ != .regular {
		return error('${os.file_name(path)} is not a regular file')
	}
	ext := os.file_ext(path)
	if ext == '.gz' { return (gzip.decompress(os.read_bytes(path)!)!).bytestr() }
	if tool := compression[ext] {
		executable := os.find_abs_path_of_executable(tool) or {
			return error('${tool} is required to open ${os.file_name(path)}')
		}
		result := os.exec([executable, '-dc', os.abs_path(path)])
		if result.exit_code != 0 { return error('Could not decompress ${os.file_name(path)}') }
		return result.output
	}
	return os.read_file(path)
}

fn alias_target(source string) ?string {
	mut target := ''
	for raw in source.split_into_lines() {
		line := raw.trim_space()
		if line == '' || line.starts_with(r'.\"') { continue }
		if target != '' { return none }
		macro, args := roff_request(line)
		if macro != 'so' { return none }
		target = roff_arguments(args)[0] or { return none }
	}
	return if target == '' { none } else { ?string(target) }
}

fn (page Page) source() !string {
	mut path := page.path
	mut visited := map[string]bool{}
	for {
		path = os.real_path(path)
		if path in visited { return error('Circular manual page alias') }
		visited[path] = true
		source := read_source(path)!
		target := alias_target(source) or { return source }
		if os.is_abs_path(target) || '..' in target.split_any('/\\') {
			return error('Unsupported manual page alias ${target}')
		}
		base := if target.contains('/') { page.root } else { os.dir(path) }
		path = os.join_path(base, target)
		if os.is_file(path) { continue }
		for suffix, _ in compression {
			if os.is_file(path + suffix) {
				path += suffix
				break
			}
		}
	}
	return error('Could not resolve manual page alias')
}

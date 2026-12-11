module start

import io.util
import os
import vtk

fn test_metadata_accepts_one_character_or_emoji_as_an_icon() ! {
	for icon in ['W', '👩‍💻', ''] {
		info := vtk.AppInfo{ name: 'Example', icon: icon }
		assert vtk.parse_app_info(info.encode())! == info
	}
	assert vtk.parse_app_info('format=1\nname=Example\nicon=document\n')! == vtk.AppInfo{
		name: 'Example'
	}
}

fn test_programs_section_preserves_order_and_literal_arguments() {
	assert parse_programs('[other]\nWord = vtk-word') == none
	assert (parse_programs('[programs]\n# Empty') or { panic('missing section') }).len == 0
	programs := parse_programs('[programs]\nMy Word = vtk-word "notes and plans.md"\nBroken = "unterminated\nFiles = vtk-files --icons\n[other]\nClock = vtk-clock') or {
		panic('missing section')
	}
	assert programs.map(it.info.name) == ['My Word', 'Files']
	assert programs[0].command == ['vtk-word', 'notes and plans.md']
	$if vtk_shared_desktop ? {
		assert programs[0].bundled == ''
	} $else {
		assert programs[0].bundled == 'word'
	}
	assert programs[1].command == ['vtk-files', '--icons']
}

fn test_desktop_folder_is_configured_independently_of_programs() ! {
	directory := util.temp_dir(pattern: 'vtk-desktop-folder-')!
	defer { os.rmdir_all(directory) or {} }
	config := os.join_path(directory, '.vtk-desktop.ini')
	cache := os.join_path(directory, '.vtk-menu.ini')
	executable := fixture_executable(directory, 'vtk-external')!
	os.write_file(config, '[desktop]\nfolder = My Desktop\n')!
	catalog := load(config, cache, directory)
	assert catalog.desktop_folder == os.join_path(directory, 'My Desktop')
	assert !catalog.custom && catalog.programs.any(it.command == [executable])
	os.write_file(config, '[programs]\nExample = hello\n[desktop]\nfolder = My Desktop\n')!
	custom := load(config, cache, '')
	assert custom.custom && custom.programs[0].command == ['hello']
	assert custom.desktop_folder == catalog.desktop_folder
}

fn fixture_executable(directory string, name string) !string {
	extension := if os.user_os() == 'windows' { '.exe' } else { '' }
	path := os.join_path(directory, name + extension)
	os.write_file(path, '')!
	$if !windows {
		os.chmod(path, 0o700)!
	}
	return path
}

fn test_discovered_apps_are_grouped_by_category() ! {
	directory := util.temp_dir(pattern: 'vtk-categories-')!
	defer { os.rmdir_all(directory) or {} }
	for category in ['games', 'extra', 'network', 'utilities', 'graphics', 'office'] {
		executable := fixture_executable(directory, 'vtk-test-${category}')!
		info := vtk.AppInfo{ name: category, category: category }
		os.write_file(executable + '.vtk-app', info.encode())!
	}
	catalog := load(os.join_path(directory, 'desktop.ini'), os.join_path(directory, 'menu.ini'),
		directory)
	programs := catalog.programs.filter(it.bundled == '')
	assert programs.map(it.info.name) == ['office', 'graphics', 'utilities', 'network', 'games', 'extra']
	assert programs.map(it.info.category_label()) == ['Office', 'Graphics', 'Utilities', 'Network', 'Games', 'Other']
}

fn test_menu_cache_refreshes_metadata_and_tracks_effective_path() ! {
	directory := util.temp_dir(pattern: 'vtk-path-')!
	defer { os.rmdir_all(directory) or {} }
	first := os.join_path(directory, 'first = here')
	second := os.join_path(directory, 'second')
	os.mkdir(first)!
	os.mkdir(second)!
	primary := fixture_executable(first, 'vtk-example')!
	alternate := fixture_executable(second, 'vtk-example')!
	for name in ['vtk3d', 'vtk-desktop', 'vtk-menu', 'vtk-start', 'vtk', 'vtk-', 'vtk--',
		'other'] {
		fixture_executable(first, name)!
	}
	$if !windows {
		os.write_file(os.join_path(first, 'vtk-not-executable'), '')!
	}
	os.mkdir(os.join_path(first, if os.user_os() == 'windows' { 'vtk-dir.exe' } else { 'vtk-dir' }))!
	original := vtk.AppInfo{
		name:        'Example'
		icon:        '👩‍💻'
		category:    'office'
		description: 'First = original'
		author:      'Ana Example'
		copyright:   '© 2026 Ana Example'
		licenses:    'MIT OR Apache-2.0'
	}
	os.write_file(primary + '.vtk-app', original.encode())!
	os.write_file(alternate + '.vtk-app', vtk.AppInfo{ name: 'Alternate' }.encode())!
	path_list := [first, second].join(os.path_delimiter)
	cache := os.join_path(directory, '.vtk-menu.ini')
	config := os.join_path(directory, '.vtk-desktop.ini')
	assert !os.exists(cache)
	programs := load(config, cache, path_list).programs.filter(it.bundled == '')
	assert programs.len == 1
	assert programs[0].info == original
	assert programs[0].command == [primary]
	saved := os.read_file(cache)!
	assert read_cache(cache)![primary] == original
	os.write_file(primary + '.vtk-app', vtk.AppInfo{ name: 'Edited' }.encode())!
	updated := load(config, cache, path_list).programs.filter(it.bundled == '')
	assert updated[0].info.name == 'Edited'
	assert os.read_file(cache)! != saved

	added := fixture_executable(first, 'vtk-new-tool')!
	os.write_file(added + '.vtk-app', 'invalid')!
	assert load(config, cache, path_list).programs.filter(it.bundled == '').map(it.info.name) ==
		['Edited', 'New Tool']
	swapped := load(config, cache, [second, first].join(os.path_delimiter)).programs.filter(it.bundled == '')
	assert swapped[0].info.name == 'Alternate'
	assert swapped[0].command == [alternate]
	os.rm(alternate)!
	os.rm(added)!
	changed := load(config, cache, path_list).programs.filter(it.bundled == '')
	assert changed.len == 1
	assert changed[0].info.name == 'Edited'
	os.write_file(primary + '.vtk-app', original.encode())!
	os.rm(cache)!
	assert load(config, cache, path_list).programs.filter(it.bundled == '') == programs
}

fn test_desktop_configuration_bypasses_the_menu_cache() ! {
	directory := util.temp_dir(pattern: 'vtk-config-')!
	defer { os.rmdir_all(directory) or {} }
	executable := fixture_executable(directory, 'vtk-word')!
	config := os.join_path(directory, '.vtk-desktop.ini')
	cache := os.join_path(directory, '.vtk-menu.ini')
	os.write_file(config, '[programs]\n# Empty')!
	custom := load(config, cache, directory)
	assert custom.custom && custom.programs.len == 0
	assert !os.exists(cache)
	os.write_file(config, '[other]\nExample = 1')!
	$if vtk_shared_desktop ? {
		programs := load(config, cache, directory).programs
		assert programs.len == 1
		assert programs[0].command == [executable]
		assert programs[0].bundled == ''
		assert os.exists(cache)
		assert load(config, cache, '').programs.len == 0
	} $else {
		assert load(config, cache, directory).programs.all(it.bundled != '')
		assert !os.exists(cache)
		os.rm(config)!
		assert load(config, cache, directory).programs.all(it.bundled != '')
	}
}

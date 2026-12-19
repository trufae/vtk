module files

import io.util
import os
import vtk

fn test_files_uses_selected_icon_style_and_file_type_artwork() ! {
	root := util.temp_dir(pattern: 'vtk-files-icon-style-')!
	defer { os.rmdir_all(root) or {} }
	os.mkdir(os.join_path(root, 'folder'))!
	os.write_file(os.join_path(root, 'photo.png'), '')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 24})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	set_view(mut pane, .icons)
	app.redraw()
	assert pane.entry_grid().cell_h == vtk.icon_height + 1
	assert app.snapshot().contains('|______|') && app.snapshot().contains('| o    |')
	settings := os.join_path(root, 'vtk.ini')
	app.settings_file(settings)
	os.write_file(settings, '[vtk]\nicon_style = open\n')!
	app.settings_load()!
	app.redraw()
	assert app.snapshot().contains('|______|') && !app.snapshot().contains('| ,----/')
	os.write_file(settings, '[vtk]\nicon_style = compact\n')!
	app.settings_load()!
	app.redraw()
	assert pane.entry_grid().cell_h == compact_tile_height
	assert !app.snapshot().contains('| ,----/') && app.snapshot().contains('photo.png')
}

fn test_desktop_files_accept_ordinary_files_and_link_program_binaries() ! {
	$if !windows {
		root := util.temp_dir(pattern: 'vtk-files-desktop-')!
		defer { os.rmdir_all(root) or {} }
		source := os.join_path(root, 'source')
		os.mkdir(source)!
		binary := os.join_path(source, 'vtk-demo')
		os.write_file(binary, '')!
		os.chmod(binary, 0o700)!
		info := vtk.AppInfo{ name: 'Demo', icon: '@', icon_art: ' ______ \n| DEMO |\n|      |\n|______|' }
		os.write_file(binary + '.vtk-app', info.encode())!
		file := os.join_path(source, 'notes.txt')
		os.write_file(file, 'notes')!
		mut app := vtk.new_app()
		defer { app.fini() }
		app.keep_running_without_windows = true
		app.dispatch(vtk.Event{kind: .resize, width: 120, height: 40})
		mount_desktop(mut app, os.join_path(root, 'desktop'))!
		desktop := app.desktop_surface.directory
		mut pane := new_files_window(mut app, shared_for(mut app), source)
		pane.set_cursor(0, false)
		assert pane.perform(.copy_to_desktop, mut app)
		assert os.read_file(os.join_path(desktop, 'notes.txt'))! == 'notes'
		assert os.is_file(file)
		app.redraw()
		grid := pane.entry_grid()
		press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: grid.area.x + 3, y: grid.area.y + 1}
		app.dispatch(press)
		drag := vtk.Event{...press, x: 110, y: 3, motion: true}
		app.dispatch(drag)
		app.dispatch(vtk.Event{...drag, pressed: false, motion: false})
		link := os.join_path(desktop, 'vtk-demo')
		assert os.is_link(link) && os.real_path(link) == os.real_path(binary)
		assert app.close(mut pane.win)
		app.redraw()
		assert app.snapshot().contains('| DEMO |')
		assert app.snapshot().contains('notes.txt')
		app.run_command = fn [binary] (command []string, mut app vtk.App) bool {
			assert command == [os.real_path(binary)]
			app.clipboard_set('launched')
			return true
		}
		click := vtk.Event{kind: .mouse, button: .left, pressed: true, x: tile_width + 1, y: 1}
		app.dispatch(click)
		app.dispatch(vtk.Event{...click, pressed: false})
		app.dispatch(click)
		app.dispatch(vtk.Event{...click, pressed: false})
		assert app.clipboard_text() == 'launched'
	}
}

fn test_desktop_drag_moves_and_copies_into_files() ! {
	root := util.temp_dir(pattern: 'vtk-desktop-drag-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 130, height: 40})
	mount_desktop(mut app, os.join_path(root, 'desktop'))!
	desktop := app.desktop_surface.directory
	destination := os.join_path(root, 'destination')
	child := os.join_path(destination, 'child')
	os.mkdir_all(child)!
	copy_source := os.join_path(desktop, 'copy.txt')
	move_source := os.join_path(desktop, 'move.txt')
	os.write_file(copy_source, 'copy')!
	os.write_file(move_source, 'move')!
	if refresh := app.desktop_surface.refresh { refresh(mut app) }
	mut pane := new_files_window(mut app, shared_for(mut app), destination)
	app.move(mut pane.win, 32, 4)
	app.redraw()
	grid := pane.entry_grid()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: 2, y: 1}
	copy_drag := vtk.Event{...press, x: grid.area.x + 2, y: grid.area.y, motion: true, ctrl: true}

	app.dispatch(press)
	app.dispatch(copy_drag)
	app.step(0)
	assert app.snapshot().contains('Copy 1 item')
	app.dispatch(vtk.Event{kind: .focus_out})
	app.step(0)
	assert !app.snapshot().contains('Copy 1 item')
	app.dispatch(vtk.Event{kind: .focus_in})
	app.dispatch(vtk.Event{...copy_drag, pressed: false, motion: false})
	assert !os.exists(os.join_path(child, 'copy.txt'))

	app.dispatch(press)
	app.dispatch(copy_drag)
	app.dispatch(vtk.Event{...copy_drag, pressed: false, motion: false})
	assert os.read_file(os.join_path(child, 'copy.txt'))! == 'copy'
	assert os.is_file(copy_source)

	app.dispatch(vtk.Event{...press, x: tile_width + 2})
	move_drag := vtk.Event{...copy_drag, y: grid.area.y + 2, ctrl: false}
	app.dispatch(move_drag)
	app.dispatch(vtk.Event{...move_drag, pressed: false, motion: false})
	assert os.read_file(os.join_path(destination, 'move.txt'))! == 'move'
	assert !os.exists(move_source)
	assert pane.entries.any(it.name == 'move.txt')
	app.redraw()
	assert app.snapshot().split_into_lines()[4].contains('copy.txt')
	assert !app.snapshot().split_into_lines()[4].contains('move.txt')
}

fn test_desktop_folder_icon_tracks_and_reuses_its_files_window() ! {
	root := util.temp_dir(pattern: 'vtk-desktop-open-folder-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 130, height: 40})
	directory := os.join_path(root, 'desktop')
	project := os.join_path(directory, 'Project')
	os.mkdir_all(project)!
	mount_desktop(mut app, directory)!
	mut parent := new_files_window(mut app, shared_for(mut app), directory)
	set_view(mut parent, .icons)
	app.move(mut parent.win, 32, 4)
	app.redraw()
	assert !app.snapshot().contains('| ,----/')
	click := vtk.Event{kind: .mouse, button: .left, pressed: true, x: 2, y: 1}
	for _ in 0 .. 2 {
		app.dispatch(click)
		app.dispatch(vtk.Event{...click, pressed: false})
	}
	assert app.window_list().len == 2
	mut opened := pane_from(app.top_window() or { return error('missing Files window') }) or {
		return error('missing Files pane')
	}
	assert opened.path == os.real_path(project)
	app.move(mut opened.win, 46, 14)
	app.redraw()
	assert app.snapshot().split_into_lines()[2].contains('| ,----/')
	grid := parent.entry_grid()
	assert app.snapshot().split_into_lines()[grid.area.y + 2].contains('| ,----/')

	app.minimize(mut opened.win)
	for _ in 0 .. 2 {
		app.dispatch(click)
		app.dispatch(vtk.Event{...click, pressed: false})
	}
	assert app.window_list().len == 2
	assert app.top_window() == ?&vtk.Ctl(opened.win)
	pane_click := vtk.Event{...click, x: grid.area.x + 2, y: grid.area.y + 1}
	for _ in 0 .. 2 {
		app.dispatch(pane_click)
		app.dispatch(vtk.Event{...pane_click, pressed: false})
	}
	assert app.top_window() == ?&vtk.Ctl(opened.win)
	assert parent.path == os.real_path(directory)

	assert opened.navigate(root, true)
	app.redraw()
	assert !app.snapshot().contains('| ,----/')
	assert opened.navigate(project, true)
	assert app.close(mut opened.win)
	app.redraw()
	assert !app.snapshot().contains('| ,----/')
}

fn test_desktop_file_menu_follows_the_icon_and_closes_when_it_disappears() ! {
	directory := util.temp_dir(pattern: 'vtk-desktop-menu-')!
	defer { os.rmdir_all(directory) or {} }
	for name in ['a.txt', 'b.txt', 'c.txt', 'd.txt'] {
		os.write_file(os.join_path(directory, name), '')!
	}
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{ kind: .resize, width: 42, height: 24 })
	mount_desktop(mut app, directory)!
	area := app.desktop_area() or { panic('missing desktop') }
	old := icon_grid(app, area).tile(3)
	press := vtk.Event{ kind: .mouse, x: old.x + 1, y: old.y + 1, button: .right, pressed: true }
	app.dispatch(press)
	app.dispatch(vtk.Event{ kind: .resize, width: 84, height: 24 })
	app.redraw()
	new_area := app.desktop_area() or { panic('missing desktop') }
	moved := icon_grid(app, new_area).tile(3)
	assert moved.x > old.x && moved.y < old.y
	assert app.snapshot().split('\n')[moved.y + 3].contains('Copy path')
	app.dispatch(vtk.Event{ ...press, x: moved.x + 3, y: moved.y + 3, button: .left })
	assert os.file_name(app.clipboard_text()) == 'd.txt'
	app.dispatch(vtk.Event{ ...press, x: moved.x + 1, y: moved.y + 1 })
	app.redraw()
	assert app.snapshot().contains('Copy path')
	os.rm(os.join_path(directory, 'd.txt'))!
	mount_desktop(mut app, directory)!
	app.redraw()
	assert !app.snapshot().contains('Copy path')
}

fn test_file_context_targets_the_item_under_the_pointer() ! {
	root := util.temp_dir(pattern: 'vtk-files-context-')!
	defer { os.rmdir_all(root) or {} }
	os.write_file(os.join_path(root, 'a.txt'), '')!
	os.write_file(os.join_path(root, 'b.txt'), '')!
	mut app := vtk.new_app()
	defer { app.fini() }
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	pane.set_cursor(0, false)
	app.redraw()
	area := pane.entry_grid().area
	click := vtk.Event{kind: .mouse, button: .left, ctrl: true, pressed: true, x: area.x + 1, y: area.y + 1}
	app.dispatch(click)
	app.redraw()
	assert pane.cursor == 1 && pane.selected.len == 1 && app.snapshot().contains('Copy paths')
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert app.clipboard_text() == os.join_path(os.real_path(root), 'b.txt')
	app.dispatch(vtk.Event{...click, y: area.y, shift: true})
	assert pane.selected.len == 2
}

fn test_files_arrow_navigation_after_switching_windows() ! {
	root := util.temp_dir(pattern: 'vtk-files-arrow-')!
	defer { os.rmdir_all(root) or {} }
	for name in ['a.txt', 'b.txt'] { os.write_file(os.join_path(root, name), '')! }
	mut app := vtk.new_app()
	defer { app.fini() }
	pane := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	mut input := vtk.Input{}
	app.dispatch(input.feed('\x1b[B')[0])
	assert pane.cursor == 1
	app.dispatch(input.feed('\x1bOA')[0])
	assert pane.cursor == 0

	// Open a second Files window, switch back with F8, and keep browsing.
	for event in input.feed('\x0e\x1b[19~\x1b[B') { app.dispatch(event) }
	assert app.top_window() == ?&vtk.Ctl(pane.win)
	assert pane.cursor == 1
}

fn test_files_hjkl_navigation_in_each_view() ! {
	root := util.temp_dir(pattern: 'vtk-files-hjkl-')!
	defer { os.rmdir_all(root) or {} }
	child := os.join_path(root, 'folder')
	os.mkdir(child)!
	for i in 0 .. 12 { os.write_file(os.join_path(root, 'file-${i}.txt'), '')! }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	mut input := vtk.Input{}
	for view in [View.list, .columns] {
		set_view(mut pane, view)
		app.redraw()
		app.dispatch(input.feed('j')[0])
		assert pane.cursor == 1 && pane.entries[1].path in pane.selected
		app.dispatch(input.feed('k')[0])
		assert pane.cursor == 0
		app.dispatch(input.feed('l')[0])
		assert pane.path == os.real_path(child)
		app.dispatch(input.feed('h')[0])
		assert pane.path == os.real_path(root)
	}
	set_view(mut pane, .icons)
	app.redraw()
	cols := pane.entry_grid().cols
	assert cols > 1
	app.dispatch(input.feed('l')[0])
	assert pane.cursor == 1
	app.dispatch(input.feed('j')[0])
	assert pane.cursor == cols + 1
	app.dispatch(input.feed('h')[0])
	assert pane.cursor == cols
	app.dispatch(input.feed('k')[0])
	assert pane.cursor == 0

	app.dispatch(vtk.Event{key: `h`, ctrl: true})
	assert pane.show_hidden
	app.dispatch(vtk.Event{key: `l`, ctrl: true})
	mut field := pane.path_field
	assert field.has_focus()
	field.set_text('')
	for event in input.feed('hjkl') { app.dispatch(event) }
	assert field.text() == 'hjkl'
}

fn test_location_submits_with_enter_and_go_at_minimum_window_width() ! {
	root := util.temp_dir(pattern: 'vtk-files-location-')!
	defer { os.rmdir_all(root) or {} }
	child := os.join_path(root, 'folder with spaces')
	os.mkdir(child)!
	os.write_file(os.join_path(root, 'notes.txt'), '')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 40, height: 20})
	pane := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	mut field := pane.path_field
	app.dispatch(vtk.Event{key: int(`l`), ctrl: true})
	assert app.focused_ctl() == ?&vtk.Ctl(field)
	field.set_text('folder with spaces')
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert pane.path == os.real_path(child)
	assert app.focused_ctl() == ?&vtk.Ctl(pane.canvas)

	row := field.parent_ctl() or { return error('missing location row') }
	go_button := row.children().filter(it.text() == 'Go')[0]
	app.redraw()
	area := go_button.rect()
	assert area.y == field.rect().y && area.x >= field.rect().x + field.rect().w
	assert area.x + area.w <= pane.win.rect().x + pane.win.rect().w - 1
	click := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x, y: area.y}
	field.set_text('missing')
	app.dispatch(click)
	assert pane.path == os.real_path(child)
	assert field.text() == 'missing' && app.focused_ctl() == ?&vtk.Ctl(field)
	assert pane.status.text().contains('missing')
	app.dispatch(vtk.Event{...click, pressed: false})

	field.set_text(os.join_path('..', 'notes.txt'))
	app.dispatch(click)
	assert pane.path == os.real_path(root)
	assert os.join_path(os.real_path(root), 'notes.txt') in pane.selected
	assert app.focused_ctl() == ?&vtk.Ctl(pane.canvas)
	mut input := vtk.Input{}
	app.dispatch(input.feed('\x1b[1;5D')[0])
	assert pane.path == os.real_path(child)
	app.dispatch(input.feed('\x1b[1;5C')[0])
	assert pane.path == os.real_path(root)
}

fn test_files_menubar_dispatches_window_edit_view_and_help_actions() ! {
	root := util.temp_dir(pattern: 'vtk-files-menus-')!
	defer { os.rmdir_all(root) or {} }
	os.write_file(os.join_path(root, 'notes.txt'), '')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	first := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	assert first.win.children().filter(it.kind == .menu).map(it.text()) == ['File', 'Edit', 'View', 'Favorites', 'Help']
	app.dispatch(vtk.Event{key: int(vtk.Key.f10)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert app.window_list().len == 2
	second := pane_from(app.window_list().last()) or { return error('missing second Files pane') }
	assert second.path == first.path
	app.redraw()

	menus := second.win.children().filter(it.kind == .menu)
	edit := menus[1].rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: edit.x, y: edit.y})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert second.selected.len == 1 && first.selected.len == 0
	view := menus[2].rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: view.x, y: view.y})
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert second.view == .icons && first.view == .list

	help := menus[4].rect()
	app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: help.x, y: help.y})
	app.dispatch(vtk.Event{key: int(vtk.Key.down)})
	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Files About dialog') }
		assert dialog.text() == 'About Files'
		app.redraw()
		text := app.snapshot()
		assert text.contains('${app_info.name} version ${app_info.version}')
		assert text.contains(app_info.description)
		assert text.contains('VTK version ')
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	assert app.top_window() == ?&vtk.Ctl(second.win)
}

fn test_files_pane_uses_the_shared_wheel_step() ! {
	root := util.temp_dir(pattern: 'vtk-files-wheel-')!
	defer { os.rmdir_all(root) or {} }
	for i in 0 .. 40 { os.write_file(os.join_path(root, 'file-${i}.txt'), '')! }
	mut app := vtk.new_app()
	defer { app.fini() }
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	assert pane.view == .list && pane.canvas.top == 0
	area := pane.canvas.rect()
	x, y := area.x + 2, area.y + header_rows
	mut input := vtk.Input{}
	for event in input.feed('\x1b[<65;${x + 1};${y + 1}M'.repeat(4)) { app.dispatch(event) }
	assert pane.canvas.top == 1

	app.wheel_lines = 4
	app.dispatch(vtk.Event{kind: .mouse, button: .wheel_down, pressed: true, x: x, y: y})
	assert pane.canvas.top == 5
	app.dispatch(vtk.Event{kind: .mouse, button: .wheel_up, pressed: true, x: x, y: y})
	assert pane.canvas.top == 1
}

fn test_files_scrollbar_drag_preserves_selection() ! {
	root := util.temp_dir(pattern: 'vtk-files-scrollbar-')!
	defer { os.rmdir_all(root) or {} }
	for i in 0 .. 47 { os.write_file(os.join_path(root, 'file-${i}.txt'), '')! }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	for view in [View.icons, .list] {
		set_view(mut pane, view)
		pane.set_cursor(0, false)
		app.redraw()
		area := pane.canvas.rect()
		press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + area.w - 1,
			y: area.y + 1}
		assert pane_under(app, press.x, press.y) == none
		assert pane_under(app, press.x - 1, press.y) == ?&Pane(pane)
		app.dispatch(press)
		assert pane.canvas.top == 0 && !pane.canvas.has_mouse_capture()
		assert pane.selected.len == 1 && pane.entries[0].path in pane.selected
		motion := vtk.Event{...press, motion: true, x: area.x - 1, y: area.y + area.h}
		app.dispatch(motion)
		grid := pane.entry_grid()
		limit := grid.row_count(pane.entries.len) - grid.rows
		assert pane.canvas.top == limit
		assert pane.selected.len == 1 && pane.entries[0].path in pane.selected
		assert pane.marquee == none && !pane.shared.drag.active
		app.dispatch(vtk.Event{...motion, pressed: false, motion: false})
		app.dispatch(vtk.Event{...press, button: .wheel_up})
		assert pane.canvas.top == limit - 1
	}
}

fn test_files_icon_marquee_selects_only_painted_tiles() ! {
	root := util.temp_dir(pattern: 'vtk-files-icon-grid-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 23})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	pane.entries = []Entry{len: 80, init: Entry{path: 'item-${index}', size: 2}}
	set_view(mut pane, .icons)
	app.redraw()
	visible := pane.canvas.canvas_viewport()
	grid := pane.entry_grid()
	gutter_x, gutter_y := grid.area.x + grid.area.w, grid.area.y + grid.area.h
	assert visible.contains(gutter_x, gutter_y)

	for point in [vtk.Rect{gutter_x, visible.y, 1, 1}, vtk.Rect{visible.x, gutter_y, 1, 1}] {
		pane.set_cursor(0, false)
		press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: point.x, y: point.y}
		app.dispatch(press)
		assert pane.selected.len == 0
		app.dispatch(vtk.Event{...press, pressed: false})
	}

	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: gutter_x, y: visible.y}
	app.dispatch(press)
	motion := vtk.Event{...press, motion: true, x: visible.x, y: visible.y + visible.h + 3}
	app.dispatch(motion)
	assert pane.selected.len == grid.cols * grid.rows
	assert 'item-${pane.selected.len}' !in pane.selected
	assert pane.status.text().contains('${pane.selected.len} selected (${2 * pane.selected.len}B)')
	app.dispatch(vtk.Event{...motion, pressed: false, motion: false})
	assert pane.marquee == none
}

fn test_files_columns_hit_the_painted_width_and_skip_dividers() ! {
	root := util.temp_dir(pattern: 'vtk-files-column-grid-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	set_view(mut pane, .columns)
	pane.entries = [Entry{path: 'current'}]
	pane.cols = [Column{entries: [Entry{path: 'parent'}]}, Column{}, Column{}]
	app.redraw()
	area := pane.canvas.content_rect()
	_, width := pane.column_layout()
	assert area.w > width * pane.cols.len
	column, row := hit_entry(pane, area.x + area.w - 1, area.y + 1)
	assert column == 2 && row == 0
	_, divider := hit_entry(pane, area.x + width - 1, area.y + 1)
	assert divider == -1
}

fn test_files_drop_targets_follow_the_visible_workspace() ! {
	root := util.temp_dir(pattern: 'vtk-files-drop-desktop-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	app.set_desktop_count(2)
	first := new_files_window(mut app, shared_for(mut app), root)
	app.redraw()
	bounds := first.win.rect()
	assert app.switch_desktop(2)
	mut second := new_files_window(mut app, shared_for(mut app), root)
	app.move(mut second.win, bounds.x, bounds.y)
	assert app.switch_desktop(1)
	app.redraw()
	area := first.canvas.content_rect()
	x, y := area.x + 1, area.y + header_rows
	assert pane_under(app, x, y) == ?&Pane(first)
	mut front := app.window('Cover', bounds.w, bounds.h)
	app.move(mut front, bounds.x, bounds.y)
	app.redraw()
	assert pane_under(app, x, y) == none
}

fn test_files_drag_preview_clears_when_mouse_capture_ends() ! {
	root := util.temp_dir(pattern: 'vtk-files-drag-focus-')!
	defer { os.rmdir_all(root) or {} }
	mut app := vtk.new_app()
	defer { app.fini() }
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	pane.entries = [Entry{name: 'first', path: 'first'}, Entry{name: 'second', path: 'second'}]
	app.redraw()
	area := pane.canvas.content_rect()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + 1,
		y: area.y + header_rows}
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, x: 0, y: 0, motion: true})
	app.step(0)
	assert pane.canvas.has_mouse_capture()
	assert app.snapshot().contains('drop on a folder')

	app.dispatch(vtk.Event{kind: .focus_out})
	app.step(0)
	assert !pane.canvas.has_mouse_capture()
	assert !app.snapshot().contains('drop on a folder')
	app.dispatch(vtk.Event{kind: .focus_in})
	field := pane.path_field.content_rect()
	entry_press := vtk.Event{...press, x: field.x + 1, y: field.y}
	app.dispatch(entry_press)
	app.step(0)
	assert pane.path_field.has_mouse_capture()
	assert !app.snapshot().contains('drop on a folder')
	app.dispatch(vtk.Event{...entry_press, pressed: false})
	app.dispatch(vtk.Event{...press, y: press.y + 1})
	assert pane.selected.len == 1 && 'second' in pane.selected
	assert !pane.shared.drag.active
}

fn test_favorites_menu_saves_manages_and_updates_open_windows() ! {
	root := util.temp_dir(pattern: 'vtk-files-favorites-')!
	defer { os.rmdir_all(root) or {} }
	project := os.join_path(root, 'Project')
	os.mkdir(project)!
	config := os.join_path(root, '.vtk-files.ini')
	vtk.save_file_favorites(config, [vtk.FileFavorite{name: 'Parent', path: root}])!
	mut app := vtk.new_app()
	defer { app.fini() }
	mut shared := &Shared{app: app, favorites_path: config}
	first := new_files_window(mut app, shared, root)
	second := new_files_window(mut app, shared, project)
	first_menu := first.favorites_menu or { return error('missing first Favorites menu') }
	second_menu := second.favorites_menu or { return error('missing second Favorites menu') }

	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Add Current Folder dialog') }
		assert dialog.text() == 'Add Current Folder'
		app.dispatch(vtk.Event{kind: .key, key: int(vtk.Key.enter)})
	})
	mut add_current := second_menu.children()[0]
	add_current.fire()
	assert vtk.load_file_favorites(config)!.map(it.name) == ['Parent', 'Project']
	mut visit := first_menu.children().last()
	assert visit.text() == 'Project'
	visit.fire()
	assert first.path == second.path
	assert first.history == [os.real_path(root)]

	app.after(0, fn (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing Manage Favorites dialog') }
		assert dialog.text() == 'Manage Favorites'
		controls := dialog.children()[0].children()
		actions := controls.last().children()
		mut remove := actions.filter(it.text() == 'Remove')[0]
		remove.fire()
		mut name := controls[1].children()[1]
		assert name.replace_range(0, name.text().len, 'Work')
		mut save := actions.filter(it.text() == 'Save')[0]
		save.fire()
	})
	mut manage := second_menu.children()[1]
	manage.fire()
	assert vtk.load_file_favorites(config)! == [vtk.FileFavorite{name: 'Work', path: second.path}]
	for menu in [first_menu, second_menu] {
		assert menu.children().filter(it.kind == .menuitem).map(it.text()) == ['Add Current Folder...',
			'Manage Favorites...', 'Work']
	}
}

fn test_double_click_prompts_for_an_opener_and_loads_the_file_in_word() ! {
	directory := util.temp_dir(pattern: 'vtk-files-open-')!
	defer { os.rmdir_all(directory) or {} }
	os.write_file(os.join_path(directory, 'draft notes.md'), 'Content from the selected file')!
	mut app := vtk.new_app()
	app.settings_file(os.join_path(directory, 'settings.ini'))
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	pane := new_files_window(mut app, shared_for(mut app), directory)
	app.redraw()
	area := pane.canvas.rect()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + 2, y: area.y + header_rows}
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, pressed: false})
	app.after(0, fn (mut app vtk.App) {
		app.redraw()
		dialog := app.top_window() or { panic('missing Open With dialog') }
		assert dialog.text() == 'Open draft notes.md with'
		buttons := dialog.children()[0].children()
		assert buttons.map(it.text()) == ['Word', 'Slides', 'Sheets', 'Paint',
			'Open folder in Terminal', 'System launcher']
		button := buttons[0].rect()
		app.dispatch(vtk.Event{kind: .mouse, button: .left, pressed: true, x: button.x, y: button.y})
	})
	app.dispatch(press)
	assert app.window_list().len == 2
	app.redraw()
	assert app.snapshot().contains('Content from the selected file')
	assert (os.read_file(os.join_path(directory, 'settings.ini'))!).contains('draft notes.md')
}

fn test_double_click_opens_mp3_in_music() ! {
	directory := util.temp_dir(pattern: 'vtk-files-open-audio-')!
	defer { os.rmdir_all(directory) or {} }
	os.write_file(os.join_path(directory, 'A song.MP3'), '')!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), directory)
	app.redraw()
	area := pane.canvas.rect()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + 2, y: area.y + header_rows}
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, pressed: false})
	assert app.window_list().len == 1
	unexpected_dialog := app.after(0, fn (mut _ vtk.App) {
		panic('Opening an MP3 should bypass the Open With dialog')
	})
	app.dispatch(press)
	app.cancel_hook(unexpected_dialog)
	player := app.top_window() or { return error('missing Music window') }
	assert player.text() == 'VTK Music'
	assert app.close(mut pane.win)
	app.redraw()
	assert app.snapshot().contains('A song.MP3')
}

fn test_open_picture_from_files_and_refresh_on_rename_and_move() ! {
	directory := util.temp_dir(pattern: 'vtk-files-open-picture-')!
	defer { os.rmdir_all(directory) or {} }
	source := os.join_path(directory, 'source')
	dest := os.join_path(directory, 'dest')
	os.mkdir(source)!
	os.mkdir(dest)!
	os.cp(os.join_path(@VMODROOT, 'vtk.jpg'), os.join_path(source, 'photo.JPG'))!
	mut app := vtk.new_app()
	app.settings_file(os.join_path(directory, 'settings.ini'))
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	target := new_files_window(mut app, shared_for(mut app), dest)
	pane := new_files_window(mut app, shared_for(mut app), source)
	app.redraw()
	area := pane.canvas.rect()
	press := vtk.Event{kind: .mouse, button: .left, pressed: true, x: area.x + 2, y: area.y + header_rows}
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, pressed: false})
	app.dispatch(press)
	app.dispatch(vtk.Event{...press, pressed: false})
	viewer := app.top_window() or { return error('missing Pictures window') }
	assert viewer.text() == 'Pictures'
	app.after(0, fn (mut app vtk.App) {
		mut field := app.focused_ctl() or { panic('missing name field') }
		field.set_text('new name.jpg')
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	app.dispatch(vtk.Event{key: int(vtk.Key.f2)})
	assert pane.entries.map(it.name) == ['new name.jpg']
	app.after(0, fn [dest] (mut app vtk.App) {
		dialog := app.top_window() or { panic('missing folder picker') }
		assert dialog.text() == 'Choose folder'
		mut field := dialog.children()[0].children()[0].children()[1]
		field.set_text(dest)
		app.set_focus(field)
		app.dispatch(vtk.Event{key: int(vtk.Key.enter)})
	})
	app.dispatch(vtk.Event{key: `m`})
	assert pane.entries.len == 0
	assert target.entries.map(it.name) == ['new name.jpg']
}

fn test_decode_uri_preserves_utf8_and_literal_path_characters() {
	assert decode_uri('caf%C3%A9%20%E6%97%A5+%f0%9f%8c%9f.txt') == 'café 日+🌟.txt'
	assert decode_uri('café%20photo.jpg') == 'café photo.jpg'
	assert decode_uri('%25%00%+1%GG%2%') == '%%00%+1%GG%2%'
}

fn test_sort_keeps_folders_first_and_preserves_ties() {
	mut entries := [Entry{name: 'same'}, Entry{name: 'before'}, Entry{name: 'Zoo', dir: true},
		Entry{name: 'SAME'}, Entry{name: 'aardvark', dir: true}]
	sort_entries(mut entries, .name, false)
	assert entries.map(it.name) == ['aardvark', 'Zoo', 'before', 'same', 'SAME']
	sort_entries(mut entries, .name, true)
	assert entries.map(it.name) == ['Zoo', 'aardvark', 'same', 'SAME', 'before']
}

fn test_sort_reorders_cached_columns_and_preserves_selection() ! {
	root := util.temp_dir(pattern: 'vtk-files-sort-')!
	defer { os.rmdir_all(root) or {} }
	dir := os.join_path(root, 'target')
	os.mkdir(dir)!
	os.mkdir(os.join_path(root, 'other'))!
	for name in ['a.txt', 'b.txt'] {
		os.write_file(os.join_path(dir, name), '')!
	}
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), dir)
	pane.set_cursor(0, false)
	picked := pane.cursor_path
	set_view(mut pane, .columns)
	// The original path is unreadable and the parent listing has changed on disk.
	os.mv(dir, os.join_path(root, 'renamed'))!
	view_menu := pane.win.children().filter(it.kind == .menu && it.text() == 'View')[0]
	sort_menu := view_menu.children().filter(it.kind == .menu && it.text() == 'Sort by')[0]
	mut sort_by_name := sort_menu.children().filter(it.text() == 'Name')[0]
	sort_by_name.fire()
	last := pane.cols.len - 1
	parent := pane.cols[last - 1]
	assert parent.entries.map(it.name) == ['target', 'other']
	assert parent.cursor == 0
	assert pane.entries.map(it.name) == ['b.txt', 'a.txt']
	entry := entry_at(pane, last, 1) or { return error('missing selected entry in column view') }
	assert entry.path == picked
	assert pane.cursor == 1 && pane.anchor == 1 && picked in pane.selected
}

fn test_status_reports_capped_directory_scans() ! {
	root := util.temp_dir(pattern: 'vtk-files-limit-')!
	defer { os.rmdir_all(root) or {} }
	child := os.join_path(root, 'child')
	os.mkdir(child)!
	for i in 1 .. scan_limit {
		os.write_file(os.join_path(root, '${i}'), '')!
	}
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{kind: .resize, width: 100, height: 30})
	mut pane := new_files_window(mut app, shared_for(mut app), root)
	assert pane.entries.len == scan_limit
	assert !pane.status.text().contains('capped')
	os.write_file(os.join_path(root, 'extra'), '')!
	pane.refresh()
	assert pane.entries.len == scan_limit
	app.redraw()
	assert app.snapshot().contains('Scan capped at ${scan_limit} names')
	pane.navigate(child, false)
	assert !pane.status.text().contains('capped')
	set_view(mut pane, .columns)
	assert pane.status.text().contains('Column scan capped at ${scan_limit} names')
}

fn test_launch_opens_windows_that_share_drag_state() {
	mut app := vtk.new_app()
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 30 })
	launch(mut app)
	assert app.window_list().len == 1
	mut first := app.window_list().last()
	assert first.text().starts_with('Files - ')
	first.set_text('Renamed Files window')
	launch(mut app)
	assert app.window_list().len == 2
	mut second := app.window_list().last()
	first_pane := pane_from(first) or { panic('the Files window is not a pane') }
	second_pane := pane_from(second) or { panic('the second window is not a pane') }
	assert first_pane.shared == second_pane.shared
	// A similar title and state of a different type do not identify a Files window.
	mut other := app.window('Files - Other window', 20, 8)
	other.set_context(other)
	assert pane_from(other) == none
	if _ := pane_under(app, other.rect().x + 1, other.rect().y + 1) {
		assert false
	}
	app.close(mut second)
	app.close(mut first)
	app.fini()
}

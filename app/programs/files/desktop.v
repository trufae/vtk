module files

import math { max, min }
import os
import time
import vtk

@[heap]
struct DesktopFiles {
	directory string
mut:
	entries    []Entry
	selected   string
	last_click i64
	top        int
	stamp      ?DirectoryStamp
	watch      int
}

// mount_desktop makes a real directory available as Files icons behind windows.
pub fn mount_desktop(mut app vtk.App, directory string) ! {
	os.mkdir_all(directory)!
	path := os.real_path(directory)
	if path == app.desktop_surface.directory {
		if refresh := app.desktop_surface.refresh { refresh(mut app) }
		return
	}
	mut desktop := &DesktopFiles{ directory: path }
	app.desktop_surface = vtk.DesktopSurface{
		directory: path
		paint:     fn [mut desktop] (mut app vtk.App, mut screen vtk.Screen, area vtk.Rect) {
			desktop.paint(mut screen, app, area)
		}
		mouse:     fn [mut desktop] (event vtk.Event, mut app vtk.App) bool {
			return desktop.mouse(event, mut app)
		}
		refresh:   fn [mut desktop] (mut app vtk.App) {
			desktop.refresh(mut app)
		}
	}
	desktop.refresh(mut app)
	desktop.watch = app.every(1000, fn [mut desktop] (mut app vtk.App) {
		if app.desktop_surface.directory != desktop.directory {
			app.cancel_hook(desktop.watch)
			return
		}
		if desktop_stamp(desktop.directory) != desktop.stamp { desktop.refresh(mut app) }
	})
}

struct DirectoryStamp {
	modified i64
	changed  i64
}

fn desktop_stamp(path string) ?DirectoryStamp {
	stat := os.stat(path) or { return none }
	return DirectoryStamp{stat.mtime, stat.ctime}
}

fn (mut d DesktopFiles) refresh(mut app vtk.App) {
	d.stamp = desktop_stamp(d.directory)
	d.entries, _ = read_entries(d.directory, false) or { []Entry{}, false }
	sort_entries(mut d.entries, .name, false)
	if !d.entries.any(it.path == d.selected) {
		d.selected = ''
		d.last_click = 0
	}
	app.invalidate()
}

fn (d &DesktopFiles) scroll_limit(grid EntryGrid) int {
	return max(0, grid.row_count(d.entries.len) - grid.rows)
}

fn (d &DesktopFiles) visible_icons(grid EntryGrid) []Entry {
	start := min(d.entries.len, min(d.top, d.scroll_limit(grid)) * grid.cols)
	return d.entries[start..min(d.entries.len, start + grid.rows * grid.cols)]
}

fn (d &DesktopFiles) icon_rect(app &vtk.App, path string) ?vtk.Rect {
	if app.desktop_surface.directory != d.directory { return none }
	area := app.desktop_area() or { return none }
	grid := icon_grid(app, area)
	for slot, entry in d.visible_icons(grid) {
		if entry.path == path { return grid.tile(slot) }
	}
	return none
}

fn (d &DesktopFiles) paint(mut screen vtk.Screen, app &vtk.App, area vtk.Rect) {
	grid := icon_grid(app, area)
	theme := app.theme
	for slot, entry in d.visible_icons(grid) {
		selected := entry.path == d.selected
		fg := if selected { theme.sel_fg } else { theme.bar_fg }
		bg := if selected { theme.sel_bg } else { theme.bar_bg }
		paint_tile(mut screen, app, grid.tile(slot), entry, fg, bg, 0, false, selected, true)
	}
}

fn (d &DesktopFiles) open(entry Entry, mut app vtk.App) {
	if entry.dir {
		if os.is_dir(entry.path) {
			new_files_window(mut app, shared_for(mut app), entry.path)
		} else {
			app.notify('Folder not found: ${entry.name}', 3000)
		}
	} else {
		open_with(mut app, none, entry)
	}
}

fn (mut d DesktopFiles) mouse(e vtk.Event, mut app vtk.App) bool {
	area := app.desktop_area() or { return false }
	if !e.pressed || e.motion || !area.contains(e.x, e.y) { return false }
	grid := icon_grid(app, area)
	d.top = min(d.top, d.scroll_limit(grid))
	if e.button in [.wheel_up, .wheel_down] {
		d.top = vtk.clamp(d.top + app.wheel_delta(e), 0, d.scroll_limit(grid))
		app.invalidate()
		return true
	}
	index := if grid.area.contains(e.x, e.y) {
		(d.top + (e.y - grid.area.y) / grid.cell_h) * grid.cols + (e.x - grid.area.x) / grid.cell_w
	} else {
		-1
	}
	entry := if index >= 0 && index < d.entries.len { ?Entry(d.entries[index]) } else { none }
	if e.is_context_click() {
		d.context_menu(e, entry, mut app)
		return true
	}
	if e.button != .left { return false }
	if item := entry {
		now := time.ticks()
		if d.selected == item.path && d.last_click != 0 && now - d.last_click < 400 {
			d.last_click = 0
			d.open(item, mut app)
		} else {
			d.selected = item.path
			d.last_click = now
		}
	} else {
		d.selected = ''
		d.last_click = 0
	}
	app.invalidate()
	return true
}

fn (mut d DesktopFiles) context_menu(e vtk.Event, entry ?Entry, mut app vtk.App) {
	mut menu := vtk.context_menu()
	d.last_click = 0
	if item := entry {
		d.selected = item.path
		menu.menu_item('Open', fn [d, item] (mut _ vtk.Ctl, mut app vtk.App) {
			d.open(item, mut app)
		})
		menu.menu_item('Copy path', fn [item] (mut _ vtk.Ctl, mut app vtk.App) {
			app.clipboard_set(item.path)
		})
		menu.menu_separator()
	} else {
		d.selected = ''
	}
	directory := d.directory
	menu.menu_item('Open Desktop Folder', fn [directory] (mut _ vtk.Ctl, mut app vtk.App) {
		mut pane := new_files_window(mut app, shared_for(mut app), directory)
		set_view(mut pane, .icons)
	})
	menu.menu_item('Paste files', fn [directory] (mut _ vtk.Ctl, mut app vtk.App) {
		paths := paste_paths(app.clipboard_text())
		if paths.len == 0 {
			app.notify('The clipboard has no file paths', 2500)
			return
		}
		transfer(mut app, shared_for(mut app), paths, directory, true)
	})
	menu.menu_item('Add program link...', fn [directory] (mut _ vtk.Ctl, mut app vtk.App) {
		path := app.file_pick_for(none, os.dir(os.executable())) or { return }
		if !is_program(path) {
			app.notify('Choose an executable file', 3000)
			return
		}
		transfer(mut app, shared_for(mut app), [path], directory, true)
	})
	menu.menu_item('Refresh', fn [mut d] (mut _ vtk.Ctl, mut app vtk.App) { d.refresh(mut app) })
	if item := entry {
		path := item.path
		app.open_menu(menu, e.x, e.y, anchor: fn [d, path] (app &vtk.App) ?vtk.Rect {
			return d.icon_rect(app, path)
		})
	} else {
		app.open_menu(menu, e.x, e.y)
	}
}

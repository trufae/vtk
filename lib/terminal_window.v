module vtk

import os

pub const terminal_info = AppInfo{
	...bundled_app_info
	name:        'Terminal'
	icon:        '>'
	icon_art:    ' ______ \n| >_   |\n|      |\n|______|'
	description: 'Run commands in terminal windows'
	category:    'utilities'
}

@[heap]
struct TerminalWindow {
	strip   &Ctl
	options TerminalOptions
mut:
	next_tab int = 1
	focus_order u64
	exit_title bool
	scrollbar bool = true
}

enum TerminalAction {
	new_window
	new_tab
	close_window
	close_tab
	previous_tab
	next_tab
	split_columns
	split_rows
	close_pane
	previous_pane
	next_pane
	about
}

pub fn (mut app App) terminal_window(options TerminalOptions) !&Ctl {
	// Resolve once so every session opens in the same starting directory.
	if options.directory.contains('\x00') { return error('terminal directory contains NUL') }
	startup := TerminalOptions{ ...options, directory: os.abs_path(if options.directory == '' { '.' } else { options.directory }) }
	mut pane := terminal(72, 18, startup)!
	mut w := app.window(options.title, 77, 24, application_id: 'vtk.terminal')
	mut strip := tabs()
	strip.reorderable = true
	strip.focusable = false
	strip.tab_headers_only = true
	strip.changed = terminal_tab_changed
	w.add(mut strip)
	mut workspace := &TerminalWindow{ strip: strip, options: startup, scrollbar: startup.scrollback > 0 }
	w.terminal_workspace = workspace
	mut file := w.add_menu('File')
	file.terminal_menu_item('New Window', .new_window, shortcut: 'Ctrl+N')
	file.terminal_menu_item('New Tab', .new_tab, shortcut: 'Ctrl+T')
	file.terminal_menu_item('Previous Tab', .previous_tab, shortcut: 'Ctrl+PgUp')
	file.terminal_menu_item('Next Tab', .next_tab, shortcut: 'Ctrl+PgDn')
	file.menu_separator()
	file.terminal_menu_item('Close Tab', .close_tab, shortcut: 'Alt+W')
	file.terminal_menu_item('Close Window', .close_window)
	mut panes := w.add_menu('Panes')
	panes.terminal_menu_item('Split Side by Side', .split_columns, shortcut: 'Alt+V')
	panes.terminal_menu_item('Split Stacked', .split_rows, shortcut: 'Alt+H')
	panes.menu_separator()
	panes.terminal_menu_item('Previous Pane', .previous_pane, shortcut: 'Alt+Left')
	panes.terminal_menu_item('Next Pane', .next_pane, shortcut: 'Alt+Right')
	panes.terminal_menu_item('Close Pane', .close_pane, shortcut: 'Ctrl+Q')
	mut view := w.add_menu('View')
	view.menu_item('Hide Scrollbar', fn (mut item Ctl, mut _ App) {
		mut window := item.owner_window() or { return }
		mut workspace := window.terminal_workspace or { return }
		workspace.scrollbar = !workspace.scrollbar
		set_terminal_scrollbar(mut window, workspace.scrollbar)
		item.set_text(if workspace.scrollbar { 'Hide Scrollbar' } else { 'Show Scrollbar' })
	})
	view.menu_item('Hide Bottom Border', fn (mut item Ctl, mut _ App) {
		mut window := item.owner_window() or { return }
		window.hide_bottom_border = !window.hide_bottom_border
		window.layout(window.rect())
		item.set_text(if window.hide_bottom_border { 'Show Bottom Border' } else { 'Hide Bottom Border' })
	})
	mut help := w.add_menu('Help')
	help.terminal_menu_item('About', .about)
	workspace.add_terminal_tab(mut w, mut pane)
	w.measure()
	w.layout(w.rect())
	app.set_focus(pane)
	return w
}

fn (mut menu Ctl) terminal_menu_item(title string, action TerminalAction, options MenuItemOptions) {
	menu.menu_item(title, fn [action] (mut item Ctl, mut app App) {
		mut w := item.owner_window() or { return }
		app.terminal_action(mut w, action)
	}, options)
}

fn (mut workspace TerminalWindow) add_terminal_tab(mut w Ctl, mut pane Ctl) {
	mut strip := workspace.strip
	strip.add_tab('Shell ${workspace.next_tab}', mut pane)
	workspace.next_tab++
	if mut term := pane.term {
		term.standalone_window = w
		apply_terminal_scrollbar(mut pane, workspace.scrollbar)
	}
	strip.select_tab(strip.kids.len - 1)
}

// apply_terminal_scrollbar reserves or frees the bar's column on a pane.
fn apply_terminal_scrollbar(mut pane Ctl, show bool) {
	if _ := pane.term {
		pane.scrollbar = show
	}
}

// set_terminal_scrollbar toggles the scrollbar in every pane of the window,
// hidden tabs included, and resizes the PTY grids to the freed columns.
fn set_terminal_scrollbar(mut w Ctl, show bool) {
	mut panes := []&Ctl{}
	all_terminal_panes(&w, mut panes)
	for mut pane in panes { apply_terminal_scrollbar(mut pane, show) }
	w.layout(w.rect())
}

fn (c &Ctl) terminal_page(strip &Ctl) ?&Ctl {
	mut node := &Ctl(c)
	for {
		owner := node.parent or { return none }
		if owner == strip { return node }
		node = owner
	}
}

fn (c &Ctl) preferred_terminal() ?&Ctl {
	if c.hidden || c.closed || c.minimized || c.disabled { return none }
	if c.term != none { return c }
	mut best := ?&Ctl(none)
	mut order := u64(0)
	for child in c.kids {
		if pane := child.preferred_terminal() {
			term := pane.term or { continue }
			if best == none || term.focus_order > order {
				best, order = pane, term.focus_order
			}
		}
	}
	return best
}

fn terminal_tab_changed(mut strip Ctl, mut app App) {
	if strip.value >= 0 && strip.value < strip.kids.len {
		if pane := strip.kids[strip.value].preferred_terminal() { app.set_focus(pane) }
	}
}

fn (mut app App) terminal_window_key(mut w Ctl, e Event) bool {
	if w.terminal_workspace == none || w.disabled || app.blocker(w) != none { return false }
	action := if e.ctrl && !e.shift && !e.alt {
		match lower_key(e.key) {
			`n` { TerminalAction.new_window }
			`t` { TerminalAction.new_tab }
			`q` { TerminalAction.close_pane }
			int(Key.page_up) { TerminalAction.previous_tab }
			int(Key.page_down) { TerminalAction.next_tab }
			else { return false }
		}
	} else if e.alt && !e.ctrl && !e.shift {
		match lower_key(e.key) {
			`w` { TerminalAction.close_tab }
			`v` { TerminalAction.split_columns }
			`h` { TerminalAction.split_rows }
			int(Key.left) { TerminalAction.previous_pane }
			int(Key.right) { TerminalAction.next_pane }
			else { return false }
		}
	} else {
		return false
	}
	app.terminal_action(mut w, action)
	return true
}

// all_terminal_panes collects panes from every tab, hidden ones included.
fn all_terminal_panes(c &Ctl, mut panes []&Ctl) {
	if c.term != none { panes << c }
	for child in c.kids { all_terminal_panes(child, mut panes) }
}

fn terminal_panes(c &Ctl, mut panes []&Ctl) {
	if c.hidden || c.closed || c.disabled { return }
	if c.term != none { panes << c }
	for child in c.kids { terminal_panes(child, mut panes) }
}

fn (mut app App) terminal_action(mut w Ctl, action TerminalAction) {
	mut workspace := w.terminal_workspace or { return }
	mut strip := workspace.strip
	if !same_ctl(strip.parent, &w) { return }
	if action == .new_window {
		app.terminal_window(workspace.options) or {
			app.notify(err.msg(), 3000)
			return
		}
		return
	}
	if action == .close_window {
		app.close(mut w)
		return
	}
	if action == .about {
		app.about_app_for(w, terminal_info)
		return
	}
	if action == .new_tab {
		mut pane := terminal(72, 18, workspace.options) or {
			app.notify(err.msg(), 3000)
			return
		}
		workspace.add_terminal_tab(mut w, mut pane)
		workspace.clear_exit_title(mut w)
		strip.fire()
		return
	}
	if strip.value < 0 || strip.value >= strip.kids.len { return }
	if action in [.next_tab, .previous_tab] {
		step := if action == .next_tab { 1 } else { -1 }
		strip.set_value((strip.value + step + strip.kids.len) % strip.kids.len)
		return
	}
	mut page := strip.kids[strip.value]
	if action == .close_tab {
		app.close_terminal_tab(mut w, mut strip, mut page)
		return
	}
	mut panes := []&Ctl{}
	terminal_panes(page, mut panes)
	if panes.len == 0 { return }
	index := clamp(panes.index(app.focus or { panes[0] }), 0, panes.len - 1)
	mut pane := panes[index]
	match action {
		.close_pane { app.close_terminal_pane(mut w, mut pane) }
		.split_columns, .split_rows {
			mut parent := pane.parent or { return }
			mut next := terminal(72, 18, workspace.options) or {
				app.notify(err.msg(), 3000)
				return
			}
			mut divider := split(action == .split_rows, 500)
			divider.resizable = true
			if !parent.replace(mut pane, mut divider) {
				app.destroy_ctl(mut next)
				return
			}
			divider.add(mut pane)
			divider.add(mut next)
			if mut term := pane.term {
				if !term.exited { term.standalone_window = w }
			}
			if mut term := next.term {
				term.standalone_window = w
				apply_terminal_scrollbar(mut next, workspace.scrollbar)
			}
			workspace.clear_exit_title(mut w)
			strip.layout(strip.rect())
			app.set_focus(next)
		}
		.previous_pane, .next_pane {
			step := if action == .next_pane { 1 } else { -1 }
			app.set_focus(panes[(index + step + panes.len) % panes.len])
		}
		else {}
	}
}

fn (mut workspace TerminalWindow) clear_exit_title(mut w Ctl) {
	if workspace.exit_title {
		w.set_text(w.text().trim_string_left('[exited] '))
		workspace.exit_title = false
	}
}

fn (mut app App) mark_terminal_exit(mut w Ctl, c &Ctl) {
	mut workspace := w.terminal_workspace or { return }
	mut page := c.terminal_page(workspace.strip) or { return }
	if !same_ctl(c.parent, page) { return }
	if workspace.strip.kids.len == 1 {
		w.set_text('[exited] ${w.text()}')
		workspace.exit_title = true
	} else if workspace.options.keep_open {
		page.set_text('[exited] ${page.text()}')
	}
}

fn (mut app App) close_terminal_tab(mut w Ctl, mut strip Ctl, mut page Ctl) {
	if strip.kids.len == 1 {
		app.close(mut w)
		return
	}
	selected := strip.kids[strip.value]
	at := strip.kids.index(&page)
	app.destroy_ctl(mut page)
	if w.closed || !same_ctl(strip.parent, &w) || strip.kids.len == 0 { return }
	selected_index := strip.kids.index(selected)
	strip.select_tab(if selected_index < 0 { at } else { selected_index })
	if selected_index < 0 && same_ctl(app.top_window(), &w) {
		if pane := strip.kids[strip.value].preferred_terminal() { app.set_focus(pane) }
	}
}

fn (mut app App) close_terminal_pane(mut w Ctl, mut pane Ctl) {
	workspace := w.terminal_workspace or { return }
	mut strip := workspace.strip
	mut page := pane.terminal_page(strip) or { return }
	mut parent := pane.parent or { return }
	if parent == page {
		app.close_terminal_tab(mut w, mut strip, mut page)
		return
	}
	if parent.kind != .split || parent.kids.len != 2 { return }
	mut outer := parent.parent or { return }
	mut sibling := parent.kids[1 - parent.kids.index(&pane)]
	focused := app.focus
	if !outer.replace(mut parent, mut sibling) { return }
	if mut term := sibling.term {
		if !term.exited { term.standalone_window = w }
	}
	app.destroy_ctl(mut parent)
	strip.layout(strip.rect())
	if same_ctl(app.top_window(), &w) {
		if focus := focused {
			if same_ctl(focus.owner_window(), &w) && focus.visible() {
				app.set_focus(focus)
				return
			}
		}
		if next := sibling.preferred_terminal() { app.set_focus(next) }
	}
}

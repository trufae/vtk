module gemini

import net.urllib
import os
import vtk
import vtk.app.programs.common

pub const app_info = vtk.AppInfo{
	...vtk.bundled_app_info
	name:        'Gemini'
	description: 'Browse Gemini capsules'
	category:    'utilities'
}

const home = '# Gemini\n\nEnter a Gemini address above, or follow a link.\n\n=> gemini://geminiprotocol.net/ Project Gemini\n'

enum Action {
	back
	forward
	reload
	go
	new_tab
	close_tab
	manage_ca
}

@[heap]
struct Tab {
mut:
	page    &vtk.Ctl
	view    &vtk.Ctl
	links   []string
	history []string
	index   int
	pending int
	prompt  ?string
}

@[heap]
struct Browser {
mut:
	window  &vtk.Ctl
	address &vtk.Ctl
	tabs    &vtk.Ctl
	pages   []&Tab
	ca_file string
}

struct LoadResult {
	response Response
	problem  string
}

pub fn run_args(args []string) {
	if common.forward_launch('gemini', args) { return }
	mut app := vtk.new_app()
	defer { app.fini() }
	common.run(mut app, fn [args] (mut app vtk.App) { launch(mut app, args) })
}

pub fn launch(mut app vtk.App, addresses []string) {
	mut browser := &Browser{
		window:  app.window('Gemini', 82, 27, application_id: 'vtk.gemini')
		address: vtk.entry('', max_url)
		tabs:    vtk.tabs()
		ca_file: os.getenv('VTK_GEMINI_CA')
	}
	mut body := vtk.box(true)
	mut bar := vtk.toolbar()
	browser.add_button(mut bar, '<', .back)
	browser.add_button(mut bar, '>', .forward)
	browser.add_button(mut bar, 'Reload', .reload)
	browser.address.submit = fn [mut browser] (mut _ vtk.Ctl, mut app vtk.App) {
		browser.act(mut app, .go)
	}
	bar.add(mut browser.address)
	browser.add_button(mut bar, 'Go', .go)
	browser.add_button(mut bar, '+', .new_tab)
	browser.add_button(mut bar, 'x', .close_tab)
	browser.add_button(mut bar, 'CA', .manage_ca)
	browser.tabs.changed = fn [mut browser] (mut _ vtk.Ctl, mut app vtk.App) {
		browser.select_page(mut app)
	}
	browser.tabs.set_tab_style(.button)
	browser.tabs.focusable = false
	body.add(mut bar)
	body.add(mut browser.tabs)
	browser.window.add(mut body)
	browser.window.keyfn = fn [mut browser] (mut _ vtk.Ctl, event vtk.Event, mut app vtk.App) bool {
		if event.ctrl && !event.alt && !event.shift {
			match event.key {
				`l` { app.set_focus(browser.address) }
				`t` { browser.act(mut app, .new_tab) }
				else { return false }
			}
		} else if event.alt && !event.ctrl && !event.shift && event.key == `w` {
			browser.act(mut app, .close_tab)
		} else if event.key == int(vtk.Key.f5) && !event.ctrl && !event.alt && !event.shift {
			browser.act(mut app, .reload)
		} else {
			return false
		}
		return true
	}
	for address in addresses {
		browser.new_tab(mut app)
		browser.address.set_text(address)
		browser.act(mut app, .go)
	}
	if addresses.len == 0 { browser.new_tab(mut app) }
}

fn (mut b Browser) add_button(mut bar vtk.Ctl, title string, action Action) {
	mut button := vtk.toolbutton(title)
	button.changed = fn [mut b, action] (mut _ vtk.Ctl, mut app vtk.App) { b.act(mut app, action) }
	bar.add(mut button)
}

fn (mut b Browser) new_tab(mut app vtk.App) {
	mut view := vtk.markdown('')
	view.set_markdown_mode(.read)
	view.set_wrap_mode(.word)
	view.set_padding(vtk.Insets{left: 1})
	view.md.hide_status = true
	view.md.task_interactive = false
	view.md.scrollbar_gap = 1
	view.scrollbar = true
	page := b.tabs.add_tab('New Tab', mut view)
	mut tab := &Tab{ page: page, view: view, history: [''] }
	tab.render(home)
	view.md.linkfn = fn [mut b, mut tab] (mut _ vtk.Ctl, target string, mut app vtk.App) {
		b.follow(mut app, mut tab, target)
	}
	view.destroy = fn [mut tab] (mut _ vtk.Ctl, mut app vtk.App) { tab.cancel(mut app) }
	b.pages << tab
	b.tabs.set_value(b.pages.len - 1)
	app.set_focus(b.address)
}

fn (mut b Browser) select_page(mut app vtk.App) {
	tab := b.pages[b.tabs.get_value()]
	b.address.set_text(tab.history[tab.index])
	app.set_focus(tab.view)
}

fn (mut b Browser) act(mut app vtk.App, action Action) {
	index := b.tabs.get_value()
	mut tab := b.pages[index]
	match action {
		.new_tab { b.new_tab(mut app) }
		.manage_ca { b.manage_ca(mut app) }
		.close_tab {
			if b.pages.len == 1 {
				app.close(mut b.window)
				return
			}
			app.destroy_ctl(mut tab.page)
			b.pages.delete(index)
			b.tabs.set_value(index)
			b.select_page(mut app)
		}
		.go {
			address := b.address.text().trim_space()
			if address == '' { return }
			b.navigate(mut app, mut tab, if address.contains('://') {
				address
			} else {
				'gemini://${address}'
			})
		}
		.back, .forward, .reload {
			next := tab.index + match action {
				.back { -1 }
				.forward { 1 }
				else { 0 }
			}
			if next < 0 || next >= tab.history.len { return }
			tab.index = next
			b.load(mut app, mut tab, tab.history[next])
		}
	}
}

fn (mut b Browser) follow(mut app vtk.App, mut tab Tab, target string) {
	if prompt := tab.prompt {
		query := app.prompt_for(b.window, 'Gemini input', prompt, '') or { return }
		mut url := urllib.parse(tab.history[tab.index]) or { return }
		url.raw_query = urllib.query_escape(query).replace('+', '%20')
		url.force_query = true
		b.navigate(mut app, mut tab, url.str())
		return
	}
	index := target.int()
	if index < 0 || index >= tab.links.len || target != index.str() { return }
	address := resolve_address(tab.history[tab.index], tab.links[index]) or {
		app.notify(err.msg(), 3500)
		return
	}
	b.navigate(mut app, mut tab, address)
}

fn (mut b Browser) navigate(mut app vtk.App, mut tab Tab, address string) {
	url := parse_address(address) or {
		app.notify(err.msg(), 3500)
		return
	}
	if tab.history[tab.index] != url.str() {
		tab.history.trim(tab.index + 1)
		tab.history << url.str()
		tab.index++
	}
	b.load(mut app, mut tab, url.str())
}

fn (mut tab Tab) cancel(mut app vtk.App) {
	if tab.pending == 0 { return }
	app.cancel_hook(tab.pending)
	tab.pending = 0
}

fn (mut tab Tab) render(source string) {
	page, links := gemini2markdown(source)
	tab.prompt = none
	tab.links = links
	tab.view.set_text(page)
}

fn (mut b Browser) load(mut app vtk.App, mut tab Tab, address string) {
	tab.cancel(mut app)
	if b.pages[b.tabs.get_value()] == &tab { b.select_page(mut app) }
	if address == '' {
		tab.page.set_text('New Tab')
		tab.render(home)
		return
	}
	url := urllib.parse(address) or { return }
	tab.page.set_text(url.hostname())
	tab.render('Loading…')
	ready := chan LoadResult{cap: 1}
	spawn load_page(address, b.ca_file, ready)
	tab.pending = app.every(50, fn [mut b, mut tab, ready] (mut app vtk.App) {
		select {
			result := <-ready {
				tab.cancel(mut app)
				if !b.window.is_closed() { b.show_result(mut tab, result) }
			}
			else {
			}
		}
	})
}

fn load_page(address string, ca_file string, ready chan LoadResult) {
	pins_file := if ca_file == '' {
		certificate_store_path() or {
			ready <- LoadResult{ problem: err.msg() }
			return
		}
	} else {
		''
	}
	response := fetch(address, ca_file, pins_file) or {
		ready <- LoadResult{ problem: err.msg() }
		return
	}
	ready <- LoadResult{ response: response }
}

fn (mut b Browser) show_result(mut tab Tab, result LoadResult) {
	if result.problem != '' {
		tab.view.set_text('# Could not load page\n\n' + markdown_text(result.problem))
		return
	}
	response := result.response
	previous := tab.history[tab.index]
	tab.history[tab.index] = response.address
	url := urllib.parse(response.address) or { return }
	tab.page.set_text(url.hostname())
	if b.pages[b.tabs.get_value()] == &tab && previous != response.address && b.address.text() == previous {
		b.address.set_text(response.address)
	}
	if response.status / 10 == 2 {
		mime := response.meta.all_before(';').trim_space().to_lower()
		if mime == 'text/gemini' {
			tab.render(response.body)
		} else if mime.starts_with('text/') {
			tab.view.set_text(markdown_text(clean_text(response.body)))
		} else {
			tab.view.set_text('Unsupported content type: ' + markdown_text(response.meta))
		}
	} else if response.status / 10 == 1 && response.status != 11 {
		tab.prompt = response.meta
		tab.view.set_text(markdown_text(response.meta) + '\n\n[Enter response](0)')
	} else if response.status == 11 {
		tab.view.set_text('This capsule requires sensitive input.')
	} else {
		tab.view.set_text('Gemini ${response.status}: ${markdown_text(response.meta)}')
	}
}

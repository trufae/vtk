module gemini

import os
import io.util
import vtk

fn test_gemtext_renders_links_and_keeps_preformatted_content_literal() {
	input := '#Capsule\r\n=>\tposts/a(b).gmi   A [title](example)\r\n=> ./index.gmi\r\n* a bullet\r\n> a quote\r\n```alt text\r\n=> not-a-link\r\n  ```\r\n```\r\n[plain](not-a-link)\r\n'
	markdown, links := gemini2markdown(input)
	assert links == ['posts/a(b).gmi', './index.gmi']
	assert markdown.starts_with('# Capsule\n[A [title] (example)](0)\n[./index.gmi](1)\n')
	assert markdown.contains('- a bullet\n> a quote\n````text\n=> not-a-link\n  ```\n````\n')
	assert markdown.ends_with('\\[plain](not\\-a\\-link)\n')
}

fn test_gemini_request_and_response_validation() ! {
	assert parse_address('gemini://example.org#fragment')!.str() == 'gemini://example.org/'
	assert parse_address(resolve_address('gemini://example.org/a/b', '../c?q=%2B')!)!.str() == 'gemini://example.org/c?q=%2B'
	for invalid in ['https://example.org/', 'gemini://me@example.org/', 'gemini://example.org:0/',
		'gemini://example.org/\r\n', 'gemini://example.org:65536/',
		'gemini://example.org/${'a'.repeat(max_url)}'] {
		if _ := parse_address(invalid) {
			assert false, invalid
		}
	}
	status, mime := parse_header('20 text/gemini; lang=en\r\n')!
	assert status == 20 && mime == 'text/gemini; lang=en'
	error_status, message := parse_header('51\r\n')!
	assert error_status == 51 && message == ''
	for invalid in ['20 text/gemini\n', '72 invalid\r\n', '20invalid\r\n',
		'20 ${'x'.repeat(max_header)}\r\n'] {
		if _, _ := parse_header(invalid) {
			assert false, invalid
		}
	}
}

fn test_first_visit_persists_a_pin_and_detects_changes_until_it_expires() ! {
	directory := util.temp_dir(pattern: 'vtk-gemini-pins-')!
	defer { os.rmdir_all(directory) or {} }
	path := os.join_path(directory, 'certificates.json')
	origin := capsule_origin(parse_address('gemini://Example.org:1965/subdir')!)
	assert origin == 'example.org:1965'
	assert origin == capsule_origin(parse_address('gemini://example.org/')!)
	first := CertificatePin{'a'.repeat(64), 100}
	second := CertificatePin{'b'.repeat(64), 200}
	remember_certificate(path, origin, first, 20)!
	remember_certificate(path, origin, first, 80)!
	if _ := remember_certificate(path, origin, second, 90) {
		assert false, 'a changed certificate was accepted before expiry'
	}
	remember_certificate(path, 'example.org:1958', second, 90)!
	pins := read_certificates(path)!
	assert pins[origin] == first
	assert pins['example.org:1958'] == second
	remember_certificate(path, origin, second, 101)!
	assert read_certificates(path)![origin] == second
	forget_certificate(path, origin)!
	assert origin !in read_certificates(path)!
	assert read_certificates(path)!['example.org:1958'] == second
}

fn test_browser_starts_with_one_tab_and_keyboard_can_open_and_close_tabs() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	launch(mut app, [])
	app.redraw()
	window := app.top_window() or { panic('expected the Gemini window') }
	body := window.children()[0].children()
	strip := body[1]
	address := body[0].children()[3]
	assert strip.children().len == 1 && address.has_focus()
	assert app.snapshot().contains('Project Gemini')
	mut page := strip.children()[0].children()[0]
	area := page.content_rect()
	page.set_text('${'a'.repeat(area.w - 5)} boundaryword')
	app.redraw()
	assert app.snapshot().split_into_lines()[area.y + 1].contains('boundaryword')
	page.set_text('x'.repeat(area.w))
	app.redraw()
	line := app.snapshot().split_into_lines()[area.y].runes()
	assert line[area.x - 1] == ` ` && line[area.x] == `x`
	assert line[area.x + area.w - 3..area.x + area.w] == [`x`, ` `, `█`]
	app.dispatch(vtk.Event{ key: `t`, ctrl: true })
	assert strip.children().len == 2 && strip.get_value() == 1
	app.dispatch(vtk.Event{ key: `1`, ctrl: true })
	assert strip.get_value() == 0
	app.dispatch(vtk.Event{ key: `l`, ctrl: true })
	assert address.has_focus()
	app.dispatch(vtk.Event{ key: `w`, alt: true })
	assert strip.children().len == 1 && strip.get_value() == 0
	assert !window.is_closed()
}

fn test_ca_button_opens_a_modal_and_rejects_an_invalid_bundle() ! {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.rendering = vtk.RenderOptions{ backend: .memory }
	app.init()!
	app.dispatch(vtk.Event{ kind: .resize, width: 100, height: 32 })
	launch(mut app, [])
	window := app.top_window() or { panic('expected the Gemini window') }
	mut ca := window.children()[0].children()[0].children().last()
	assert ca.text() == 'CA'
	app.after(0, fn [window] (mut app vtk.App) {
		dialog := app.top_window() or { panic('expected the CA dialog') }
		assert dialog.text() == 'Certificate Authorities'
		assert dialog.is_modal() && dialog.get_modal_owner() == ?&vtk.Ctl(window)
		body := dialog.children()[0].children()
		mut path := body[1].children()[0]
		mut automatic := body[4].children()[0]
		mut cancel := body[4].children()[1]
		mut apply := body[4].children()[2]
		path.set_text(os.temp_dir())
		apply.fire()
		assert !dialog.is_closed()
		assert body[2].text() == 'Select a certificate or CA bundle file.'
		automatic.fire()
		assert path.text() == '' && body[2].text() == ''
		cancel.fire()
	})
	ca.fire()
	assert app.top_window() == ?&vtk.Ctl(window)
}

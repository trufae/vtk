module fedi

import io.util
import json2
import os
import vtk
import time

fn test_timeline() ! {
	items := json2.decode[[]Status]('[{"id":"20","account":{"acct":"alice"},"poll":null,"reblog":{"id":"10","account":{"acct":"bob"},"content":"<p>First &amp; second<br />Third</p>","reblog":null,"media_attachments":[{"preview_url":"https://example.net/photo.png","description":null}],"poll":{"options":[{"title":"Yes","votes_count":null}]}}}]')!
	post := items[0].reblog or { panic('missing boost') }
	assert post.id == '10'
	assert plain(post.content) == 'First & second\nThird'
	assert post.poll.options[0].title == 'Yes'
	assert wrap('one two 界界界', 4) == ['one', 'two', '界界', '界']
}

fn test_draft() ! {
	d := Draft{ status: 'hello', visibility: 'public', quoted_status_id: '13' }
	s := json2.encode(d)
	assert s.contains('"quoted_status_id":"13"')
	assert !s.contains('in_reply_to_id')
	assert !s.contains('media_ids')
	assert !s.contains('poll')
}

fn click_text(mut app vtk.App, text string, button vtk.MouseButton) {
	app.redraw()
	for y, row in app.snapshot().split('\n') {
		if row.contains(text) {
			x := vtk.text_width(row.all_before(text))
			click(mut app, x, y, button)
			return
		}
	}
	panic('Missing ' + text + '\n' + app.snapshot())
}

fn click(mut app vtk.App, x int, y int, button vtk.MouseButton) {
	e := vtk.Event{ kind: .mouse, x: x, y: y, button: button, pressed: true }
	app.dispatch(e)
	app.dispatch(vtk.Event{ ...e, pressed: false })
	app.redraw()
}

fn test_welcome() {
	mut app := vtk.new_app()
	defer { app.fini() }
	app.dispatch(vtk.Event{ kind: .resize, width: 90, height: 28 })
	mut c := new_client(mut app)
	c.navigate(0, 0, mut app)
	app.redraw()

	assert app.snapshot().contains('Add account')
	click_text(mut app, 'File', .left)
	assert app.snapshot().contains('Close')
	assert app.snapshot().contains('Ctrl+N')
}

fn test_drop_and_cache() ! {
	dir := util.temp_dir(pattern: 'vtk-fedi-')!
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'a b.png')
	save(path, 'first')!
	save(path, 'next')!
	assert os.read_file(path)! == 'next'
	assert dropped('file://' + path.replace(' ', '%20')) == [path]
	assert dropped('ordinary paste\n' + path) == []
}

fn wait_text(mut app vtk.App, text string) ! {
	deadline := time.ticks() + 3500
	for time.ticks() < deadline {
		app.step(25)
		app.redraw()
		if app.snapshot().contains(text) { return }
	}
	return error('Missing ${text}\n' + app.snapshot())
}

fn test_account_and_composer() ! {
	$if windows {
		return
	}
	root := util.temp_dir(pattern: 'vtk-fedi-ui-')!
	mut old := map[string]string{}
	for key in ['HOME', 'PATH', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME'] {
		old[key] = os.getenv(key)
		os.setenv(key, if key == 'PATH' { root + ':' + old[key] } else { root }, true)
	}
	defer {
		for k, v in old { os.setenv(k, v, true) }
		os.rmdir_all(root) or {}
	}
	script := os.join_path(root, 'curl')
	os.write_file(script, '#!/bin/sh
for arg do
 if [ "\$previous" = "--data-binary" ]; then cat "\${arg#@}" > "\$HOME/body"; fi
 previous="\$arg"
done
case "\$arg" in
 */accounts/verify_credentials) printf %s \'{"acct":"me"}200\' ;;
 */timelines/public?local=true) printf %s \'[{"id":"19","content":"<p>Local timeline</p>"}]200\' ;;
 */timelines/home?max_id=15) printf %s \'[{"id":"12","content":"<p>Older entry</p>"}]200\' ;;
 */timelines/home) printf %s \'[{"id":"15","account":{"acct":"alice"},"content":"<p>Hello timeline</p>","visibility":"public","reblog":null}]200\' ;;
 */api/v2/instance) printf %s \'{"api_versions":{"mastodon":7}}200\' ;;
 */api/v2/media) printf %s \'{"id":"45","url":"https://one.example/image.jpg"}200\' ;;
 */statuses/15/reblog) printf %s \'{"id":"90","reblog":{"id":"15","reblogged":true}}200\' ;;
 */statuses/15/favourite) printf %s \'{"id":"15","account":{"acct":"alice"},"favourited":true,"favourites_count":1}200\' ;;
 */statuses) printf %s \'{"id":"16"}200\' ;;
 *) exit 1 ;;
esac
')!
	os.chmod(script, 0o700)!
	mut app := vtk.new_app()
	defer { app.fini() }
	app.rendering = vtk.RenderOptions{ backend: .memory }
	app.init()!
	app.dispatch(vtk.Event{ kind: .resize, width: 90, height: 28 })
	mut c := new_client(mut app)
	c.navigate(0, 0, mut app)
	for host in ['one.example', 'two.example'] {
		app.after(0, fn [host] (mut app vtk.App) {
			d := app.top_window() or { panic('login') }
			mut fields := d.children()[0].children()
			mut server := fields[1]
			mut token := fields[3]
			server.set_text(host)
			token.set_text('sample-access-token')
			app.redraw()
			assert !app.snapshot().contains('sample-access-token')
			click_text(mut app, 'Connect', .left)
		})
		c.action('Add account', mut app)
		wait_text(mut app, 'me@' + host)!
		wait_text(mut app, 'Hello timeline')!
	}
	assert c.accounts.len == 2
	app.dispatch(vtk.Event{ key: `2`, ctrl: true })
	wait_text(mut app, 'Local timeline')!
	app.dispatch(vtk.Event{ key: `1`, ctrl: true })
	wait_text(mut app, 'Hello timeline')!
	mut input := vtk.Input{}
	for focus in [c.feed, c.side.children()[1], c.tools.children()[0]] {
		app.set_focus(focus)
		app.after(0, fn (mut app vtk.App) {
			assert (app.top_window() or { panic('composer') }).text() == 'New post'
			assert (app.focused_ctl() or { panic('editor') }).kind == .multiline
			app.dispatch(vtk.Event{ key: int(vtk.Key.escape) })
		})
		for event in input.feed('\x0e') { app.dispatch(event) }
		app.step(1)
		assert app.top_window() == ?&vtk.Ctl(c.window)
	}
	app.dispatch(vtk.Event{ key: int(vtk.Key.escape) })
	assert c.feed.has_focus()
	app.after(0, fn (mut app vtk.App) {
		assert (app.top_window() or { panic('composer') }).text() == 'New post'
		app.dispatch(vtk.Event{ key: `l` })
		app.dispatch(vtk.Event{ key: int(vtk.Key.enter) })
		app.dispatch(vtk.Event{ key: `b` })
		assert (app.focused_ctl() or { panic('editor') }).text() == 'l\nb'
		app.dispatch(vtk.Event{ key: int(vtk.Key.enter), ctrl: true })
	})
	app.after(4000, fn (mut app vtk.App) {
		if w := app.top_window() {
			assert w.text() != 'New post'
		}
	})
	app.dispatch(vtk.Event{ key: `n`, ctrl: true })
	assert os.read_file(os.join_path(root, 'body'))!.contains('"status":"l\\nb"')
	wait_text(mut app, 'Hello timeline')!
	c.action('Older posts', mut app)
	wait_text(mut app, 'Older entry')!
	app.dispatch(vtk.Event{ key: `r`, ctrl: true })
	wait_text(mut app, 'Hello timeline')!

	assert load_accounts()! == c.accounts
	click_text(mut app, '☆', .left)
	wait_text(mut app, 'Liked')!
	assert app.snapshot().contains('★')
	assert c.cards[0].post.favourited
	click_text(mut app, 'Boost 0', .left)
	wait_text(mut app, 'Boosted')!
	assert c.cards[0].post.reblogged
	photo := os.join_path(@VMODROOT, 'vtk.jpg')
	app.after(0, fn [photo] (mut app vtk.App) {
		assert (app.top_window() or { panic('composer') }).text() == 'Reply'
		app.redraw()

		app.dispatch(vtk.Event{ kind: .paste, text: 'hello world' })
		app.dispatch(vtk.Event{ kind: .paste, text: photo })
		app.redraw()
		assert app.snapshot().contains('1 attached')
		click_text(mut app, 'Publish', .left)
	})
	app.after(4500, fn (mut app vtk.App) {
		mut w := app.top_window() or { return }
		if w.text() == 'Reply' { app.close(mut w) }
	})
	click_text(mut app, 'Reply 0', .left)
	raw := os.read_file(os.join_path(root, 'body'))!
	assert raw.contains('"in_reply_to_id":"15"')
	assert raw.contains('@alice hello world')
	assert raw.contains('"media_ids":["45"]')
	c.accounts[0].publish(Draft{
		status:           'Which?'
		visibility:       'public'
		quoted_status_id: '15'
		poll:             NewPoll{[
			'A',
			'B',
		], 3600}
	}, [])!
	body := os.read_file(os.join_path(root, 'body'))!
	assert body.contains('"expires_in":3600')
	assert body.contains('"options":["A","B"]')
	assert body.contains('"quoted_status_id":"15"')
	wait_text(mut app, '1 post')!
	c.navigate(0, 0, mut app)
	assert c.cards.len == 1
	wait_text(mut app, 'me@one.example')!
	wait_text(mut app, '1 post')!
	os.write_file(script, '#!/bin/sh\nexit 7\n')!
	c.navigate(0, 0, mut app)
	assert c.cards.len == 1
	wait_text(mut app, 'Offline')!
	url := 'https://one.example/photo.jpg'
	save(c.accounts[0].image_path(url), os.read_file(photo)!)!
	c.display([Status{
		id:                '20'
		account:           Author{ acct: 'alice', avatar_static: url }
		content:           'Cached photo'
		media_attachments: [
			Media{ preview_url: url, description: 'First image' },
			Media{ preview_url: url, url: 'https://one.example/original.jpg', description: 'Second image' },
		]
	}])
	app.redraw()
	deadline := time.ticks() + 3000
	for url !in c.images && time.ticks() < deadline { app.step(30) }
	assert c.images[url].image != none
	app.redraw()
	assert app.snapshot().contains('Cached photo')
	area := c.feed.canvas_viewport()
	click(mut app, area.x + area.w - 6, area.y + 6, .left)
	gallery := app.top_window() or { panic('viewer') }
	assert gallery.is_fullscreen()
	wait_text(mut app, 'Showing saved preview')!
	assert app.snapshot().contains('Second image')
	app.dispatch(vtk.Event{ key: int(vtk.Key.left) })
	wait_text(mut app, '1 / 2')!
	assert app.snapshot().contains('First image')
	app.dispatch(vtk.Event{ key: int(vtk.Key.escape) })
	assert gallery.is_closed()
	assert app.top_window() == ?&vtk.Ctl(c.window)
	click(mut app, area.x + 3, area.y + 2, .left)
	wait_text(mut app, '1 / 1')!
	click_text(mut app, 'Close (Esc)', .left)
	assert app.top_window() == ?&vtk.Ctl(c.window)
	c.display([Status{ id: '31', content: 'First post' },
		Status{ id: '32', content: 'Second post', url: 'https://one.example/32', favourited: true }])
	app.redraw()
	app.dispatch(vtk.Event{ key: int(vtk.Key.end) })
	assert c.selected == 1
	app.dispatch(vtk.Event{ key: `l`, ctrl: true })
	assert app.clipboard_text() == 'https://one.example/32'
	app.dispatch(vtk.Event{ key: int(vtk.Key.home) })
	assert c.selected == 0
	app.clipboard_set('')
	click_text(mut app, 'Second post', .right)
	assert c.selected == 1
	assert app.snapshot().contains('Unlike')
	click_text(mut app, 'Copy link', .left)
	assert app.clipboard_text() == 'https://one.example/32'
	click_text(mut app, 'More…', .left)
	assert c.selected == 0
	assert app.snapshot().contains('Copy text')
	click_text(mut app, 'Copy text', .left)
	assert app.clipboard_text() == 'First post'
	c.display([Status{ id: '33', content: 'Hidden message', spoiler_text: 'Content warning' }])
	click_text(mut app, 'Content warning', .left)
	assert app.snapshot().contains('Hidden message')
	click_text(mut app, 'More…', .left)
	click_text(mut app, 'Hide', .left)
	assert !app.snapshot().contains('Hidden message')
	app.dispatch(vtk.Event{ key: `s` })
	app.redraw()
	assert app.snapshot().contains('Hidden message')
	app.dispatch(vtk.Event{ key: `c`, ctrl: true })
	assert app.clipboard_text() == 'Hidden message'
	app.dispatch(vtk.Event{ key: `m` })
	app.redraw()
	assert app.snapshot().contains('Copy text')
	app.dispatch(vtk.Event{ key: int(vtk.Key.escape) })
	app.dispatch(vtk.Event{ key: `q`, ctrl: true })
	assert c.window.is_closed()
}

module fedi

import vtk

@[heap]
struct Gallery {
	account Account
	items   []Media
mut:
	window &vtk.Ctl
	canvas &vtk.Ctl
	status &vtk.Ctl
	index  int
	timer  int
	image  ?vtk.RasterImage
}

fn (mut c Client) view_pictures(index int, mut app vtk.App) {
	card := c.cards[c.selected]
	if !card.shown {
		c.status.set_text('Click the warning to reveal this post first')
		return
	}
	if card.post.media_attachments.len == 0 {
		c.status.set_text('This post has no pictures')
		return
	}
	open_gallery(c.accounts[c.active], card.post.media_attachments, index, mut app)
}

fn open_gallery(account Account, items []Media, index int, mut app vtk.App) {
	mut g := &Gallery{
		account: account
		items:   items
		window:  app.window('Post pictures', 80, 26, application_id: 'vtk.fedi')
		canvas:  vtk.canvas(40, 12, none)
		status:  vtk.statusbar('')
	}
	g.canvas.expand = true
	g.canvas.focusable = true
	g.canvas.paint = fn [g] (mut view vtk.Ctl, mut screen vtk.Screen) {
		area := view.content_rect()
		screen.fill(area, ` `, vtk.white, vtk.black)
		if image := g.image { screen.draw_image(area, &image, mode: .mosaic, bg: vtk.black) }
	}
	mut body := vtk.box(true)
	mut bar := vtk.toolbar()
	for label in ['Close (Esc)', 'Previous', 'Next'] {
		if g.items.len == 1 && label != 'Close (Esc)' { continue }
		mut button := vtk.toolbutton(label)
		button.changed = fn [mut g, label] (mut _ vtk.Ctl, mut app vtk.App) {
			if label == 'Close (Esc)' {
				app.close(mut g.window)
				return
			}
			g.show(g.index + if label == 'Next' { 1 } else { -1 }, mut app)
		}
		bar.add(mut button)
	}
	body.add(mut bar)
	body.add(mut g.canvas)
	body.add(mut g.status)
	g.window.add(mut body)
	g.window.keyfn = fn [mut g] (mut _ vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		match e.key {
			int(vtk.Key.escape), `q` { app.close(mut g.window) }
			int(vtk.Key.left) { g.show(g.index - 1, mut app) }
			int(vtk.Key.right) { g.show(g.index + 1, mut app) }
			else { return false }
		}
		return true
	}
	cleanup := fn [mut g] (mut _ vtk.Ctl, mut app vtk.App) {
		g.cancel(mut app)
		g.image = none
	}
	g.window.on_closed = cleanup
	g.window.destroy = cleanup
	app.set_fullscreen(mut g.window, true)
	app.set_focus(g.canvas)
	g.show(index, mut app)
}

fn (mut g Gallery) cancel(mut app vtk.App) {
	if g.timer != 0 { app.cancel_hook(g.timer) }
	g.timer = 0
}

fn (mut g Gallery) show(index int, mut app vtk.App) {
	g.cancel(mut app)
	g.index = (index + g.items.len) % g.items.len
	m := g.items[g.index]
	caption := '${g.index + 1} / ${g.items.len}   ' + m.description
	g.status.set_text('Loading picture…   ' + caption)
	g.image = none
	g.canvas.invalidate_paint()
	ready := chan Preview{cap: 2}
	a := g.account
	spawn fn [ready, a, m] () {
		if m.preview_url != '' && m.preview_url != m.url {
			path := a.image_path(m.preview_url)
			if image := vtk.load_image(path, max_dimension: 384, low_memory: true) {
				ready <- Preview{ image: image, interim: true }
			}
		}
		url := if m.url != '' { m.url } else { m.preview_url }
		image := load_picture(a.image_path(url), url, 2048) or {
			ready <- Preview{}
			return
		}
		ready <- Preview{ image: image }
	}()
	g.timer = app.every(25, fn [mut g, ready, caption] (mut app vtk.App) {
		select {
			result := <-ready {
				if !result.interim { g.cancel(mut app) }
				if image := result.image {
					g.image = image
					if !result.interim { g.status.set_text(caption) }
				} else {
					g.status.set_text(if g.image != none {
						'Showing saved preview · ' + caption
					} else {
						'Picture unavailable · ' + caption
					})
				}
				g.canvas.invalidate_paint()
			}
			else {
			}
		}
	})
}

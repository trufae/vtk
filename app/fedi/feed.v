module fedi

import encoding.html
import math { max, min }
import os
import vtk

struct Card {
	boost string
	text  string
mut:
	post   Status
	shown  bool
	lines  []string
	links  []PostLink
	start  int
	height int
}

fn plain(content string) string {
	mut bytes := []u8{cap: content.len}
	mut tag := false
	for i, b in content {
		if b == `<` {
			tag = true
			if content[i..].starts_with('<br') || content[i..].starts_with('</p>') { bytes << `\n` }
		} else if b == `>` {
			tag = false
		} else if !tag {
			bytes << b
		}
	}
	return html.unescape(bytes.bytestr()).trim_space()
}

fn wrap(text string, width int) []string {
	mut lines := []string{}
	for paragraph in text.split('\n') {
		mut line := ''
		mut used := 0
		for word in paragraph.fields() {
			n := vtk.text_width(word)
			if used > 0 && used + 1 + n > width {
				lines << line
				line = ''
				used = 0
			}
			if used > 0 {
				line += ' '
				used++
			}
			if n <= width {
				line += word
				used += n
				continue
			}
			for cluster in word.graphemes() {
				w := vtk.text_width(cluster)
				if used + w > width {
					lines << line
					line = ''
					used = 0
				}
				line += cluster
				used += w
			}
		}
		lines << line
	}
	return lines
}

fn (mut c Client) display(items []Status) {
	mut cards := []Card{cap: items.len}
	for item in items {
		post := item.reblog or { &item }
		mut text := plain(post.content)
		for choice in post.poll.options { text += '\n○ ${choice.title}   ${choice.votes_count}' }
		cards << Card{
			post:  *post
			text:  text
			boost: if item.reblog != none { ' · boosted by @' + item.account.acct } else { '' }
			shown: !post.sensitive && post.spoiler_text == ''
		}
	}
	c.last_id = if items.len > 0 { items.last().id } else { '' }
	c.cards = cards
	c.width = 0
	c.selected = 0
	c.sync_tools()
	c.feed.top = 0
	c.feed.invalidate()
}

fn (mut c Client) layout(width int) {
	if c.width == width { return }
	c.width = width
	mut row := 0
	for mut card in c.cards {
		card.start = row
		card.layout_links(width)
		warning := if card.post.spoiler_text != '' {
			card.post.spoiler_text
		} else {
			'Sensitive media'
		}
		card.lines = wrap(if card.shown { card.text } else { warning + ' · Reveal' }, max(2, width - 12))
		card.height = 5 + card.lines.len + if card.shown && card.post.media_attachments.len > 0 {
			9
		} else {
			0
		}
		row += card.height
	}
	c.feed.row_count = row
	c.feed.top = min(c.feed.top, max(0, row - c.feed.content_rect().h))
}

struct PostLink {
	command string
	label   string
	column  int
	width   int
}

fn (card &Card) warned() bool {
	return card.post.sensitive || card.post.spoiler_text != ''
}

fn (mut card Card) layout_links(width int) {
	p := card.post
	star := if p.favourited { '★' } else { '☆' }
	mut column := if width >= 56 { 10 } else { 1 }
	card.links = []
	for command in ['Reply', 'Boost', 'Like', 'Quote', 'More'] {
		if !card.offers(command) || (command == 'Quote' && width < 50) { continue }
		label := match command {
			'Reply' { '↩ Reply ${p.replies_count}' }
			'Boost' { card.caption(command) + ' ${p.reblogs_count}' }
			'Like' { '${star} ${p.favourites_count}' }
			'More' { 'More…' }
			else { command }
		}
		size := vtk.text_width(label)
		card.links << PostLink{command, label, column, size}
		column += size + 2
	}
}

fn avatar_rect(r vtk.Rect) vtk.Rect {
	return vtk.Rect{r.x + 2, r.y + 1, 6, 3}
}

fn (card &Card) picture_rect(r vtk.Rect, index int) vtk.Rect {
	w := max(1, (r.w - 11) / card.post.media_attachments.len)
	return vtk.Rect{r.x + 10 + index * w, r.y + 2 + card.lines.len, w - 1, 9}
}

fn (card &Card) bounds(area vtk.Rect, top int) vtk.Rect {
	return vtk.Rect{area.x, area.y + card.start - top, area.w, card.height - 1}
}

fn (mut c Client) select_card(index int) {
	if c.selected == index { return }
	c.selected = index
	c.sync_tools()
	c.feed.invalidate_paint()
}

fn (mut c Client) select_at(e vtk.Event, mut app vtk.App) ?vtk.Rect {
	area := c.feed.canvas_viewport()
	if !area.contains(e.x, e.y) { return none }
	for i, card in c.cards {
		r := card.bounds(area, c.feed.top)
		if !r.contains(e.x, e.y) { continue }
		c.select_card(i)
		app.set_focus(c.feed)
		return r
	}
	return none
}

fn (mut c Client) click_post(e vtk.Event, mut app vtk.App) bool {
	r := c.select_at(e, mut app) or { return false }
	card := c.cards[c.selected]
	if e.y == r.y + r.h - 1 {
		for link in card.links {
			if e.x >= r.x + link.column && e.x < r.x + link.column + link.width {
				if link.command == 'More' {
					menu := c.post_menu()
					app.open_menu(menu, e.x, e.y)
				} else {
					c.action(link.command, mut app)
				}
				break
			}
		}
	} else if avatar_rect(r).contains(e.x, e.y) && card.post.account.avatar_static != '' {
		c.action('View avatar', mut app)
	} else if !card.shown && e.y >= r.y + 2 {
		c.action('Reveal', mut app)
	} else if card.shown {
		for i, _ in card.post.media_attachments {
			if card.picture_rect(r, i).contains(e.x, e.y) {
				c.view_pictures(i, mut app)
				break
			}
		}
	}
	return true
}

fn (mut c Client) setup_feed(mut app vtk.App) {
	c.feed.expand = true
	c.feed.scrollbar = true
	c.feed.focusable = true
	c.feed.canvas_rows = fn (v &vtk.Ctl) (int, int) { return v.row_count, v.content_rect().h }
	c.feed.paint = fn [mut c, mut app] (mut view vtk.Ctl, mut screen vtk.Screen) {
		area := view.canvas_viewport()
		c.layout(area.w)
		bg := vtk.color_rgb(19, 23, 34)
		screen.fill(area, ` `, vtk.white, bg)
		if c.cards.len > 0 {
			current := c.cards[c.selected]
			if current.start + current.height - 1 <= view.top || current.start >= view.top + area.h {
				for i, card in c.cards {
					if card.start + card.height - 1 > view.top {
						c.select_card(i)
						break
					}
				}
			}
		}
		if c.cards.len == 0 {
			x, y := area.x + 3, area.y + 2
			if c.accounts.len == 0 {
				screen.text(x, y, 'Your Mastodon timeline', vtk.bright_white, bg, vtk.bold)
				screen.text(x, y + 2, 'Choose Add account to sign in.', vtk.cyan, bg, 0)
				screen.text(x, y + 4, 'Use a read + write token from', vtk.white, bg, 0)
				screen.text(x, y + 5, 'Preferences → Development on your server.', vtk.white, bg, 0)
			} else {
				message := if c.timer != 0 {
					'Loading posts…'
				} else if c.status.text().starts_with('Offline') {
					'No saved posts here. Refresh when online.'
				} else {
					'No posts here yet'
				}
				screen.text(x, y, message, vtk.white, bg, 0)
			}
			return
		}
		for i, card in c.cards {
			y := area.y + card.start - view.top
			if y >= area.y + area.h { break }
			if y + card.height <= area.y { continue }
			c.draw_card(card, card.bounds(area, view.top), i == c.selected, mut screen, mut app)
		}
	}
	c.feed.mousefn = fn [mut c] (mut _ vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		if !e.pressed || e.motion || e.button != .left { return false }
		return c.click_post(e, mut app)
	}
	c.feed.keyfn = fn [mut c] (mut v vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
		if e.kind != .key || e.alt || e.shift { return false }
		for command, binding in post_keys {
			if !binding.matches(e) { continue }
			if e.key_action != .press { return true }
			if c.cards.len == 0 {
				c.status.set_text('Select a post first')
				return true
			}
			if !c.cards[c.selected].offers(command) {
				c.status.set_text(command + ' is unavailable for this post')
				return true
			}
			c.action(command, mut app)
			return true
		}
		if e.ctrl { return false }
		match e.key {
			`n` {
				if e.key_action == .press { c.action('New post', mut app) }
			}
			`r` {
				if e.key_action == .press { c.action('Refresh', mut app) }
			}
			`m` {
				if c.cards.len == 0 { return false }
				area := v.canvas_viewport()
				card := c.cards[c.selected]
				menu := c.post_menu()
				app.open_menu(menu, area.x + 1, area.y + max(0, card.start - v.top))
			}
			int(vtk.Key.page_up), int(vtk.Key.page_down) {
				height := v.canvas_viewport().h
				rows := max(1, height - 1)
				v.scroll_rows(if e.key == int(vtk.Key.page_down) { rows } else { -rows }, v.row_count, height)
			}
			int(vtk.Key.home), int(vtk.Key.end) {
				if c.cards.len == 0 { return false }
				last := e.key == int(vtk.Key.end)
				c.select_card(if last { c.cards.len - 1 } else { 0 })
				v.top = if last { max(0, v.row_count - v.canvas_viewport().h) } else { 0 }
				v.invalidate_paint()
			}
			int(vtk.Key.up), int(vtk.Key.down), `j`, `k` {
				if c.cards.len == 0 { return false }
				delta := if e.key in [int(vtk.Key.down), `j`] { 1 } else { -1 }
				c.select_card(vtk.clamp(c.selected + delta, 0, c.cards.len - 1))
				v.top = min(c.cards[c.selected].start, max(0, v.row_count - v.content_rect().h))
				v.invalidate_paint()
			}
			else { return false }
		}
		return true
	}
}

fn (mut c Client) draw_card(card Card, r vtk.Rect, selected bool, mut s vtk.Screen, mut app vtk.App) {
	bg := if selected { vtk.color_rgb(39, 53, 81) } else { vtk.color_rgb(29, 35, 49) }
	accent := vtk.color_rgb(120, 210, 239)
	dim := vtk.color_rgb(165, 180, 205)
	old := s.set_clip(r)
	defer { s.restore_clip(old) }
	s.fill(r, ` `, vtk.white, bg)
	if selected { s.fill(vtk.Rect{r.x, r.y, 1, r.h}, `▌`, accent, bg) }
	p := card.post
	x := r.x + 10
	c.picture(p.account.avatar_static, avatar_rect(r), bg, '@', mut s, mut app)
	name := if p.account.display_name == '' { '' } else { p.account.display_name + '  ' }
	date := p.created_at.all_before('.').replace('T', ' ')
	s.text(x, r.y, name + '@' + p.account.acct, accent, bg, vtk.bold)
	s.text(x, r.y + 1, (if date == '' { '' } else { date + ' · ' }) + p.visibility + card.boost, dim, bg, 0)
	for i, line in card.lines { s.text(x, r.y + 2 + i, line, vtk.bright_white, bg, 0) }
	if card.shown && p.media_attachments.len > 0 {
		for i, m in p.media_attachments {
			url := if m.preview_url != '' { m.preview_url } else { m.url }
			c.picture(url, card.picture_rect(r, i), bg, m.description, mut s, mut app)
		}
	}
	for link in card.links {
		active := (link.command == 'Like' && p.favourited) || (link.command == 'Boost' && p.reblogged)
		color := if active { vtk.color_rgb(255, 198, 92) } else { accent }
		s.text(r.x + link.column, r.y + r.h - 1, link.label, color, bg, vtk.bold)
	}
}

struct Preview {
	interim bool
	image   ?vtk.RasterImage
}

struct Download {
	path     string
	size     u64
	modified i64
}

// Trim the oldest downloads on refresh. Timeline snapshots live outside media/.
fn trim_media(dir string) {
	names := os.ls(dir) or { return }
	mut files := []Download{cap: names.len}
	mut total := u64(0)
	for name in names {
		if name.len != 64 || name.bytes().any(!it.is_hex_digit()) { continue }
		path := os.join_path(dir, name)
		stat := os.stat(path) or { continue }
		files << Download{path, stat.size, stat.mtime}
		total += stat.size
	}
	limit := 128 * 1024 * 1024
	if total <= limit { return }
	files.sort(a.modified < b.modified)
	for file in files {
		if total <= limit { break }
		os.rm(file.path) or { continue }
		total -= file.size
	}
}

fn load_picture(path string, url string, limit int) !vtk.RasterImage {
	if !os.exists(path) {
		save(path, request(url, '', '', '')!)!
	}
	return vtk.load_image(path, max_dimension: limit, low_memory: true)!
}

fn (mut c Client) clear_images(mut app vtk.App) {
	if c.image_timer != 0 { app.cancel_hook(c.image_timer) }
	c.image_timer = 0
	c.images = map[string]Preview{}
}

fn (mut c Client) picture(url string, r vtk.Rect, bg int, alt string, mut s vtk.Screen, mut app vtk.App) {
	area := c.feed.content_rect()
	if r.y >= area.y + area.h || r.y + r.h <= area.y || r.w <= 0 { return }
	if preview := c.images[url] {
		if image := preview.image {
			s.draw_image(r, &image, mode: .mosaic, bg: bg)
			return
		}
	} else if url != '' && c.image_timer == 0 {
		ready := chan Preview{cap: 1}
		path := c.accounts[c.active].image_path(url)
		spawn fn [ready, url, path] () {
			image := load_picture(path, url, 384) or {
				ready <- Preview{}
				return
			}
			ready <- Preview{ image: image }
		}()
		c.image_timer = app.every(25, fn [mut c, ready, url] (mut app vtk.App) {
			select {
				result := <-ready {
					app.cancel_hook(c.image_timer)
					c.image_timer = 0
					c.images[url] = result
					c.feed.invalidate_paint()
				}
				else {
				}
			}
		})
	}
	old := s.set_clip(r)
	s.text(r.x, r.y, if alt == '' { '[picture]' } else { alt }, vtk.gray, bg, 0)
	s.restore_clip(old)
}

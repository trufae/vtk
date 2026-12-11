module vtk

import math { max, min }
import time

// vml: {"tag":"Label","defaults":{"text":"''"}}
pub fn label(text string) &Ctl { return &Ctl{ kind: .label, caption: text } }

// vml: {"tag":"Separator"}
pub fn separator() &Ctl { return new_ctl(.separator) }

// vml: {"tag":"Button","defaults":{"text":"''"}}
pub fn button(text string) &Ctl { return &Ctl{ kind: .button, caption: text, focusable: true } }

// vml: {"tag":"ToolButton","defaults":{"text":"''"}}
pub fn toolbutton(text string) &Ctl {
	return &Ctl{ kind: .toolbutton, caption: text, focusable: true }
}

// vml: {"tag":"CheckBox","defaults":{"text":"''","checked":"false"}}
pub fn checkbox(text string, checked bool) &Ctl {
	return &Ctl{ kind: .checkbox, caption: text, value: int(checked), focusable: true }
}

// vml: {"tag":"Switch","defaults":{"text":"''","on":"false"}}
pub fn switch_ctl(text string, on bool) &Ctl {
	return &Ctl{ kind: .switch, caption: text, value: int(on), focusable: true }
}

// vml: {"tag":"Spinner","defaults":{"text":"''"}}
pub fn spinner(text string) &Ctl { return &Ctl{ kind: .spinner, caption: text } }

// vml: {"tag":"Slider","defaults":{"low":"0","high":"100"}}
pub fn slider(low int, high int) &Ctl {
	return &Ctl{ kind: .slider, low: low, high: max(low, high), value: low, expand: true, focusable: true }
}

// vml: {"tag":"Progress"}
pub fn progress() &Ctl { return &Ctl{ kind: .progress, high: 100, expand: true } }

// vml: {"tag":"Spin","defaults":{"low":"0","high":"100"}}
pub fn spin(low int, high int) &Ctl {
	return &Ctl{ kind: .spin, low: low, high: max(low, high), value: low, focusable: true }
}

// vml: {"tag":"Radio","add":"add"}
pub fn radio() &Ctl { return &Ctl{ kind: .radio, value: -1, focusable: true } }

// vml: {"tag":"Combo","add":"add"}
pub fn combo() &Ctl { return &Ctl{ kind: .combo, value: -1, focusable: true } }

// vml: {"tag":"Tree"}
pub fn tree() &Ctl { return &Ctl{ kind: .tree, expand: true, focusable: true, scrollbar: true } }

// vml: {"tag":"Table","defaults":{"row_count":"0"}}
pub fn table(fetch CellCallback, row_count int) &Ctl {
	return &Ctl{ kind: .table, cellfn: fetch, row_count: max(0, row_count), value: -1, expand: true, focusable: true, scrollbar: true }
}

// vml: {"tag":"Canvas"}
pub fn canvas(width int, height int, paint ?PaintCallback) &Ctl {
	return &Ctl{ kind: .canvas, pw: width, ph: height, intrinsic_w: width, intrinsic_h: height, paint: paint }
}

// Item labels in VML are assigned after all controls have been created.
// vml: {"tag":"Item","fixed":{"text":"''"}}
pub fn choice_item(text string) &Ctl { return &Ctl{ kind: .item, caption: text } }

pub fn (mut c Ctl) add_item(text string) &Ctl {
	mut child := choice_item(text)
	c.add(mut child)
	return child
}

pub fn (mut c Ctl) table_column(title string, options TableColumnOptions) int {
	if c.kind != .table || c.destroyed { return -1 }
	index := c.kids.len
	mut column := &Ctl{kind: .item, caption: title, table_header: &TableHeader{options: options}}
	c.add(mut column)
	return index
}

pub fn (c &Ctl) table_cell(row int, col int) string {
	if f := c.cellfn { return f(c, row, col) }
	return ''
}

@[params]
pub struct ValueOptions {
pub:
	notify bool = true
}

pub fn (c &Ctl) get_value() int { return c.value }

// set_value updates the value and redraws an attached control. Set notify to
// false to skip the changed callback during programmatic synchronization.
pub fn (mut c Ctl) set_value(value int, options ValueOptions) {
	if c.destroyed { return }
	if c.kind == .tabs {
		if !c.select_tab(value) { return }
	} else {
		v := if c.kind in [.slider, .spin, .progress] { clamp(value, c.low, c.high) } else { value }
		if c.value == v { return }
		c.value = v
		if c.kind == .table { c.table.anchor_row = -1; c.table.anchor_column = -1 }
	}
	if options.notify {
		c.fire()
	} else {
		c.invalidate_change()
	}
}

fn (c &Ctl) slider_span() int {
	return max(0, (if c.vertical { c.h } else { c.w }) - 1)
}

fn (mut c Ctl) slider_mouse(event Event) {
	span := c.slider_span()
	offset := if c.vertical { c.y + span - event.y } else { event.x - c.x }
	c.set_value(c.low + clamp(offset, 0, span) * (c.high - c.low) / max(1, span))
}

pub fn (mut c Ctl) scroll_rows(rows int, total int, viewport int) bool {
	if mut term := c.term {
		offset := int(math.clip(i64(term.view_offset) - i64(rows), 0, i64(term.history_size())))
		if offset != term.view_offset {
			term.view_offset = offset
			c.invalidate_paint()
		}
		return true
	}
	limit := max(0, total - max(1, viewport))
	top := int(math.clip(i64(c.top) + i64(rows), 0, i64(limit)))
	if top != c.top || !c.scroll_hold {
		c.top = top
		c.scroll_hold = true
		if c.kind == .scroll { c.invalidate() } else { c.invalidate_paint() }
	}
	return true
}

fn (mut c Ctl) scroll_into_view(row int, height int) {
	if c.scroll_hold { return }
	if row < c.top { c.top = max(0, row) }
	if row >= c.top + max(1, height) { c.top = max(0, row - max(1, height) + 1) }
}

fn (mut app App) draw_ctl(mut c Ctl) {
	if c.hidden || c.closed || c.minimized || c.rect().w <= 0 || c.rect().h <= 0 { return }
	old := app.screen.set_clip(c.rect())
	if !app.screen.paints(app.screen.clip) {
		app.screen.restore_clip(old)
		return
	}
	t := app.theme
	focused := same_ctl(app.focus, &c) && !c.disabled
	mut fg := if c.disabled { t.dim } else { t.fg }
	mut bg := t.bg
	mut next := c.parent
	for {
		p := next or { break }
		if p.kind == .toolbar {
			fg = t.tool_fg
			bg = t.tool_bg
			break
		}
		if p.kind == .status {
			fg = t.bar_fg
			bg = t.bar_bg
			break
		}
		next = p.parent
	}
	if c.padding_used != Insets{} { app.screen.fill(c.rect(), ` `, fg, bg) }
	if c.w <= 0 || c.h <= 0 {
		if same_ctl(app.focus, &c) { app.screen.cursor_x = -1 }
		app.screen.restore_clip(old)
		return
	}
	match c.kind {
		.window { app.draw_window(mut c) }
		.label, .status {
			if c.kind == .status {
				fg = t.bar_fg
				bg = t.bar_bg
			}
			app.fill_ctl(c, fg, bg)
			for i, line in c.caption.split('\n') {
				app.screen.aligned_text(c.x, c.y + i, c.w, line, c.text_align, fg, bg, 0)
			}
			for mut child in c.kids { app.draw_ctl(mut child) }
		}
		.button, .toolbutton {
			if c.disabled {
				bg = t.bg
				fg = t.dim
			} else if c.kind == .button {
				bg = if focused { t.focus_bg } else { t.btn_bg }
				fg = if focused { t.focus_fg } else { t.btn_fg }
			} else if focused || c.value != 0 {
				bg = t.sel_bg
				fg = t.sel_fg
			}
			bg = hover_background(bg, fg, c.hovered)
			app.fill_ctl(c, fg, bg)
			text := if c.kind == .toolbutton { '[${c.caption}]' } else { c.caption }
			align := if c.kind == .toolbutton { TextAlign.left } else { .center }
			app.screen.aligned_text(c.x, c.y, c.w, text, align, fg, bg, if focused { bold } else { 0 })
		}
		.checkbox, .switch {
			if focused { fg = t.focus_fg }
			bg = hover_background(if focused { t.focus_bg } else { bg }, fg, c.hovered)
			mark := if c.kind == .switch {
				if c.value != 0 { '[ ON  ] ' } else { '[ OFF ] ' }
			} else if c.value != 0 {
				'[x] '
			} else {
				'[ ] '
			}
			app.fill_ctl(c, fg, bg)
			app.screen.text(c.x, c.y, mark + c.caption, fg, bg, 0)
		}
		.spinner {
			app.screen.set_clip(c.content_rect())
			c.value = int(time.ticks() / app.animation_period()) & 3
			app.screen.text(c.x, c.y, '|/-\\'[c.value].ascii_str() + ' ' + c.caption, t.accent, bg, 0)
		}
		.separator { app.screen.set_clip(c.content_rect()); app.screen.fill(Rect{c.x, c.y, c.w, 1}, `─`, t.dim, bg) }
		.slider {
			app.screen.set_clip(c.content_rect())
			bg = hover_background(bg, fg, c.hovered)
			thumb := (clamp(c.value, c.low, c.high) - c.low) * c.slider_span() / max(1, c.high - c.low)
			thumb_fg := if c.disabled { t.dim } else if focused { t.focus_bg } else { t.field_fg }
			thin := c.slider_style == .thin
			if c.vertical {
				app.screen.fill(c.content_rect(), ` `, fg, bg)
				center := c.x + c.w / 2
				app.screen.fill(Rect{center, c.y, 1, c.h}, `│`, t.dim, bg)
				y := c.y + c.slider_span() - thumb
				if thin {
					app.screen.put(center, y, `─`, thumb_fg, bg, bold)
				} else {
					app.screen.fill(Rect{center - 1, y, 3, 1}, `█`, thumb_fg, bg)
				}
			} else {
				app.screen.fill(Rect{c.x, c.y, c.w, 1}, `─`, t.dim, bg)
				app.screen.put(c.x + thumb, c.y, if thin { `│` } else { `█` }, thumb_fg, bg, if thin { bold } else { 0 })
			}
		}
		.progress {
			app.fill_ctl(c, t.dim, bg)
			value := clamp(c.value, c.low, c.high) - c.low
			span := max(1, c.high - c.low)
			color := if c.disabled { t.dim } else { t.field_fg }
			if c.blocky {
				app.fill_ctl(c, t.dim, bg)
				blocks := max(1, (c.w + 1) / 3)
				for i in 0 .. int(i64(value) * blocks / span) {
					app.screen.fill(Rect{c.x + i * 3, c.y, min(2, c.w - i * 3), 1}, `█`, color, bg)
				}
			} else {
				fill := int(i64(value) * c.w / span)
				app.screen.fill(c.rect(), `░`, t.dim, bg)
				app.screen.fill(Rect{c.x, c.y, fill, 1}, `█`, color, bg)
			}
		}
		.combo { app.draw_combo_field(c, c.content_rect(), c.rect(), c.hovered) }
		.spin {
			fg = if c.disabled { t.dim } else if focused { t.focus_fg } else { t.field_fg }
			bg = hover_background(if focused { t.focus_bg } else { t.field_bg }, fg, c.hovered)
			app.fill_ctl(c, fg, bg)
			app.screen.text(c.x, c.y, '◄', fg, bg, 0)
			app.screen.aligned_text(c.x + 1, c.y, c.w - 2, c.value.str(), .center, fg, bg, 0)
			app.screen.text(c.x + c.w - 1, c.y, '►', fg, bg, 0)
		}
		.date_picker { app.draw_date_picker(c) }
		.chart { app.draw_chart(c, fg, bg) }
		.entry, .multiline, .markdown { app.draw_editor(mut c) }
		.radio {
			app.screen.set_clip(c.content_rect())
			for i, child in c.kids {
				y := c.y + i
				selected := i == c.value && focused
				row_fg := if selected { t.focus_fg } else { fg }
				hovered := c.hovered && app.mouse_y == y
				row_bg := hover_background(if selected { t.focus_bg } else { bg }, row_fg, hovered)
				if hovered { app.screen.fill(Rect{c.x, y, c.w, 1}, ` `, row_fg, row_bg) }
				app.screen.text(c.x, y, (if i == c.value { '(•) ' } else { '( ) ' }) + child.text(), row_fg, row_bg, 0)
			}
		}
		.table { app.draw_table(mut c, fg, bg) }
		.tree {
			app.screen.set_clip(c.content_rect())
			layout := c.tree_layout()
			height := layout.height()
			for i in 0 .. height {
				if same_ctl(c.selected_node, layout.line(i).row.node) {
					c.scroll_into_view(i, c.h)
					break
				}
			}
			c.top = clamp(c.top, 0, height - c.h)
			for i := c.top; i < height && i < c.top + c.h; i++ {
				line := layout.line(i)
				row := line.row
				y := c.y + i - c.top
				selected := same_ctl(c.selected_node, row.node)
				rowfg := if selected { if focused { t.focus_fg } else { t.sel_fg } } else { fg }
				base := if selected { if focused { t.focus_bg } else { t.sel_bg } } else { bg }
				rowbg := hover_background(base, rowfg, c.hovered && app.mouse_y == y)
				app.screen.fill(Rect{c.x, y, c.w, 1}, ` `, rowfg, rowbg)
				app.screen.tree_branches(c.x, y, line, rowfg, rowbg)
				if !line.continued && row.node.kids.len > 0 {
					app.screen.text(c.x + row.depth * 2, y, if row.node.expanded {
						'▾'
					} else {
						'▸'
					}, rowfg, rowbg, 0)
				}
				indent := row.text_indent()
				app.screen.aligned_text(c.x + indent, y, c.w - indent - int(c.scrollbar), line.text, .left, rowfg, rowbg, 0)
			}
			app.draw_scrollbar(c, height, c.h, 0)
		}
		.tabs {
			app.draw_tabs(mut c, fg, bg)
		}
		.group {
			app.screen.set_clip(c.content_rect())
			app.screen.frame(c.content_rect(), false, t.dim, bg)
			app.screen.text(c.x + 1, c.y, ' ${c.caption} ', fg, bg, 0)
			for mut child in c.kids { app.draw_ctl(mut child) }
		}
		.toolbar {
			app.fill_ctl(c, t.tool_fg, t.tool_bg)
			for mut child in c.kids { app.draw_ctl(mut child) }
		}
		.canvas {
			app.fill_ctl(c, white, black)
			total, view := c.canvas_scroll_dimensions()
			if view > 0 { c.top = clamp(c.top, 0, max(0, total - view)) }
			track := c.scrollbar_track(total, view, 0)
			clip := app.screen.clip
			if track.w > 0 { app.screen.set_clip(c.content_rect().inset(Insets{right: track.w})) }
			if paint := c.paint { paint(mut c, mut app.screen) }
			if track.w > 0 {
				app.screen.restore_clip(clip)
				app.paint_scrollbar(c, track, total, view)
			}
		}
		.terminal { app.screen.set_clip(c.content_rect()); app.draw_terminal(mut c) }
		.split {
			app.screen.set_clip(c.content_rect())
			divider := c.split_divider()
			bg = hover_background(bg, t.dim, c.hovered && c.resizable && app.pointer_in(divider))
			app.screen.fill(divider, if c.vertical { `─` } else { `│` }, t.dim, bg)
			for mut child in c.kids { app.draw_ctl(mut child) }
		}
		.scroll {
			clip := app.screen.set_clip(Rect{c.x, c.y, max(0, c.w - int(c.scrollbar)), c.h})
			for mut child in c.kids { app.draw_ctl(mut child) }
			app.screen.restore_clip(clip)
			if c.kids.len > 0 { app.draw_scrollbar(c, c.kids[0].ph, c.h, 0) }
		}
		.menu, .menuitem, .item, .treenode {}
		else {
			app.screen.set_clip(c.content_rect())
			for mut child in c.kids { app.draw_ctl(mut child) }
		}
	}
	if c.contains_ctl(app.focus) && (!c.content_rect().contains(app.screen.cursor_x, app.screen.cursor_y)
		|| !old.contains(app.screen.cursor_x, app.screen.cursor_y)) { app.screen.cursor_x = -1 }
	app.screen.restore_clip(old)
}

fn (mut app App) draw_combo_field(c &Ctl, field Rect, surface Rect, hovered bool) {
	t := app.theme
	focused := same_ctl(app.focus, c) && !c.disabled
	fg := if c.disabled { t.dim } else if focused { t.focus_fg } else { t.field_fg }
	bg := hover_background(if focused { t.focus_bg } else { t.field_bg }, fg, hovered)
	app.screen.fill(surface, ` `, fg, bg)
	if field.w <= 0 || field.h <= 0 { return }
	if c.value >= 0 && c.value < c.kids.len {
		app.screen.aligned_text(field.x, field.y, field.w - 1, c.kids[c.value].text(), c.text_align, fg, bg, 0)
	}
	app.screen.put(field.x + field.w - 1, field.y, `▼`, fg, bg, 0)
}

fn (mut app App) draw_scrollbar(c &Ctl, total int, viewport int, inset int) {
	app.paint_scrollbar(c, c.scrollbar_track(total, viewport, inset), total, viewport)
}

fn (c &Ctl) scrollbar_track(total int, view int, inset int) Rect {
	if !c.scrollbar || c.w < 1 || view < 1 { return Rect{} }
	if c.kind == .canvas {
		if total <= view || c.w < 2 || c.h < 2 { return Rect{} }
		return Rect{c.x + c.w - 1, c.y, 1, c.h}
	}
	return Rect{c.x + c.w - 1, c.y + inset, 1, view}
}

// canvas_viewport is the canvas drawing area after reserving a visible scrollbar.
pub fn (c &Ctl) canvas_viewport() Rect {
	if c.kind != .canvas || !c.scrollbar { return c.content_rect() }
	total, view := c.canvas_scroll_dimensions()
	return c.content_rect().inset(Insets{right: c.scrollbar_track(total, view, 0).w})
}

fn (c &Ctl) canvas_scroll_dimensions() (int, int) {
	if rows := c.canvas_rows {
		total, view := rows(c)
		return max(0, total), max(0, view)
	}
	return 0, 0
}

fn (mut app App) paint_scrollbar(c &Ctl, track Rect, total int, view int) {
	if track.w == 0 { return }
	t := app.theme
	app.screen.fill(track, `░`, t.dim, t.bg)
	thumb, at := scrollbar_thumb(total, view, c.scroll_position(), track.h)
	app.screen.fill(Rect{track.x, track.y + at, track.w, thumb}, `█`, t.frame, t.bg)
}

fn scrollbar_thumb(total int, viewport int, top int, track int) (int, int) {
	thumb := max(1, int(i64(track) * viewport / max(viewport, total)))
	at := if total > viewport { int(i64(top) * (track - thumb) / (total - viewport)) } else { 0 }
	return thumb, at
}

fn scrollbar_top(row int, travel int, limit int) int {
	// Round up so the drawn thumb lands on the requested track row.
	return int((i64(clamp(row, 0, travel)) * limit + travel - 1) / travel)
}

fn (c &Ctl) scroll_position() int {
	if term := c.term { return term.history_size() - term.view_offset }
	return c.top
}

fn (mut c Ctl) scroll_dimensions() (int, int) {
	match c.kind {
		.canvas { return c.canvas_scroll_dimensions() }
		.table { return c.table_view_row_count() - c.table_frozen_height(), max(1, c.h - 1 - c.table_frozen_height()) }
		.tree { return c.tree_layout().height(), c.h }
		.multiline, .markdown { return c.editor_rows().len, c.editor_height() }
		.terminal {
			if term := c.term { return term.history_size() + c.h, c.h }
			return 0, 0
		}
		.scroll {
			total := if c.kids.len > 0 { c.kids[0].ph } else { 0 }
			return total, c.h
		}
		else { return 0, 0 }
	}
}

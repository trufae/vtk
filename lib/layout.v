module vtk

import math { max, min }

// vml: {"tag":"Box","add":"add","defaults":{"vertical":"true"}}
// vml: {"tag":"VBox","add":"add","fixed":{"vertical":"true"}}
// vml: {"tag":"HBox","add":"add","fixed":{"vertical":"false"}}
pub fn box(vertical bool) &Ctl { return &Ctl{ kind: .box, vertical: vertical } }

// vml: {"tag":"Grid","add":"add"}
pub fn grid() &Ctl { return new_ctl(.grid) }

// vml: {"tag":"Split","add":"add","defaults":{"vertical":"false","share":"500"}}
pub fn split(vertical bool, share int) &Ctl {
	return &Ctl{ kind: .split, vertical: vertical, value: share, expand: true }
}

// vml: {"tag":"Scroll","add":"add"}
pub fn scroll() &Ctl { return &Ctl{ kind: .scroll, expand: true, scrollbar: true } }

// vml: {"tag":"Flow","add":"add"}
pub fn flow() &Ctl { return new_ctl(.flow) }

// vml: {"tag":"Group","add":"add","defaults":{"title":"''"}}
pub fn group(title string) &Ctl { return &Ctl{ kind: .group, caption: title } }

// vml: {"tag":"Toolbar","add":"add"}
pub fn toolbar() &Ctl { return new_ctl(.toolbar) }

// vml: {"tag":"ButtonBar","add":"add"}
pub fn button_bar() &Ctl { return &Ctl{ kind: .box, right: true, bottom: true } }

// vml: {"tag":"StatusBar","add":"add","defaults":{"text":"''"}}
pub fn statusbar(text string) &Ctl { return &Ctl{ kind: .status, caption: text, bottom: true } }

// vml: {"tag":"Tabs","add":"add_tab"}
pub fn tabs() &Ctl { return &Ctl{ kind: .tabs, focusable: true, expand: true } }

pub fn (mut c Ctl) add_tab(title string, mut child Ctl) &Ctl {
	mut page := &Ctl{ kind: .tabpage, caption: title }
	page.add(mut child)
	c.add(mut page)
	return page
}

fn (c &Ctl) content_kids() []&Ctl {
	return c.kids.filter(!it.hidden && it.kind != .menu)
}

fn label_size(text string) (int, int) {
	lines := text.split('\n')
	mut width := 0
	for line in lines { width = max(width, text_width(line)) }
	return width, lines.len
}

pub fn (mut c Ctl) measure() {
	for mut child in c.kids {
		if !child.hidden || c.kind in [.tabs, .group] { child.measure() }
	}
	mut kids := c.content_kids()
	mut w, mut h := 0, 1
	match c.kind {
		.box, .toolbar, .status, .window, .tabpage, .popup {
			if kids.len == 0 {
				w = text_width(c.caption) + 2
			} else {
				w = 0
				h = 0
				for child in kids {
					if c.vertical || c.kind == .window {
						w = max(w, child.pw)
						h += child.ph
					} else {
						w += child.pw
						h = max(h, child.ph)
					}
				}
				if !c.vertical && c.kind != .window { w += max(0, kids.len - 1) }
				if c.kind == .status {
					for mut child in kids {
						if child.expand {
							w -= child.pw
							child.pw = 0
						}
					}
				}
			}
		}
		.grid {
			cols, rows := c.grid_dims()
			for n in cols { w += n + 1 }
			w = max(0, w - 1)
			h = 0
			for n in rows { h += n }
		}
		.flow {
			w = 0
			h = 0
			mut roww, mut rowh := 0, 0
			for child in kids {
				if c.w > 0 && roww > 0 && roww + child.pw > c.w {
					h += rowh
					w = max(w, roww)
					roww = 0
					rowh = 0
				}
				roww += child.pw + 1
				rowh = max(rowh, child.ph)
			}
			w = max(w, roww)
			h += rowh
		}
		.split {
			w = 0
			h = 0
			for child in kids {
				if c.vertical {
					w = max(w, child.pw)
					h += child.ph
				} else {
					w += child.pw
					h = max(h, child.ph)
				}
			}
			if c.vertical { h++ } else { w++ }
		}
		.group {
			w = text_width(c.caption) + 4
			h = 2
			for child in c.kids {
				w = max(w, child.pw + 2)
				h = max(h, child.ph + 2)
			}
		}
		.tabs {
			insets := c.tab_page_insets()
			horizontal := insets.left + insets.right
			vertical := insets.top + insets.bottom
			mut headers := if c.tab_header_rows() > 0 { 2 + c.tab_add_width() } else { 0 }
			h = vertical
			for page in c.kids {
				if c.tab_header_rows() > 0 {
					width := text_width(page.text())
					headers = if c.tab_style == .combo { max(headers, width + 4 + c.tab_add_width()) } else { headers + width + 5 }
				}
				w = max(w, page.pw + horizontal)
				h = max(h, page.ph + vertical)
			}
			w = max(w, headers)
		}
		.scroll {
			w = 16
			h = 6
		}
		.label {
			w, h = label_size(c.caption)
		}
		.button, .checkbox { w = text_width(c.caption) + 4 }
		.toolbutton { w = text_width(c.caption) + 2 }
		.switch { w = text_width(c.caption) + 8 }
		.spinner { w = text_width(c.caption) + 2 }
		.entry { w = 16 }
		.multiline, .markdown {
			w = 24
			h = 8
		}
		.date_picker {
			w = 24
			h = 9
		}
		.chart {
			w = 40
			h = 12
		}
		.slider, .progress { w = 12 }
		.spin { w = 10 }
		.combo, .radio {
			for child in kids { w = max(w, text_width(child.text()) + 4) }
			w = max(w, 8)
			if c.kind == .radio { h = kids.len }
		}
		.table {
			w = max(16, c.kids.len * 8)
			h = 6
		}
		.tree {
			w = 16
			h = 6
		}
		.canvas, .terminal {
			w = if c.kind == .canvas && c.fit_width { 0 } else { c.intrinsic_w + int(c.kind == .terminal && c.scrollbar) }
			h = c.intrinsic_h
		}
		else {
			w = text_width(c.caption)
			h = 1
		}
	}
	c.pw = max(c.min_w, padded_extent(w, c.padding.left, c.padding.right))
	c.ph = max(c.min_h, padded_extent(h, c.padding.top, c.padding.bottom))
}

fn (c &Ctl) grid_dims() ([]int, []int) {
	mut cols := []int{len: 64}
	mut rows := []int{len: 64}
	for child in c.content_kids() {
		if child.col < 0 || child.col >= 64 || child.row < 0 || child.row >= 64 { continue }
		cols[child.col] = max(cols[child.col], child.pw)
		rows[child.row] = max(rows[child.row], child.ph)
	}
	mut nc, mut nr := 0, 0
	for child in c.content_kids() {
		if child.col >= 0 && child.col < 64 && child.row >= 0 && child.row < 64 {
			nc = max(nc, child.col + 1)
			nr = max(nr, child.row + 1)
		}
	}
	return cols[..nc], rows[..nr]
}

fn (mut c Ctl) measure_scroll_box(width int) {
	if c.kind != .box || !c.vertical { return }
	content_width := Rect{w: width}.inset(c.padding).w
	mut height := 0
	mut fitted := false
	for mut child in c.kids {
		if child.hidden || child.kind == .menu { continue }
		if child.kind == .canvas && child.fit_width && child.intrinsic_w > 0 && child.intrinsic_h > 0 {
			columns := Rect{w: content_width}.inset(child.padding).w
			rows := int((i64(columns) * child.intrinsic_h + child.intrinsic_w / 2) / child.intrinsic_w)
			child.ph = max(child.min_h, padded_extent(max(1, rows), child.padding.top, child.padding.bottom))
			fitted = true
		}
		height += child.ph
	}
	if fitted { c.ph = max(c.min_h, padded_extent(height, c.padding.top, c.padding.bottom)) }
}

fn (mut c Ctl) layout(r Rect) {
	c.layout_bounds(r)
	if mut term := c.term {
		area := c.terminal_rect()
		if area.w > 0 && area.h > 0 { term.resize(area.w, area.h) }
		return
	}
	mut kids := c.content_kids()
	// Removing the active tab can leave only hidden pages until layout selects one.
	if kids.len == 0 && c.kind != .window && (c.kind != .tabs || c.kids.len == 0) { return }
	match c.kind {
		.window {
			if !c.is_fullscreen() {
				mut x := c.x + 2
				for mut menu in c.kids {
					if menu.kind != .menu || menu.hidden { continue }
					menu.layout_bounds(Rect{x, c.y + 1, text_width(menu.caption) + 2, 1})
					x += menu.rect().w + 1
				}
			}
			body := c.content_rect()
			for mut child in kids { child.layout(body) }
		}
		.box, .toolbar, .status, .popup {
			if c.vertical {
				for mut child in kids {
					if child.kind == .flow {
						child.w = c.content_rect().inset(child.padding).w
						child.measure()
					}
				}
			}
			mut fixed, mut stretchy, mut dock := 0, 0, 0
			for child in kids {
				fixed += if c.vertical { child.ph } else { child.pw }
				if child.expand { stretchy++ }
				if c.vertical && child.bottom { dock += child.ph }
			}
			if !c.vertical { fixed += max(0, kids.len - 1) }
			extra := max(0, (if c.vertical { c.h } else { c.w }) - fixed)
			mut remainder := extra
			mut at := if c.vertical {
				c.y
			} else {
				c.x + if c.right && stretchy == 0 { extra } else { 0 }
			}
			mut bottom_at := c.y + c.h - dock
			for mut child in kids {
				mut size := if c.vertical { child.ph } else { child.pw }
				if child.expand && stretchy > 0 {
					grow := remainder / stretchy
					size += grow
					remainder -= grow
					stretchy--
				}
				if c.vertical {
					cy := if child.bottom { bottom_at } else { at }
					// Scroll panes and tabs can give up rows when the dock needs them.
					if child.kind in [.scroll, .tabs] && !child.bottom {
						size = min(size, max(0, c.y + c.h - dock - cy))
					}
					child.layout(Rect{c.x, cy, c.w, size})
					if child.bottom { bottom_at += size } else { at += size }
				} else {
					child.layout(Rect{at, c.y, size, c.h})
					at += size + 1
				}
			}
		}
		.grid {
			mut cols, rows := c.grid_dims()
			mut used, mut grow := max(0, cols.len - 1), []int{}
			for n in cols { used += n }
			for child in kids {
				if child.expand && child.col >= 0 && child.col < cols.len && child.col !in grow {
					grow << child.col
				}
			}
			mut spare := max(0, c.w - used)
			for i, col in grow {
				n := spare / (grow.len - i)
				cols[col] += n
				spare -= n
			}
			for mut child in kids {
				if child.col < 0 || child.col >= cols.len || child.row < 0 || child.row >= rows.len {
					continue
				}
				mut x, mut y := c.x, c.y
				for n in cols[..child.col] { x += n + 1 }
				for n in rows[..child.row] { y += n }
				child.layout(Rect{x, y, cols[child.col], rows[child.row]})
			}
		}
		.split {
			if kids.len == 1 {
				mut child := kids[0]
				child.layout(c.content_rect())
				return
			}
			mut first, mut second := kids[0], kids[1]
			space := max(0, (if c.vertical { c.h } else { c.w }) - 1)
			keep := clamp(if c.value > 0 && c.value < 1000 {
				space * c.value / 1000
			} else if c.vertical {
				first.ph
			} else {
				first.pw
			}, 0, space)
			if c.vertical {
				first.layout(Rect{c.x, c.y, c.w, keep})
				second.layout(Rect{c.x, c.y + keep + 1, c.w, space - keep})
			} else {
				first.layout(Rect{c.x, c.y, keep, c.h})
				second.layout(Rect{c.x + keep + 1, c.y, space - keep, c.h})
			}
		}
		.flow {
			mut x, mut y, mut rowh := c.x, c.y, 0
			for mut child in kids {
				if x > c.x && x + child.pw > c.x + c.w {
					x = c.x
					y += rowh
					rowh = 0
				}
				child.layout(Rect{x, y, min(child.pw, c.w), child.ph})
				x += child.pw + 1
				rowh = max(rowh, child.ph)
			}
			c.ph = padded_extent(y - c.y + rowh, c.padding.top, c.padding.bottom)
		}
		.group, .tabs, .tabpage {
			if c.kind == .tabs {
				c.value = clamp(c.value, 0, c.kids.len - 1)
				mut selected := c.kids[c.value]
				insets := c.tab_page_insets()
				strip := c.tab_strip_rect()
				separate_headers := strip.h > 0 && c.tab_style != .combo
				mut x := strip.x + 1
				for i, mut page in c.kids {
					page.hidden = i != c.value
					if !separate_headers { continue }
					page.tab_x = x
					page.tab_w = min(text_width(page.text()) + 4, max(0, strip.w - 1))
					x += page.tab_w + 1
				}
				if separate_headers {
					// Keep the selected header visible when the strip is wider than the pane.
					offset := max(0, selected.tab_x + selected.tab_w - (strip.x + strip.w))
					for mut page in c.kids { page.tab_x -= offset }
				}
				selected.layout(c.content_rect().inset(insets))
			} else {
				padding := if c.kind == .group { 1 } else { 0 }
				for mut child in kids {
					child.layout(Rect{c.x + padding, c.y + padding, c.w - 2 * padding, c.h - 2 * padding})
				}
			}
		}
		.scroll {
			mut child := kids[0]
			width := max(c.w - int(c.scrollbar), child.pw)
			child.measure_scroll_box(width)
			c.top = clamp(c.top, 0, child.ph - c.h)
			child.layout(Rect{c.x, c.y - c.top, width, max(c.h, child.ph)})
		}
		else {}
	}
}

pub struct TreeRow {
pub:
	node  &Ctl
	depth int
}

pub fn (c &Ctl) tree_rows() []TreeRow {
	mut rows := []TreeRow{}
	c.walk_tree(0, mut rows)
	return rows
}

fn (c &Ctl) walk_tree(depth int, mut rows []TreeRow) {
	for node in c.kids {
		if node.hidden { continue }
		rows << TreeRow{node, depth}
		if node.expanded { node.walk_tree(depth + 1, mut rows) }
	}
}

// tree_add returns none unless the node can be attached to this tree.
pub fn (mut c Ctl) tree_add(parent ?&Ctl, text string) ?&Ctl {
	if c.kind != .tree || c.destroyed { return none }
	if target := parent {
		if !c.owns_tree_node(target) { return none }
	}
	mut p := parent or { &c }
	mut node := &Ctl{ kind: .treenode, caption: text, expanded: true }
	p.add(mut node)
	if !same_ctl(node.parent, p) { return none }
	if c.selected_node == none { c.selected_node = node }
	return node
}

fn (c &Ctl) owns_tree_node(node &Ctl) bool {
	mut current := &Ctl(node)
	if current.kind != .treenode { return false }
	for current.kind == .treenode {
		if current.destroyed { return false }
		current = current.parent or { return false }
	}
	return current == c
}

pub fn (mut c Ctl) tree_select(node ?&Ctl) bool {
	if c.kind != .tree || c.destroyed { return false }
	if value := node {
		if !c.owns_tree_node(value) { return false }
	}
	c.selected_node = node
	c.invalidate()
	return true
}

pub fn (c &Ctl) hit(x int, y int) ?&Ctl {
	if !c.hits(x, y) { return none }
	return c.hit_inside(x, y)
}

@[inline]
fn (c &Ctl) hits(x int, y int) bool {
	return !c.hidden && !c.closed && !c.minimized && c.rect().contains(x, y)
}

fn (c &Ctl) hit_inside(x int, y int) &Ctl {
	if c.kind != .window && !c.content_rect().contains(x, y) { return c }
	if c.kind == .scroll && c.scrollbar && x == c.x + c.w - 1 { return c }
	for i := c.kids.len - 1; i >= 0; i-- {
		child := c.kids[i]
		if child.kind in [.menu, .item, .treenode, .menuitem] { continue }
		if child.hits(x, y) { return child.hit_inside(x, y) }
	}
	return c
}

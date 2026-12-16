module slides

import math
import strconv
import vtk

// Images in the text flow depend on wrapping, fonts and the asset's aspect
// ratio. Record their painted bounds by source line for workspace hit tests.
struct WorkspaceLayout {
mut:
	inline_images map[int]vtk.Rect
}

struct SlideObject {
	index    int
	line     string
	bounds   vtk.Rect
	handle_x int
	handle_y int
	layer    ImageLayer = .normal
	is_image bool
}

struct ObjectEdit {
	body  string
	index int
}

struct ObjectDrag {
	object SlideObject
	x      int
	y      int
	resize bool
mut:
	line    string
	guide_x int = -1
	guide_y int = -1
}

fn is_shape_fence(lang string) bool {
	return lang in ['slide', 'shapes', 'shape', 'vtk']
}

fn slide_shape_lines(lines []string) []int {
	mut indices := []int{}
	mut fence := DeckFence{}
	mut shape_block := false
	for i, line in lines {
		trimmed := line.trim_space()
		was_open := fence.marker != 0
		if !fence.code_line(trimmed) { continue }
		if !was_open {
			shape_block = is_shape_fence(trimmed[fence.width..].trim_space().all_before(' ').to_lower())
		} else if fence.marker != 0 && shape_block {
			indices << i
		}
	}
	return indices
}

fn (layout &WorkspaceLayout) objects(body string, area vtk.Rect) []SlideObject {
	lines := body.split('\n')
	mut objects := []SlideObject{}
	for index, bounds in layout.inline_images {
		line := lines[index] or { continue }
		if !line.trim_space().starts_with('![') { continue }
		objects << SlideObject{
			index:    index
			line:     line
			bounds:   bounds
			handle_x: bounds.x + bounds.w - 1
			handle_y: bounds.y + bounds.h - 1
			is_image: true
		}
	}
	for i in slide_shape_lines(lines) {
		line := lines[i]
		mut bounds := vtk.Rect{}
		mut layer := ImageLayer.normal
		mut is_image := false
		mut end_x, mut end_y := -1, -1
		if image := positioned_image(line, area) {
			bounds = image.bounds
			layer = image.link.layer
			is_image = true
		} else if shape := parse_shape(line, area, slide_accent()) {
			x, y := area.x + shape.a, area.y + shape.b
			bounds = match shape.kind {
				'line' {
					end_x, end_y = area.x + shape.c, area.y + shape.d
					vtk.Rect{math.min(x, end_x), math.min(y, end_y), math.abs(x - end_x) + 1, math.abs(y - end_y) + 1}
				}
				'circle' { vtk.Rect{x - shape.c, y - shape.c, shape.c * 2 + 1, shape.c * 2 + 1} }
				else { vtk.Rect{x, y, shape.c, shape.d} }
			}
		} else {
			continue
		}
		objects << SlideObject{
			index:    i
			line:     line
			bounds:   bounds
			handle_x: if end_x >= 0 { end_x } else { bounds.x + bounds.w - 1 }
			handle_y: if end_y >= 0 { end_y } else { bounds.y + bounds.h - 1 }
			layer:    layer
			is_image: is_image
		}
	}
	return objects
}

fn (deck &Deck) selected_slide_object(body string, area vtk.Rect) ?SlideObject {
	for object in deck.workspace.objects(body, area) {
		if object.index == deck.selected_object { return object }
	}
	return none
}

fn append_object(body string, line string) ObjectEdit {
	text := body.trim_right('\n')
	prefix := if text == '' { '' } else { text + '\n\n' }
	return ObjectEdit{prefix + '```slide\n' + line + '\n```', prefix.count('\n') + 1}
}

fn (object SlideObject) edit(body string, line string) ObjectEdit {
	if line == object.line { return ObjectEdit{body, object.index} }
	if object.line.trim_space().starts_with('![') && line.starts_with('image ') {
		// Put the positioned image outside any enclosing columns fence.
		return append_object(replace_object_line(body, object.index, ''), line)
	}
	return ObjectEdit{replace_object_line(body, object.index, line), object.index}
}

fn (mut deck Deck) apply_object_edit(edit ObjectEdit, mut app vtk.App) {
	deck.replace_slide_body(edit.body, mut app)
	deck.selected_object = edit.index
}

fn replace_object_line(body string, index int, line string) string {
	mut lines := body.split('\n')
	if index < 0 || index >= lines.len { return body }
	if line == '' { lines.delete(index) } else { lines[index] = line }
	return lines.join('\n')
}

fn transform_object(line string, dx int, dy int, resize bool) string {
	prefix, suffix := line.split_once('![') or { line, '' }
	mut fields := prefix.fields()
	if fields.len < 4 { return line }
	kind := fields[0]
	if kind != 'circle' && fields.len < 5 { return line }
	mut coords := []int{cap: 4}
	count := if kind == 'circle' { 3 } else { 4 }
	for offset in 1 .. count + 1 {
		coords << int(strconv.atof64(fields[offset]) or { return line })
	}
	if resize {
		if kind == 'circle' {
			coords[2] = vtk.clamp(coords[2] + if math.abs(dx) >= math.abs(dy) { dx } else { dy }, 1, 50)
		} else if kind == 'line' {
			coords[2] = vtk.clamp(coords[2] + dx, 0, 100)
			coords[3] = vtk.clamp(coords[3] + dy, 0, 100)
		} else {
			coords[2] = vtk.clamp(coords[2] + dx, 1, 100 - coords[0])
			coords[3] = vtk.clamp(coords[3] + dy, 1, 100 - coords[1])
		}
	} else if kind == 'line' {
		move_x := vtk.clamp(dx, -math.min(coords[0], coords[2]), 100 - math.max(coords[0], coords[2]))
		move_y := vtk.clamp(dy, -math.min(coords[1], coords[3]), 100 - math.max(coords[1], coords[3]))
		coords[0] += move_x
		coords[1] += move_y
		coords[2] += move_x
		coords[3] += move_y
	} else {
		coords[0] = vtk.clamp(coords[0] + dx, 0, if kind == 'circle' {
			100
		} else {
			100 - coords[2]
		})
		coords[1] = vtk.clamp(coords[1] + dy, 0, if kind == 'circle' {
			100
		} else {
			100 - coords[3]
		})
	}
	for i, coordinate in coords { fields[i + 1] = coordinate.str() }
	return fields.join(' ') + if suffix == '' { '' } else { ' ![' + suffix }
}

fn (object SlideObject) positioned_line(area vtk.Rect) string {
	if !object.line.trim_space().starts_with('![') { return object.line }
	// Percentages are rounded down when drawing. Round up for the inverse.
	r := object.bounds
	w, h := math.max(1, area.w), math.max(1, area.h)
	x, y := (100 * (r.x - area.x) + w - 1) / w, (100 * (r.y - area.y) + h - 1) / h
	width := math.min(100 - x, (100 * r.w + w - 1) / w)
	height := math.min(100 - y, (100 * r.h + h - 1) / h)
	return 'image ${x} ${y} ${width} ${height} ${object.line}'
}

fn (object SlideObject) transform(area vtk.Rect, dx int, dy int, resize bool) string {
	line := object.positioned_line(area)
	moved := transform_object(line, dx, dy, resize)
	return if moved == line { object.line } else { moved }
}

fn snap_axis(start int, extent int, delta int, targets []int) (int, int) {
	mut best := 2
	mut offset, mut guide := 0, -1
	for target in targets {
		for edge in [start, start + extent / 2, start + extent - 1] {
			gap := target - (edge + delta)
			if math.abs(gap) < best {
				best = math.abs(gap)
				offset, guide = gap, target
			}
		}
	}
	return delta + offset, guide
}

fn (mut drag ObjectDrag) update(e vtk.Event, area vtk.Rect, objects []SlideObject) {
	mut dx, mut dy := e.x - drag.x, e.y - drag.y
	drag.guide_x, drag.guide_y = -1, -1
	if !e.alt && !drag.resize {
		mut xs := [area.x, area.x + area.w / 2, area.x + area.w - 1]
		mut ys := [area.y, area.y + area.h / 2, area.y + area.h - 1]
		for object in objects {
			if object.index == drag.object.index { continue }
			r := object.bounds
			xs << [r.x, r.x + r.w / 2, r.x + r.w - 1]
			ys << [r.y, r.y + r.h / 2, r.y + r.h - 1]
		}
		dx, drag.guide_x = snap_axis(drag.object.bounds.x, drag.object.bounds.w, dx, xs)
		dy, drag.guide_y = snap_axis(drag.object.bounds.y, drag.object.bounds.h, dy, ys)
	}
	drag.line = drag.object.transform(area, int(math.round(100.0 * dx / math.max(1, area.w))),
		int(math.round(100.0 * dy / math.max(1, area.h))), drag.resize)
}

fn workspace_area(c &vtk.Ctl) vtk.Rect {
	return fit_slide(c.content_rect().inset(vtk.Insets{ left: 2, right: 2, top: 1, bottom: 1 }))
}

fn object_at(objects []SlideObject, area vtk.Rect, x int, y int) ?SlideObject {
	if !area.contains(x, y) { return none }
	mut top := -1
	for i, object in objects {
		if object.bounds.contains(x, y) && (top < 0 || int(object.layer) > int(objects[top].layer)
			|| (object.layer == objects[top].layer && object.index > objects[top].index)) {
			top = i
		}
	}
	return objects[top] or { none }
}

fn workspace_context(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut deck := c.context[Deck]() or { return false }
	slide := deck.slides[deck.current] or { return false }
	area := slide_interior(workspace_area(c), true)
	deck.selected_object = -1
	deck.object_drag = none
	app.set_focus(c)
	app.invalidate()
	mut is_image := false
	if object := object_at(deck.workspace.objects(slide.body, area), area, e.x, e.y) {
		deck.selected_object = object.index
		is_image = object.is_image
	}
	if menu := c.context_menu() {
		for mut item in menu.children() {
			if item.data == i64(SlideAction.delete_object) { item.disabled = deck.selected_object < 0 }
			if item.data in [i64(SlideAction.image_rendering), i64(SlideAction.image_layer)] {
				item.disabled = !is_image
			}
		}
	}
	return true
}

fn workspace_mouse(mut c vtk.Ctl, e vtk.Event, mut app vtk.App) bool {
	mut deck := c.context[Deck]() or { return false }
	slide := deck.slides[deck.current] or { return false }
	area := slide_interior(workspace_area(c), true)
	if e.pressed && e.button == .left {
		objects := deck.workspace.objects(slide.body, area)
		if e.motion {
			if mut drag := deck.object_drag {
				drag.update(e, area, objects)
				deck.object_drag = drag
				app.invalidate()
				return true
			}
			return false
		}
		deck.object_drag = none
		app.set_focus(c)
		if object := object_at(objects, area, e.x, e.y) {
			resize := deck.selected_object == object.index && e.x == object.handle_x && e.y == object.handle_y
			deck.selected_object = object.index
			deck.object_drag = ObjectDrag{ object: object, x: e.x, y: e.y, line: object.line, resize: resize }
			return true
		}
		deck.selected_object = -1
		return true
	}
	if !e.pressed && !e.motion {
		drag := deck.object_drag or { return false }
		deck.object_drag = none
		if drag.line != drag.object.line {
			deck.apply_object_edit(drag.object.edit(slide.body, drag.line), mut app)
		}
		app.invalidate()
		return true
	}
	return false
}

fn (mut deck Deck) add_object(line string, mut app vtk.App) {
	slide := deck.slides[deck.current] or { return }
	deck.apply_object_edit(append_object(slide.body, line), mut app)
	deck.set_slide_view(none, mut app)
}

fn (mut deck Deck) delete_object(mut app vtk.App) bool {
	if deck.selected_object < 0 { return false }
	slide := deck.slides[deck.current] or { return false }
	area := slide_interior(workspace_area(deck.canvas), true)
	object := deck.selected_slide_object(slide.body, area) or { return false }
	deck.selected_object = -1
	deck.object_drag = none
	deck.replace_slide_body(replace_object_line(slide.body, object.index, ''), mut app)
	return true
}

fn (mut deck Deck) object_key(e vtk.Event, mut app vtk.App) bool {
	if e.ctrl || e.alt || deck.selected_object < 0 { return false }
	slide := deck.slides[deck.current] or { return false }
	if e.key == int(vtk.Key.escape) {
		deck.selected_object = -1
		deck.object_drag = none
		app.invalidate()
		return true
	}
	if e.key == int(vtk.Key.delete) {
		return deck.delete_object(mut app)
	}
	dx, dy := match e.key {
		int(vtk.Key.left) { -2, 0 }
		int(vtk.Key.right) { 2, 0 }
		int(vtk.Key.up) { 0, -3 }
		int(vtk.Key.down) { 0, 3 }
		else { return false }
	}
	area := slide_interior(workspace_area(deck.canvas), true)
	object := deck.selected_slide_object(slide.body, area) or { return false }
	line := object.transform(area, dx, dy, e.shift)
	if line != object.line { deck.apply_object_edit(object.edit(slide.body, line), mut app) }
	return true
}

fn draw_object_selection(mut screen vtk.Screen, area vtk.Rect, edit ObjectEdit, deck &Deck, drag ?ObjectDrag) {
	clip := screen.set_clip(area)
	defer { screen.restore_clip(clip) }
	if active := drag {
		if active.guide_x >= 0 {
			screen.line(active.guide_x, area.y, active.guide_x, area.y + area.h - 1, `┆`, slide_accent(), slide_background())
		}
		if active.guide_y >= 0 {
			screen.line(area.x, active.guide_y, area.x + area.w - 1, active.guide_y, `┄`, slide_accent(), slide_background())
		}
	}
	for object in deck.workspace.objects(edit.body, area) {
		if object.index == edit.index {
			screen.frame(object.bounds, false, slide_warm(), slide_background())
			screen.put(object.handle_x, object.handle_y, `◆`, slide_warm(), slide_background(), 0)
			return
		}
	}
}

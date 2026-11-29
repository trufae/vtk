module paint

import math

const tool_names = ['Freehand', 'Line', 'Triangle', 'Square', 'Rectangle', 'Circle', 'Ellipse',
	'Polygon', 'Star']
const max_corners = 32
const circle_segments = max_corners * 2

enum ShapeTool {
	freehand
	line
	triangle
	square
	rectangle
	circle
	ellipse
	polygon
	star
}

fn (tool ShapeTool) closed_shape() bool {
	return tool !in [.freehand, .line]
}

struct ShapeVertex {
	x f64
	y f64
}

fn shape_path(mut points []Point, tool ShapeTool, corners int, start Point, end Point) {
	points.clear()
	if start == end { return }
	if tool == .line {
		points << start
		points << end
		return
	}
	mut width := math.abs(end.x - start.x)
	mut height := math.abs(end.y - start.y)
	if tool in [.square, .circle] {
		// Approximate the usual terminal cell aspect ratio of 1:2.
		height = math.min(height, width / 2)
		width = 2 * height
	}
	if width == 0 || height == 0 { return }
	x := if end.x < start.x { start.x - width } else { start.x }
	y := if end.y < start.y { start.y - height } else { start.y }
	if tool in [.square, .rectangle] {
		points << Point{x, y}
		points << Point{x + width, y}
		points << Point{x + width, y + height}
		points << Point{x, y + height}
	} else {
		count := match tool {
			.triangle { 3 }
			.circle, .ellipse { circle_segments }
			.polygon { corners }
			.star { corners * 2 }
			else { return }
		}
		mut vertices := [circle_segments]ShapeVertex{}
		mut min_x, mut max_x, mut min_y, mut max_y := 0.0, 0.0, 0.0, 0.0
		for i in 0 .. count {
			angle := math.tau * i / count
			radius := if tool == .star && i % 2 == 1 { 0.5 } else { 1.0 }
			vertex := ShapeVertex{radius * math.sin(angle), -radius * math.cos(angle)}
			vertices[i] = vertex
			min_x, max_x = math.min(min_x, vertex.x), math.max(max_x, vertex.x)
			min_y, max_y = math.min(min_y, vertex.y), math.max(max_y, vertex.y)
		}
		// Fit the actual vertices to the drag bounds, including for odd-sided shapes.
		for i in 0 .. count {
			vertex := vertices[i]
			point := Point{
				x + int(math.round(width * (vertex.x - min_x) / (max_x - min_x))),
				y + int(math.round(height * (vertex.y - min_y) / (max_y - min_y))),
			}
			if points.len == 0 || points.last() != point { points << point }
		}
	}
	if points.last() != points[0] { points << points[0] }
}

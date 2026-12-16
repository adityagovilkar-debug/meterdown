class_name StreetMarks
extends Node2D
## Things drawn on or over the road that change: traffic lights, the painted route arrows, the
## finishing line, and tyre marks.

const ARROW_GAP := 52.0
const MAX_MARKS := 260

var city: City
var traffic: Traffic
var view := Rect2()
var route := PackedVector2Array()
var route_lift := PackedFloat32Array()     ## how high each route point is (City.route_lift)
var show_goal := false
var goal_point := Vector2.ZERO
var goal_dir := Vector2.RIGHT
var goal_half := 60.0
var marks: Array = []          # [from, to]
var horn_from: Agent           ## set while the horn is down

var _lights := StreetLights.new()
var _upper := UpperArrows.new()
var _arrows: Array = []                    # [point, dir, normal, alpha] on the ground


class StreetLights:
	extends Node2D
	var owner_marks: StreetMarks

	func _draw() -> void:
		var c := owner_marks.city
		if c == null:
			return
		var r := owner_marks.view.grow(60.0)
		for i in c.signals.size():
			var s: Array = c.signals[i]
			if not r.grow(500.0).has_point(Vector2(s[0], s[1])):
				continue
			for a: Array in s[2]:
				var p := Vector2(a[4], a[5])
				if not r.has_point(p):
					continue
				var green := owner_marks.traffic.signal_green(i, int(a[3]))
				draw_rect(Rect2(p + Vector2(0, 1), Vector2(9, 18)), Color(0.07, 0.05, 0.14, 0.35))
				draw_rect(Rect2(p - Vector2(4, 8), Vector2(8, 16)), Color("17181c"))
				draw_circle(p + Vector2(0, -4), 2.6, Color("ff4434") if not green else Color("43201c"))
				draw_circle(p + Vector2(0, 4), 2.6, Color("4dff86") if green else Color("1a3a24"))
				draw_circle(p + Vector2(0, 4 if green else -4), 7.0, Color(0.3, 1.0, 0.5, 0.16) if green else Color(1.0, 0.3, 0.2, 0.18))


## Route arrows up on a flyover, drawn above the deck and leaning with it.
class UpperArrows:
	extends Node2D
	var arrows: Array = []

	func _draw() -> void:
		for a: Array in arrows:
			var p: Vector2 = a[0]
			var dir: Vector2 = a[1]
			var n: Vector2 = a[2]
			draw_polyline(PackedVector2Array([p - dir * 6.0 + n * 7.0, p, p - dir * 6.0 - n * 7.0]), Color(1.0, 0.82, 0.2, a[3]), 3.0)


func setup(c: City, t: Traffic) -> void:
	city = c
	traffic = t
	z_index = 2
	_lights.owner_marks = self
	_lights.z_index = 9
	add_child(_lights)
	_upper.z_as_relative = false
	_upper.z_index = Streets.FLYOVER_Z + 1
	add_child(_upper)


func set_goal(edge: int, along: float) -> void:
	city.locate(edge * 2, along)
	goal_point = city.at_point
	goal_dir = city.at_dir
	goal_half = city.e_width[edge] * 0.5 + city.e_foot[edge]
	show_goal = true


func skid(from: Vector2, to: Vector2, dark := false) -> void:
	marks.append([from, to, dark])
	if marks.size() > MAX_MARKS:
		marks.pop_front()


func _process(_delta: float) -> void:
	_place_arrows()
	queue_redraw()
	_lights.queue_redraw()
	_upper.queue_redraw()


func _draw() -> void:
	for i in marks.size():
		# locked wheels leave black rubber; a slide only scuffs
		var dark: bool = marks[i][2]
		draw_line(marks[i][0], marks[i][1], Color(0.06, 0.05, 0.06, (0.75 if dark else 0.45) * float(i) / marks.size()), 2.8 if dark else 2.0)
	_draw_route()
	if show_goal:
		_draw_goal()
	if horn_from:
		var a := horn_from.dir.angle()
		var t := fposmod(Time.get_ticks_msec() * 0.004, 1.0)
		for k in 3:
			var q := (k + t) / 3.0
			draw_arc(horn_from.pos, 22.0 + q * 70.0, a - 0.42, a + 0.42, 10, Color(1.0, 0.9, 0.6, 0.55 * (1.0 - q)), 2.0)


func _draw_route() -> void:
	for a: Array in _arrows:
		var p: Vector2 = a[0]
		var dir: Vector2 = a[1]
		var n: Vector2 = a[2]
		draw_polyline(PackedVector2Array([p - dir * 6.0 + n * 7.0, p, p - dir * 6.0 - n * 7.0]), Color(1.0, 0.82, 0.2, a[3]), 3.0)


## Where the painted arrows of the route go this frame: on the ground, or up on a deck.
func _place_arrows() -> void:
	_arrows.clear()
	_upper.arrows.clear()
	if route.size() < 2:
		return
	var lifted := route_lift.size() == route.size()
	var flow := fposmod(Time.get_ticks_msec() * 0.045, ARROW_GAP)
	var d := flow + 70.0
	var walked := 0.0
	for i in route.size() - 1:
		var a := route[i]
		var b := route[i + 1]
		var length := a.distance_to(b)
		if length < 0.5:
			continue
		var dir := (b - a) / length
		var n := Vector2(-dir.y, dir.x)
		while d < walked + length:
			var p := a + dir * (d - walked)
			if view.grow(20.0).has_point(p):
				var alpha := 0.62 * clampf((1000.0 - d) / 400.0, 0.0, 1.0)
				var up := lerpf(route_lift[i], route_lift[i + 1], (d - walked) / length) if lifted else 0.0
				if up > 3.0:
					_upper.arrows.append([p + (p - Streets.cam) * (up / (Streets.EYE - up)), dir, n, alpha * 1.2])
				else:
					_arrows.append([p, dir, n, alpha])
			d += ARROW_GAP
		walked += length


func _draw_goal() -> void:
	if not view.grow(200.0).has_point(goal_point):
		return
	var n := Vector2(-goal_dir.y, goal_dir.x)
	var size := 7.0
	var count := int(goal_half * 2.0 / size)
	for row in 3:
		for k in count:
			var p := goal_point + n * (-goal_half + (k + 0.5) * size) + goal_dir * (row - 1) * size
			draw_set_transform(p, goal_dir.angle())
			draw_rect(Rect2(-size / 2, -size / 2, size, size), Color("f4f0e2") if (k + row) % 2 else Color("1a1a1e"))
	draw_set_transform(Vector2.ZERO)
	var pulse := fposmod(Time.get_ticks_msec() * 0.001, 1.2) / 1.2
	draw_arc(goal_point, 30.0 + pulse * 70.0, 0.0, TAU, 48, Color(1.0, 0.75, 0.15, 0.7 * (1.0 - pulse)), 3.0)

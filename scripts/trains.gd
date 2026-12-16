class_name Trains
extends Node2D
## Metro trains running to and fro on their viaducts, high above the traffic.

const EYE := 760.0
const HEIGHT := 84.0
const COACH := 208.0            ## three coaches of 21 m
const SPEED := 190.0
const GAP := 14000.0            ## distance between trains on a line
## Hinjewadi to Shivajinagar, Vanaz to Ramwadi (in two pieces), Pimpri to Swargate.
const COLOURS: Array[Color] = [Color("d8588f"), Color("2f9ab0"), Color("2f9ab0"), Color("7a4aa0")]

var view := Rect2()
var cam := Vector2.ZERO
var _lines: Array = []          # [points, distances, length, colour]


func setup(c: City) -> void:
	z_index = 27
	for i in c.metro.size():
		var pts := PackedVector2Array()
		var raw: Array = c.metro[i]
		for k in range(0, raw.size(), 2):
			pts.append(Vector2(raw[k], raw[k + 1]))
		var along := PackedFloat32Array([0.0])
		for k in range(1, pts.size()):
			along.append(along[k - 1] + pts[k - 1].distance_to(pts[k]))
		_lines.append([pts, along, along[along.size() - 1], COLOURS[i % COLOURS.size()]])


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var t := Time.get_ticks_msec() * 0.001
	var r := view.grow(700.0)
	for l: Array in _lines:
		var length: float = l[2]
		for way in 2:
			var count := maxi(1, int(length / GAP))
			for k in count:
				var s := fposmod(t * SPEED + k * length / count + way * 4000.0, length)
				if way:
					s = length - s
				if r.has_point(_at(l, s)):
					_train(l, s, 1.0 if way else -1.0)


func _at(l: Array, s: float) -> Vector2:
	var along: PackedFloat32Array = l[1]
	var k := clampi(along.bsearch(clampf(s, 0.0, l[2])) - 1, 0, along.size() - 2)
	var pts: PackedVector2Array = l[0]
	return pts[k].lerp(pts[k + 1], (s - along[k]) / maxf(0.01, along[k + 1] - along[k]))


func _lean(p: Vector2, h: float) -> Vector2:
	return p + (p - cam) * (h / (EYE - h))


func _train(l: Array, mid: float, side: float) -> void:
	for car in 3:
		var s0 := mid + (car - 1.5) * COACH + 4.0
		var s1 := s0 + COACH - 8.0
		if s0 < 0.0 or s1 > l[2]:
			continue
		var steps := 4
		for pass_ in 2:
			var h := HEIGHT + pass_ * 12.0
			for k in steps:
				var a := _at(l, lerpf(s0, s1, float(k) / steps))
				var b := _at(l, lerpf(s0, s1, float(k + 1) / steps))
				if a.distance_squared_to(b) < 9.0:
					continue
				var d := (b - a).normalized()
				var n := Vector2(-d.y, d.x)
				a += n * 20.0 * side
				b += n * 20.0 * side
				var rows: Array = [[13.0, Color("3a4148")]] if pass_ == 0 else [[13.0, Color("dfe4e6")], [6.0, Color("c3cacd")]]
				for row: Array in rows:
					var w: float = row[0]
					_slab(PackedVector2Array([_lean(a - n * w, h), _lean(b - n * w, h), _lean(b + n * w, h), _lean(a + n * w, h)]), row[1])
				if pass_ == 1:
					for e: float in [-11.0, 11.0]:
						draw_line(_lean(a + n * e, h), _lean(b + n * e, h), l[3], 3.0)
					if k % 2 == 0:
						var c := a.lerp(b, 0.5)
						_slab(PackedVector2Array([_lean(c - n * 4 - d * 12, h), _lean(c - n * 4 + d * 12, h), _lean(c + n * 4 + d * 12, h), _lean(c + n * 4 - d * 12, h)]), Color("8b949a"))


## Four corners. (draw_colored_polygon gives up on small shapes this far from the origin.)
func _slab(p: PackedVector2Array, c: Color) -> void:
	draw_primitive(p, PackedColorArray([c, c, c, c]), PackedVector2Array())

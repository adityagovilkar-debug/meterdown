class_name CityMap
extends RefCounted
## The map of the whole city as pictures: one overview, and sharper tiles loaded as they are needed.
## Made by _dev/build_city.py into data/map.bin.

const FILE := "res://data/map.bin"
const KEEP := 48

var _f: FileAccess
var _index := PackedInt32Array()
var _far := 100.0          ## world pixels per picture pixel on the overview
var _close := 40.0         ## and on the tiles
var _tile := 512
var _nx := 0
var _ny := 0
var _overview: ImageTexture
var _tiles := {}           # number -> texture, oldest first
var _loads := 0


func _init() -> void:
	_f = FileAccess.open(FILE, FileAccess.READ)
	_far = _f.get_32()
	_close = _f.get_32()
	_tile = _f.get_32()
	_nx = _f.get_32()
	_ny = _f.get_32()
	var n := _f.get_32()
	_index = _f.get_buffer(n * 8).to_int32_array()
	_overview = _read(0)


func _read(i: int) -> ImageTexture:
	_f.seek(_index[i * 2])
	var img := Image.new()
	img.load_png_from_buffer(_f.get_buffer(_index[i * 2 + 1]))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func new_frame() -> void:
	_loads = 0


## Draw the part of the city inside `world` (world pixels) into the box `r`.
func paint(c: CanvasItem, r: Rect2, world: Rect2) -> void:
	var zoom := r.size.x / world.size.x
	var seen := world.intersection(Rect2(Vector2.ZERO, _overview.get_size() * _far))
	if not seen.has_area():
		return
	c.draw_texture_rect_region(_overview, Rect2(r.position + (seen.position - world.position) * zoom, seen.size * zoom), Rect2(seen.position / _far, seen.size / _far))
	if zoom * _far < 1.15:
		return
	var step := _tile * _close
	var lo := Vector2i((world.position / step).floor()).clamp(Vector2i.ZERO, Vector2i(_nx - 1, _ny - 1))
	var hi := Vector2i((world.end / step).floor()).clamp(Vector2i.ZERO, Vector2i(_nx - 1, _ny - 1))
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var t := _tile_at(y * _nx + x + 1)
			if t == null:
				continue
			var box := Rect2(Vector2(x, y) * step, Vector2(t.get_size()) * _close)
			var part := box.intersection(world)
			if part.size.x <= 0.0 or part.size.y <= 0.0:
				continue
			c.draw_texture_rect_region(t, Rect2(r.position + (part.position - world.position) * zoom, part.size * zoom),
				Rect2((part.position - box.position) / _close, part.size / _close))


## The same, turned: world point p lands at the middle of `r` plus (p - mid) turned by -turn, times zoom.
## Anything that would fall outside `r` is cut off.
func paint_turned(c: CanvasItem, r: Rect2, mid: Vector2, zoom: float, turn: float) -> void:
	var box := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var centre := r.get_center()
	var reach := r.size.length() * 0.5 / zoom
	var world := Rect2(mid - Vector2(reach, reach), Vector2(reach, reach) * 2.0)
	var whole := Vector2(_overview.get_size()) * _far
	_turned_piece(c, box, centre, mid, zoom, turn, _overview, Rect2(Vector2.ZERO, whole))
	if zoom * _far < 1.15:
		return
	var step := _tile * _close
	var lo := Vector2i((world.position / step).floor()).clamp(Vector2i.ZERO, Vector2i(_nx - 1, _ny - 1))
	var hi := Vector2i((world.end / step).floor()).clamp(Vector2i.ZERO, Vector2i(_nx - 1, _ny - 1))
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var t := _tile_at(y * _nx + x + 1)
			if t != null:
				_turned_piece(c, box, centre, mid, zoom, turn, t, Rect2(Vector2(x, y) * step, Vector2(t.get_size()) * _close))


## One picture covering `area` of the world, turned onto the screen and cut to `box`.
func _turned_piece(c: CanvasItem, box: PackedVector2Array, centre: Vector2, mid: Vector2, zoom: float, turn: float, tex: Texture2D, area: Rect2) -> void:
	var quad := PackedVector2Array()
	for p: Vector2 in [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]:
		quad.append(centre + (p - mid).rotated(-turn) * zoom)
	for cut: PackedVector2Array in Geometry2D.intersect_polygons(quad, box):
		# drop points on top of each other and slivers: Godot cannot fill those
		var piece := PackedVector2Array()
		for q in cut:
			if piece.is_empty() or q.distance_squared_to(piece[piece.size() - 1]) > 0.01:
				piece.append(q)
		if piece.size() > 1 and piece[0].distance_squared_to(piece[piece.size() - 1]) <= 0.01:
			piece.remove_at(piece.size() - 1)
		if piece.size() < 3 or absf(_area(piece)) < 1.0 or Geometry2D.triangulate_polygon(piece).is_empty():
			continue
		var uvs := PackedVector2Array()
		for q in piece:
			uvs.append((mid + (q - centre).rotated(turn) / zoom - area.position) / area.size)
		c.draw_polygon(piece, PackedColorArray([Color.WHITE]), uvs, tex)


static func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return a * 0.5


func _tile_at(i: int) -> ImageTexture:
	if _tiles.has(i):
		return _tiles[i]
	if i * 2 + 1 >= _index.size() or _loads >= 2:
		return null              # the rest can wait a frame
	_loads += 1
	if _tiles.size() >= KEEP:
		_tiles.erase(_tiles.keys()[0])
	_tiles[i] = _read(i)
	return _tiles[i]

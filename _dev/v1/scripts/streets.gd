class_name Streets
extends Node2D
## Loads and unloads the city around the camera in 100 m squares: painted ground, buildings,
## trees, street furniture and everything solid.

const GROUND := "res://data/ground.bin"
const MARGIN := 420.0          ## how far beyond the screen squares are kept ready
const SOLID_LAYER := 1
const PLAIN := 9.0             ## style number for a flat colour
const WALLS: Array[Color] = [Color("d9cdb4"), Color("e2c98f"), Color("d8a48f"), Color("a9c0c4"), Color("b5c9a8"),
	Color("cfc6ba"), Color("d7b98a"), Color("c7a7a0"), Color("e0d8c8"), Color("9fb2ba")]
const SLABS: Array[Color] = [Color("b9b1a4"), Color("a8a196"), Color("c4b8a3"), Color("b3a08c"), Color("9d9a96"), Color("bfb2a6")]
const TILES: Array[Color] = [Color("a9563a"), Color("b3623f"), Color("96492f"), Color("a1604a")]
const TINS: Array[Color] = [Color("7f97a6"), Color("8c8f90"), Color("4f7fa8"), Color("93a39a"), Color("a08474"), Color("5f9488")]
const SCOOTER_PAINT: Array[String] = ["#c23b34", "#2f3a46", "#dfe2e2", "#3567a3", "#6f7478", "#1f7f86", "#8c2f4a", "#d9a62e"]

var city: City
var ground_mat := ShaderMaterial.new()
var tall_mat := ShaderMaterial.new()
var leaf_mat := ShaderMaterial.new()

var _file: FileAccess
var _nx := 0
var _ny := 0
var _index := PackedInt32Array()
var _blob_start := 0
var _live := {}                 # Vector2i -> Square
var _crowns: ImageTexture


class Square:
	extends Node2D
	var props: PropLayer
	var potholes := PackedVector3Array()      # x, y, radius
	var breakers: Array = []                  # [point, direction, half width]


func setup(c: City) -> void:
	city = c
	ground_mat.shader = preload("res://shaders/ground.gdshader")
	ground_mat.set_shader_parameter("noise", Art.noise())
	tall_mat.shader = preload("res://shaders/tall.gdshader")
	tall_mat.set_shader_parameter("noise", Art.noise())
	leaf_mat.shader = preload("res://shaders/leaf.gdshader")
	_crowns = Art.crowns()
	_file = FileAccess.open(GROUND, FileAccess.READ)
	_file.get_32()
	_nx = _file.get_32()
	_ny = _file.get_32()
	_index = _file.get_buffer(_nx * _ny * 16).to_int32_array()
	_blob_start = 12 + _nx * _ny * 16


func set_camera(center: Vector2, focus: Vector2) -> void:
	tall_mat.set_shader_parameter("cam", center)
	leaf_mat.set_shader_parameter("cam", center)
	leaf_mat.set_shader_parameter("focus", focus)


## Keep the squares around `view` loaded. Builds the nearest missing one each call, or all at once.
func stream(view: Rect2, all_now := false) -> void:
	var r := view.grow(MARGIN)
	var px := float(city.chunk_px)
	var top := Vector2i(_nx - 1, _ny - 1)
	var lo := Vector2i(floori(r.position.x / px), floori(r.position.y / px)).clamp(Vector2i.ZERO, top)
	var hi := Vector2i(floori(r.end.x / px), floori(r.end.y / px)).clamp(Vector2i.ZERO, top)
	var mid := view.get_center() / px - Vector2(0.5, 0.5)
	var pick := Vector2i(-1, -1)
	var pick_d := INF
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var k := Vector2i(x, y)
			if _live.has(k):
				continue
			if all_now:
				_build(k)
			elif mid.distance_squared_to(k) < pick_d:
				pick_d = mid.distance_squared_to(k)
				pick = k
	if pick.x >= 0:
		_build(pick)
	var far := view.grow(MARGIN + 500.0)
	for k: Vector2i in _live.keys():
		if not far.intersects(Rect2(Vector2(k) * px, Vector2(px, px))):
			_live[k].queue_free()
			_live.erase(k)


func square_at(p: Vector2) -> Square:
	return _live.get(Vector2i(floori(p.x / city.chunk_px), floori(p.y / city.chunk_px)))


func _build(k: Vector2i) -> void:
	var sq := Square.new()
	var origin := Vector2(k) * city.chunk_px
	sq.position = origin
	sq.add_child(_ground(k))
	var d: Dictionary = city.chunks.get("%d,%d" % [k.x, k.y], {})
	if not d.is_empty():
		_buildings(sq, d.b, d.w, origin)
		_trees(sq, d.t, origin)
		sq.props = PropLayer.new()
		sq.props.fill(d.p, origin)
		sq.add_child(sq.props)
		for i in range(0, d.h.size(), 3):
			sq.potholes.append(Vector3(d.h[i], d.h[i + 1], d.h[i + 2]))
		for i in range(0, d.k.size(), 5):
			sq.breakers.append([Vector2(d.k[i], d.k[i + 1]), Vector2(d.k[i + 2], d.k[i + 3]), float(d.k[i + 4])])
	add_child(sq)
	_live[k] = sq


func _ground(k: Vector2i) -> MeshInstance2D:
	var i := (k.y * _nx + k.x) * 4
	_file.seek(_blob_start + _index[i])
	var verts := _index[i + 2]
	var inds := _index[i + 3]
	var packed := _file.get_buffer(_index[i + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	# A plain dusty square first, then everything painted over it.
	var px := float(city.chunk_px)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(0, 0), Vector2(px, 0), Vector2(px, px), Vector2(0, px)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if verts > 0:
		var raw := packed.decompress(verts * 16 + inds * 4, FileAccess.COMPRESSION_DEFLATE)
		arrays[Mesh.ARRAY_VERTEX] = raw.slice(0, verts * 8).to_vector2_array()
		arrays[Mesh.ARRAY_TEX_UV] = raw.slice(verts * 8, verts * 16).to_vector2_array()
		arrays[Mesh.ARRAY_INDEX] = raw.slice(verts * 16).to_int32_array()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance2D.new()
	node.mesh = mesh
	node.material = ground_mat
	return node


# --- buildings -------------------------------------------------------------------------------

## Collects coloured shapes, each at a height, into one mesh.
class Builder:
	extends RefCounted
	var pos := PackedVector2Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var ix := PackedInt32Array()

	func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, color: Color, h: float) -> void:
		var n := pos.size()
		pos.append(a)
		pos.append(b)
		pos.append(c)
		pos.append(d)
		color.a = h / 255.0
		for i in 4:
			col.append(color)
			uv.append(Vector2(PLAIN * 8192.0 + 4096.0, 0.0))
		ix.append_array(PackedInt32Array([n, n + 1, n + 2, n, n + 2, n + 3]))

	func box(center: Vector2, half: Vector2, axis: Vector2, color: Color, h: float) -> void:
		var u := axis * half.x
		var v := axis.orthogonal() * half.y
		quad(center - u - v, center + u - v, center + u + v, center - u + v, color, h)

	func disc(center: Vector2, r: float, color: Color, h: float) -> void:
		var n := pos.size()
		color.a = h / 255.0
		for i in 8:
			pos.append(center + Vector2.from_angle(i * TAU / 8.0) * r)
			col.append(color)
			uv.append(Vector2(PLAIN * 8192.0 + 4096.0, 0.0))
		for i in range(1, 7):
			ix.append_array(PackedInt32Array([n, n + i, n + i + 1]))

	func node(mat: Material, z: int) -> MeshInstance2D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_INDEX] = ix
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var m := MeshInstance2D.new()
		m.mesh = mesh
		m.material = mat
		m.z_index = z
		return m


func _buildings(sq: Square, list: Array, water: Array, origin: Vector2) -> void:
	var walls := Builder.new()
	var roofs: Array[Builder] = [Builder.new(), Builder.new(), Builder.new()]
	var edges := PackedVector2Array()
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	for b: Array in list:
		var pts := PackedVector2Array()
		for i in range(3, b.size(), 2):
			pts.append(Vector2(b[i], b[i + 1]) - origin)
		_building(int(b[0]), int(b[1]), int(b[2]), pts, walls, roofs)
		for i in pts.size():
			edges.append(pts[i])
			edges.append(pts[(i + 1) % pts.size()])
	for w: Array in water:
		var n := w.size() / 2
		for i in n:
			var j := (i + 1) % n
			edges.append(Vector2(w[i * 2], w[i * 2 + 1]) - origin)
			edges.append(Vector2(w[j * 2], w[j * 2 + 1]) - origin)
	if not walls.pos.is_empty():
		sq.add_child(walls.node(tall_mat, 20))
	var layer: Array[int] = [21, 23, 24]
	for i in 3:
		if not roofs[i].pos.is_empty():
			sq.add_child(roofs[i].node(tall_mat, layer[i]))
	if not edges.is_empty():
		var body := StaticBody2D.new()
		body.collision_layer = SOLID_LAYER
		body.collision_mask = 0
		var shape := ConcavePolygonShape2D.new()
		shape.segments = edges
		var cs := CollisionShape2D.new()
		cs.shape = shape
		body.add_child(cs)
		sq.add_child(body)


func _building(style: int, floors: int, seed_n: int, pts: PackedVector2Array, walls: Builder, roofs: Array[Builder]) -> void:
	var h := floors * city.floor_px
	var wall := WALLS[seed_n % WALLS.size()]
	var roof := SLABS[seed_n % SLABS.size()]
	match style:
		1:
			wall = [Color("d9cdb4"), Color("e2c98f"), Color("e0d8c8")][seed_n % 3]
			roof = TILES[seed_n % TILES.size()]
		2, 3:
			roof = TINS[seed_n % TINS.size()]
		4:
			wall = Color("8f7a62")
			roof = Color("a08c72")
			h *= 0.8
		5:
			wall = Color("e9d9b6")
			roof = [Color("f1ead9"), Color("e8a33c"), Color("efe0c4")][seed_n % 3]
		6:
			wall = Color("8d7f70")
			roof = Color("b0664a")
		7:
			wall = [Color("8fa6b0"), Color("c8c9c6"), Color("a98f7c")][seed_n % 3]
	var band := roofs[0 if floors <= 2 else (1 if floors <= 4 else 2)]
	var n := pts.size()
	# Walls. The sun is in the north-west, so south and east faces are darker.
	var longest := 0.0
	var axis := Vector2.RIGHT
	var run := 4096.0
	var code := 21.0 if style == 4 or style == 5 else 20.0
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var e := b - a
		var length := e.length()
		if length < 0.5:
			continue
		if length > longest:
			longest = length
			axis = e / length
		var out := Vector2(e.y, -e.x) / length
		var c := wall * (0.78 + 0.20 * out.dot(Vector2(-0.72, -0.69)))
		var k := walls.pos.size()
		walls.pos.append(a)
		walls.pos.append(b)
		walls.pos.append(b)
		walls.pos.append(a)
		c.a = 0.0
		walls.col.append(c)
		walls.col.append(c)
		c.a = h / 255.0
		walls.col.append(c)
		walls.col.append(c)
		var u0 := code * 8192.0 + run
		walls.uv.append(Vector2(u0, 0))
		walls.uv.append(Vector2(u0 + length, 0))
		walls.uv.append(Vector2(u0 + length, h))
		walls.uv.append(Vector2(u0, h))
		walls.ix.append_array(PackedInt32Array([k, k + 1, k + 2, k, k + 2, k + 3]))
		run += length
		if run > 7000.0:
			run = 4096.0
	var tris := Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		return
	# Roof, measured along the building so tiles and sheets line up with it.
	var across := axis.orthogonal()
	var lo := INF
	var hi := -INF
	for p in pts:
		lo = minf(lo, p.dot(across))
		hi = maxf(hi, p.dot(across))
	var ridge := (lo + hi) * 0.5
	var first := band.pos.size()
	var rc := roof
	rc.a = h / 255.0
	for p in pts:
		band.pos.append(p)
		band.col.append(rc)
		band.uv.append(Vector2(style * 8192.0 + 4096.0 + (p - pts[0]).dot(axis), p.dot(across) - ridge))
	for t in tris:
		band.ix.append(first + t)
	if style == 0 or style == 4 or style == 6 or style == 7:
		# parapet, lit on the sunny side
		for i in n:
			var a := pts[i]
			var b := pts[(i + 1) % n]
			var e := (b - a).normalized()
			var inn := Vector2(-e.y, e.x) * 2.0
			band.quad(a, b, b + inn, a + inn, roof.lightened(0.32) if inn.y + inn.x > 0.0 else roof.darkened(0.2), h)
	_roof_things(style, seed_n, pts, tris, axis, h, band)


## Water tanks, stair heads, solar heaters, washing, temple spires: put where the roof is widest.
func _roof_things(style: int, seed_n: int, pts: PackedVector2Array, tris: PackedInt32Array, axis: Vector2, h: float, out: Builder) -> void:
	if style >= 1 and style <= 4:
		return
	var area_of := PackedFloat32Array([0.0, 0.0, 0.0])
	var mid_of := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	for i in range(0, tris.size(), 3):
		var a := pts[tris[i]]
		var b := pts[tris[i + 1]]
		var c := pts[tris[i + 2]]
		var area := absf((b - a).cross(c - a)) * 0.5
		for k in 3:
			if area > area_of[k]:
				area_of.insert(k, area)
				mid_of.insert(k, (a + b + c) / 3.0)
				break
	if style == 5:
		var c := mid_of[0]
		var s := clampf(sqrt(area_of[0]) * 0.30, 5.0, 16.0)
		for k in 6:
			out.box(c, Vector2.ONE * s * (1.0 - k * 0.15), axis, Color("c99a5e").lerp(Color("fff3d6"), k / 5.0), minf(h + 8.0 + k * 7.0, 250.0))
		out.disc(c, 2.2, Color("ff8a1c"), minf(h + 50.0, 250.0))
		return
	if area_of[0] < 260.0:
		return
	var p0 := mid_of[0]
	match seed_n % 4:
		0, 1:
			out.disc(p0 + Vector2(1.5, 1.5), 4.6, Color("26242c"), h + 4.0)
			out.disc(p0, 4.2, Color("3a3a40"), h + 12.0)
			out.disc(p0 - Vector2(0.9, 0.9), 1.8, Color("6a6a72"), h + 13.0)
		2:
			out.box(p0, Vector2(6, 4.5), axis, Color("8a8178"), h + 4.0)
			out.box(p0, Vector2(6, 4.5), axis, Color("d4cab8"), h + 14.0)
		3:
			for k in 3:
				out.box(p0 + axis.orthogonal() * (k - 1) * 4.0, Vector2(6, 1.4), axis, Color("2b3f63"), h + 5.0)
	if area_of[1] > 260.0:
		var p1 := mid_of[1]
		if seed_n % 3 == 0:
			var cloth: Array[Color] = [Color("d8443c"), Color("f0e8d8"), Color("3b78b8"), Color("e8b33a"), Color("7a4a9a")]
			for k in 5:
				out.box(p1 + axis * (k - 2) * 4.2, Vector2(1.7, 2.6), axis, cloth[(k + seed_n) % 5], h + 8.0)
		elif seed_n % 3 == 1:
			out.box(p1, Vector2(6, 5), axis, Color("cfc4b0"), h + 14.0)
			out.disc(p1 + axis * 9.0, 3.6, Color("d9d9d4"), h + 10.0)
	if area_of[2] > 900.0 and seed_n % 2:
		out.box(mid_of[2], Vector2(9, 6), axis, Color("3f78b0"), h + 7.0)


# --- trees -----------------------------------------------------------------------------------

func _trees(sq: Square, list: Array, origin: Vector2) -> void:
	if list.is_empty():
		return
	var out := Builder.new()
	for layer in 2:
		for i in range(0, list.size(), 4):
			var c := Vector2(list[i], list[i + 1]) - origin
			var r: float = list[i + 2] * (1.12 if layer == 0 else 0.86)
			var spin := Vector2.from_angle(float(int(list[i]) % 7)) * r if layer == 0 else Vector2(r, 0)
			var side := spin.orthogonal()
			var n := out.pos.size()
			out.pos.append(c - spin - side)
			out.pos.append(c + spin - side)
			out.pos.append(c + spin + side)
			out.pos.append(c - spin + side)
			var col := Color(0.70, 0.72, 0.80, 30.0 / 255.0) if layer == 0 else Color(1, 1, 1, 46.0 / 255.0)
			var u := float(list[i + 3]) * 0.25
			for q: Vector2 in [Vector2(u, 0), Vector2(u + 0.25, 0), Vector2(u + 0.25, 1), Vector2(u, 1)]:
				out.col.append(col)
				out.uv.append(q)
			out.ix.append_array(PackedInt32Array([n, n + 1, n + 2, n, n + 2, n + 3]))
	var m := out.node(leaf_mat, 22)
	m.texture = _crowns
	m.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sq.add_child(m)


# --- street furniture ------------------------------------------------------------------------

## Parked scooters, carts, stalls, bus stops. Scooters topple if you clip them, and take their
## neighbours with them.
class PropLayer:
	extends Node2D

	const RADIUS: Array[float] = [0.0, 9.0, 8.0, 0.0, 9.0, 3.0, 8.0]
	var items: Array = []           # [kind, position, angle, look, fallen]
	var _topple: Array = []         # [index, delay]

	func _init() -> void:
		z_index = 3
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func fill(list: Array, origin: Vector2) -> void:
		for i in range(0, list.size(), 4):
			items.append([int(list[i]), Vector2(list[i + 1], list[i + 2]) - origin, float(list[i + 3]),
				(int(list[i + 1]) * 7 + int(list[i + 2])) % 97, false])
		set_process(false)

	func _draw() -> void:
		for it: Array in items:
			var look: int = it[3]
			var t: ImageTexture
			match it[0]:
				0:
					var paint := SCOOTER_PAINT[look % SCOOTER_PAINT.size()]
					t = Art.fallen(paint) if it[4] else Art.parked(paint)
				4:
					t = Art.rickshaw(look % 4)
				_:
					t = Art.prop(it[0], look % 4)
			var s := t.get_size() / Art.SS
			draw_set_transform(it[1] + Vector2(2, 2), it[2])
			draw_rect(Rect2(-s * 0.5 + Vector2(1, 1), s - Vector2(2, 2)), Color(0.08, 0.06, 0.14, 0.35))
			draw_set_transform(it[1], it[2])
			draw_texture_rect(t, Rect2(-s * 0.5, s), false)
		for it: Array in items:
			if it[0] == 1 or it[0] == 2:
				draw_set_transform(it[1] + Vector2(-2, -3), it[2])
				draw_texture_rect(Art.umbrella(it[3]), Rect2(-11, -11, 22, 22), false)

	## Knock over any scooter near p (world coordinates). Returns how many it started.
	func bump(p: Vector2, r: float) -> int:
		var hits := 0
		var q := p - global_position
		for i in items.size():
			var it: Array = items[i]
			if it[0] == 0 and not it[4] and q.distance_squared_to(it[1]) < r * r:
				_fall(i)
				hits += 1
		return hits

	func _fall(i: int) -> void:
		items[i][4] = true
		items[i][2] += randf_range(-0.5, 0.5)
		queue_redraw()
		var at: Vector2 = items[i][1]
		for j in items.size():
			if items[j][0] == 0 and not items[j][4] and at.distance_squared_to(items[j][1]) < 130.0:
				_topple.append([j, randf_range(0.07, 0.13)])
		set_process(true)

	func _process(delta: float) -> void:
		for k in range(_topple.size() - 1, -1, -1):
			_topple[k][1] -= delta
			if _topple[k][1] <= 0.0:
				var j: int = _topple[k][0]
				_topple.remove_at(k)
				if not items[j][4]:
					Game.play("clank", randf_range(0.85, 1.2), -9.0)
					_fall(j)
		if _topple.is_empty():
			set_process(false)

	## A stall, cart or parked rickshaw touching the circle at p, as [position, radius], or empty.
	func solid_near(p: Vector2, r: float) -> Array:
		var q := p - global_position
		for it: Array in items:
			var rr := RADIUS[it[0]]
			if rr > 0.0 and q.distance_squared_to(it[1]) < (r + rr) * (r + rr):
				return [it[1] + global_position, rr]
		return []

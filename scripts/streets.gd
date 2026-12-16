class_name Streets
extends Node2D
## Loads and unloads the city around the camera in 100 m squares: painted ground, buildings, trees,
## street furniture and everything solid. A square is read and worked out on another thread, then put
## into the scene in one go, so driving stays smooth. The file comes from _dev/build_city.py.

const SQUARES := "res://data/squares.bin"
const MARGIN := 420.0          ## how far beyond the screen squares are kept ready
const SOLID_LAYER := 1
const DECK_LAYER := 8           ## the parapets of the flyovers, solid only to whoever is up there
const EYE := 760.0              ## how high the camera is, for the lean of tall things (as in the shaders)
static var cam := Vector2.ZERO  ## the middle of the view, for anything that leans with height
const PLAIN := 9.0             ## style number for a flat colour
const METRO_H := 74.0
const SCOOTER_PAINT: Array[String] = ["#c23b34", "#2f3a46", "#dfe2e2", "#3567a3", "#6f7478", "#1f7f86", "#8c2f4a", "#d9a62e"]

## Building styles, as numbered by _dev/tiles.py.
enum Style { TERRACE, TILED, TIN, SHED, STONE, TEMPLE, CIVIC, SHOPS, GLASS, PLAIN_, APARTMENTS, MALL, MOSQUE, CHURCH, HOSPITAL, SCHOOL, COACH }

## Wall colours by neighbourhood, in the order of City.Zone.
const WALLS: Array = [
	["d9cdb4", "cfc6ba", "b8c4b0", "d8b59a"],                                             # wild
	["e2c98f", "d8a48f", "cfa37c", "a9c0c4", "d9cdb4", "c98f72", "b9c7a0", "e0d2ae"],     # peth: old limewash
	["ead9c0", "e6b9a6", "c9d3cf", "efe3cf", "b8664a", "d9c9a0"],                         # camp: cantonment shops
	["f0ebdf", "e6dccb", "dfe6df", "f2e6d0", "cfd9d6", "e9d4c2"],                         # bungalows: white and cream
	["d9cdb4", "e2c98f", "d8a48f", "a9c0c4", "b5c9a8", "cfc6ba", "d7b98a", "c7a7a0", "e0d8c8", "9fb2ba"],
	["efe6d6", "e3d2bb", "d6dde0", "f0e0cf", "c9b8a6", "e8e6e0", "d9a988"],               # towers
	["c9d2d6", "b4bcc2", "dfe3e4", "a9b4ae", "c8c0b4"],                                   # offices
	["7fc0b8", "e9a3b0", "f0cf72", "86aede", "c5d98a", "e8dcc6", "eeb184"],               # villages paint bravely
	["6fa6d0", "8fc0a8", "d98f7a", "e0c478", "9d8fc0", "b5a696"],                         # basti
	["efe8d8", "b96b4e", "d9d2bd", "a8a98c", "f2ead2"],                                   # cantonment
	["b7bec2", "9fb0b8", "c9c4b4", "a6a89e"],                                             # works
]
const SLABS: Array = [
	["b9b1a4", "a8a196", "b3a08c"], ["b9b1a4", "a8a196", "c4b8a3", "b3a08c", "9d9a96"], ["c4b8a3", "bfb2a6", "a8a196"],
	["c9bfae", "bd8f76", "c7c9c2", "b4ada0"], ["b9b1a4", "a8a196", "c4b8a3", "b3a08c", "9d9a96", "bfb2a6"],
	["cfc5b4", "c48d70", "bfc6c6", "d8cebd", "a9a39a"], ["a9adb0", "bcbdb8", "8f979b", "c9c7c0"], ["bdb29e", "a89f90", "c7b291"],
	["a8a196", "9b948b", "b59f87"], ["bfb7a6", "a9a293"], ["a3a5a3", "b0aca2"],
]
const TILES: Array[String] = ["a9563a", "b3623f", "96492f", "a1604a"]
const TINS: Array[String] = ["7f97a6", "8c8f90", "4f7fa8", "93a39a", "a08474", "5f9488"]
const GLASSES: Array[String] = ["5f93a8", "4f7c96", "6ba39c", "7f97a8", "5a7f74", "86a9b8", "a08a6a"]
const POSTERS: Array[String] = ["e8542f", "f0a52a", "2f7fc0", "3c9a5a", "c23a6a", "6a4aa0", "f2d24a", "1f8f96"]

## Heights are drawn in bands, lowest first, so that tall things cover short ones. Trees, flyovers and
## the metro slot in between: [top of the band, layer of its walls, layer of its roofs].
const BANDS: Array = [[36.0, 20, 21], [72.0, 23, 24], [108.0, 26, 27], [255.0, 28, 29]]
const TREE_Z := 22
const FLYOVER_Z := 25
const METRO_Z := 27

var city: City
var ground_mat := ShaderMaterial.new()
var tall_mat := ShaderMaterial.new()
var leaf_mat := ShaderMaterial.new()
var deck_mat := ShaderMaterial.new()

var _path := ""
var _nx := 0
var _ny := 0
var _index := PackedInt32Array()
var _blob_start := 0
var _block := 0                          ## squares a side in one block file (0: the old single file)
var _blocks := {}                        ## Vector2i block -> its bytes, when they came over the network (web)
## In a browser the blocks come over the network, a few at a time, from squares/ beside the page; `--stream URL`
## does the same here, to try it. "" = read them from data/squares/ as usual.
var net_base := ""
var _fetching := {}                      ## Vector2i block -> its HTTPRequest
var _retry := {}                         ## Vector2i block -> when to try again after a failure (ms)
const FETCH_MOST := 4                    ## blocks on their way at once
const KEEP_BLOCKS := 40                  ## blocks kept in memory (each up to 0.8 MB), the furthest go first
var _live := {}                 # Vector2i -> Square
var _crowns: ImageTexture
var _task := -1
var _job: Job


class Square:
	extends Node2D
	var props: PropLayer
	var potholes := PackedVector3Array()      # x, y, radius
	var breakers: Array = []                  # [point, direction, half width]
	var names: Array = []                     # [point, kind, name, Marathi]


## One square, worked out away from the main thread.
class Job:
	extends RefCounted
	var key := Vector2i.ZERO
	var zone := City.Zone.FLATS
	var ground: Array = []
	var lists := {}
	var walls: Array[Builder] = []
	var roofs: Array[Builder] = []
	var trees: Builder
	var flyover: Builder
	var shade: Builder           ## the flyovers' shadows on the ground (and on whoever is under them)
	var metro: Builder
	var solid := PackedVector2Array()
	var upper := PackedVector2Array()
	var bytes := PackedByteArray()      ## the square's packed ground and text, read on the main thread


var riding := false             ## the rickshaw is up on a flyover: decks stay solid round it


func setup(c: City) -> void:
	city = c
	ground_mat.shader = preload("res://shaders/ground.gdshader")
	ground_mat.set_shader_parameter("noise", Art.noise())
	# hills and what covers the ground, from _dev/terrain.py
	var ht := city.height_texture()
	var cv: Array = city.cover_texture()
	if ht and cv[0]:
		ground_mat.set_shader_parameter("heights", ht)
		ground_mat.set_shader_parameter("height_size", Vector2(city.height_cols, city.height_rows))
		ground_mat.set_shader_parameter("height_cell", city.height_cell)
		ground_mat.set_shader_parameter("cover", cv[0])
		ground_mat.set_shader_parameter("cover_cell", cv[1])
		ground_mat.set_shader_parameter("has_terrain", true)
	tall_mat.shader = preload("res://shaders/tall.gdshader")
	tall_mat.set_shader_parameter("noise", Art.noise())
	leaf_mat.shader = preload("res://shaders/leaf.gdshader")
	deck_mat.shader = preload("res://shaders/deck.gdshader")
	deck_mat.set_shader_parameter("noise", Art.noise())
	_crowns = Art.crowns()
	_walls = _palette(WALLS)
	_slabs = _palette(SLABS)
	_path = SQUARES
	var f := FileAccess.open(_path, FileAccess.READ)
	var magic := f.get_buffer(4).get_string_from_ascii()
	_nx = f.get_32()
	_ny = f.get_32()
	# TCS3: an index here and one file per block in data/squares/ (see _dev/split_squares.py); TCS2: all in one
	_block = f.get_32() if magic == "TCS3" else 0
	_index = f.get_buffer(_nx * _ny * 24).to_int32_array()
	_blob_start = 0 if _block > 0 else 12 + _nx * _ny * 24
	var args := OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		net_base = str(JavaScriptBridge.eval("new URL('squares/', document.baseURI).href", true))
	elif "--stream" in args and args.find("--stream") + 1 < args.size():
		net_base = args[args.find("--stream") + 1].trim_suffix("/") + "/"
	if _block == 0:
		net_base = ""


func set_camera(center: Vector2, focus: Vector2) -> void:
	cam = center
	for m: ShaderMaterial in [tall_mat, leaf_mat, deck_mat]:
		m.set_shader_parameter("cam", center)
		m.set_shader_parameter("focus", focus)
	deck_mat.set_shader_parameter("riding", riding)


## Keep the squares around `view` loaded: the nearest missing one at a time, or all at once.
func stream(view: Rect2, all_now := false) -> void:
	if _task >= 0 and (all_now or WorkerThreadPool.is_task_completed(_task)):
		_collect()
	var px := float(city.chunk_px)
	var far := view.grow(MARGIN + 500.0)
	for k: Vector2i in _live.keys():
		if not far.intersects(Rect2(Vector2(k) * px, Vector2(px, px))):
			_live[k].queue_free()
			_live.erase(k)
	if _task >= 0:
		return
	var r := view.grow(MARGIN)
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
			if not _have(k):
				continue                  # its block is still on the way
			if all_now:
				var job := _new_job(k)
				_work(job)
				_place(job)
			elif mid.distance_squared_to(k) < pick_d:
				pick_d = mid.distance_squared_to(k)
				pick = k
	if pick.x >= 0:
		_job = _new_job(pick)
		_task = WorkerThreadPool.add_task(_work.bind(_job))


## Whether square k can be built now; if its block has not come over the network yet, send for it.
func _have(k: Vector2i) -> bool:
	if net_base == "":
		return true
	var i := (k.y * _nx + k.x) * 6
	if _index[i + 1] + _index[i + 4] == 0:
		return true
	var b := Vector2i(k.x / _block, k.y / _block)
	if _blocks.has(b):
		return true
	_fetch(b)
	return false


## Some square in `view` is not drawn yet (on the web: its block is still coming).
func waiting(view: Rect2) -> bool:
	if net_base == "":
		return false
	var px := float(city.chunk_px)
	var top := Vector2i(_nx - 1, _ny - 1)
	var lo := Vector2i(floori(view.position.x / px), floori(view.position.y / px)).clamp(Vector2i.ZERO, top)
	var hi := Vector2i(floori(view.end.x / px), floori(view.end.y / px)).clamp(Vector2i.ZERO, top)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			if not _live.has(Vector2i(x, y)):
				return true
	return false


func _fetch(b: Vector2i) -> void:
	if _fetching.has(b) or _fetching.size() >= FETCH_MOST or Time.get_ticks_msec() < int(_retry.get(b, 0)):
		return
	var req := HTTPRequest.new()
	req.use_threads = false
	req.accept_gzip = false        # the browser has already unpacked what GitHub Pages sends gzipped: unpacking it again fails
	add_child(req)
	_fetching[b] = req
	req.request_completed.connect(_fetched.bind(b, req))
	if req.request(net_base + "%d_%d.bin" % [b.x, b.y]) != OK:
		_failed(b, req)


func _fetched(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, b: Vector2i, req: HTTPRequest) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		push_warning("city block %d_%d: result %d, HTTP %d" % [b.x, b.y, result, code])
		_failed(b, req)
		return
	_fetching.erase(b)
	req.queue_free()
	_blocks[b] = body
	if _blocks.size() > KEEP_BLOCKS:
		# forget the furthest (their squares stay drawn until they go out of range anyway)
		var me := cam / (float(city.chunk_px) * _block)
		var worst := b
		var worst_d := -1.0
		for k: Vector2i in _blocks:
			var d := me.distance_squared_to(Vector2(k) + Vector2(0.5, 0.5))
			if d > worst_d:
				worst_d = d
				worst = k
		_blocks.erase(worst)


func _failed(b: Vector2i, req: HTTPRequest) -> void:
	_fetching.erase(b)
	req.queue_free()
	_retry[b] = Time.get_ticks_msec() + 2000


## Square k's packed ground and its text, one after the other.
func _bytes(k: Vector2i, i: int) -> PackedByteArray:
	var n := _index[i + 1] + _index[i + 4]
	if n == 0:
		return PackedByteArray()
	if _block == 0:
		var one := FileAccess.open(_path, FileAccess.READ)
		one.seek(_blob_start + _index[i])
		return one.get_buffer(n)
	var b := Vector2i(k.x / _block, k.y / _block)
	if _blocks.has(b):
		return (_blocks[b] as PackedByteArray).slice(_index[i], _index[i] + n)
	var f := FileAccess.open("res://data/squares/%d_%d.bin" % [b.x, b.y], FileAccess.READ)
	if f == null:
		return PackedByteArray()
	f.seek(_index[i])
	return f.get_buffer(n)


func _new_job(k: Vector2i) -> Job:
	var j := Job.new()
	j.key = k
	j.bytes = _bytes(k, (k.y * _nx + k.x) * 6)
	j.zone = city.zone_at((Vector2(k) + Vector2(0.5, 0.5)) * city.chunk_px)
	return j


func _collect() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if not _live.has(_job.key):
		_place(_job)
	_job = null


func stop() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func square_at(p: Vector2) -> Square:
	return _live.get(Vector2i(floori(p.x / city.chunk_px), floori(p.y / city.chunk_px)))


func squares() -> Array:
	return _live.values()


## Runs on a worker thread: reads the file and fills the job, touching nothing else.
func _work(job: Job) -> void:
	var i := (job.key.y * _nx + job.key.x) * 6
	var packed := job.bytes.slice(0, _index[i + 1])
	var text := job.bytes.slice(_index[i + 1])
	var verts := _index[i + 2]
	var inds := _index[i + 3]
	if verts > 0:
		var raw := packed.decompress(verts * 16 + inds * 4, FileAccess.COMPRESSION_DEFLATE)
		job.ground = [raw.slice(0, verts * 8).to_vector2_array(), raw.slice(verts * 8, verts * 16).to_vector2_array(), raw.slice(verts * 16).to_int32_array()]
	if _index[i + 5] > 0:
		job.lists = JSON.parse_string(text.decompress(_index[i + 5], FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())
	for k in BANDS.size():
		job.walls.append(Builder.new())
		job.roofs.append(Builder.new())
	_buildings(job)
	_tall_things(job)
	_decks(job)
	_trees(job)
	# crash barriers along the highway are as solid as the river bank
	for g: Array in job.lists.get("g", []):
		for k in range(0, g.size() - 3, 2):
			job.solid.append(Vector2(g[k], g[k + 1]))
			job.solid.append(Vector2(g[k + 2], g[k + 3]))
	# up on the flyovers: the parapets
	for g: Array in job.lists.get("u", []):
		for k in range(0, g.size() - 3, 2):
			job.upper.append(Vector2(g[k], g[k + 1]))
			job.upper.append(Vector2(g[k + 2], g[k + 3]))
	for w: Array in job.lists.get("w", []):
		var n := w.size() / 2
		for k in n:
			var j := (k + 1) % n
			job.solid.append(Vector2(w[k * 2], w[k * 2 + 1]))
			job.solid.append(Vector2(w[j * 2], w[j * 2 + 1]))


func _place(job: Job) -> void:
	var sq := Square.new()
	var origin := Vector2(job.key) * city.chunk_px
	sq.position = origin
	sq.add_child(_ground(job.ground))
	for k in BANDS.size():
		for pair: Array in [[job.walls[k], BANDS[k][1]], [job.roofs[k], BANDS[k][2]]]:
			if not pair[0].pos.is_empty():
				sq.add_child(pair[0].node(tall_mat, pair[1]))
	if not job.trees.pos.is_empty():
		var m := job.trees.node(leaf_mat, TREE_Z)
		m.texture = _crowns
		m.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sq.add_child(m)
	if not job.flyover.pos.is_empty():
		sq.add_child(job.shade.node(deck_mat, FLYOVER_Z - 1))
		sq.add_child(job.flyover.node(deck_mat, FLYOVER_Z))
	if not job.metro.pos.is_empty():
		sq.add_child(job.metro.node(deck_mat, METRO_Z))
	for pair: Array in [[job.solid, SOLID_LAYER], [job.upper, DECK_LAYER]]:
		if pair[0].is_empty():
			continue
		var body := StaticBody2D.new()
		body.collision_layer = pair[1]
		body.collision_mask = 0
		var shape := ConcavePolygonShape2D.new()
		shape.segments = pair[0]
		var cs := CollisionShape2D.new()
		cs.shape = shape
		body.add_child(cs)
		sq.add_child(body)
	sq.props = PropLayer.new()
	sq.props.fill(job.lists.get("p", []))
	sq.add_child(sq.props)
	var h: Array = job.lists.get("h", [])
	for i in range(0, h.size(), 3):
		sq.potholes.append(Vector3(h[i] + origin.x, h[i + 1] + origin.y, h[i + 2]))
	var b: Array = job.lists.get("k", [])
	for i in range(0, b.size(), 5):
		sq.breakers.append([Vector2(b[i], b[i + 1]) + origin, Vector2(b[i + 2], b[i + 3]), float(b[i + 4])])
	for n: Array in job.lists.get("n", []):
		sq.names.append([Vector2(n[0], n[1]) + origin, int(n[2]), n[3], n[4] if n.size() > 4 else ""])
	add_child(sq)
	_live[job.key] = sq


func _ground(g: Array) -> MeshInstance2D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	# A plain dusty square first, then everything painted over it.
	var px := float(city.chunk_px)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(0, 0), Vector2(px, 0), Vector2(px, px), Vector2(0, px)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if not g.is_empty():
		arrays[Mesh.ARRAY_VERTEX] = g[0]
		arrays[Mesh.ARRAY_TEX_UV] = g[1]
		arrays[Mesh.ARRAY_INDEX] = g[2]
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

	## Any four corners with their own heights, style and run: the general case.
	func face(p: Array, h: Array, color: Color, style: float, u0: float, u1: float, v0: float, v1: float) -> void:
		var n := pos.size()
		for i in 4:
			pos.append(p[i])
			color.a = h[i] / 255.0
			col.append(color)
		var base := style * 8192.0 + 4096.0
		uv.append(Vector2(base + u0, v0))
		uv.append(Vector2(base + u1, v0))
		uv.append(Vector2(base + u1, v1))
		uv.append(Vector2(base + u0, v1))
		ix.append_array(PackedInt32Array([n, n + 1, n + 2, n, n + 2, n + 3]))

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


static var _walls: Array = []
static var _slabs: Array = []


static func _palette(sets: Array) -> Array:
	var out := []
	for s: Array in sets:
		var c := PackedColorArray()
		for hex: String in s:
			c.append(Color(hex))
		out.append(c)
	return out


## Drawn height of a building. Storeys above the fifth are squeezed, so towers do not hide the street.
func drawn_height(floors: int) -> float:
	return city.floor_px * mini(floors, 5) + 10.0 * maxi(0, floors - 5)


static func _band(h: float) -> int:
	for k in BANDS.size():
		if h <= BANDS[k][0]:
			return k
	return BANDS.size() - 1


func _buildings(job: Job) -> void:
	var list: Array = job.lists.get("b", [])
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	for b: Array in list:
		var pts := PackedVector2Array()
		for i in range(3, b.size(), 2):
			pts.append(Vector2(b[i], b[i + 1]))
		_building(job, int(b[0]), int(b[1]), int(b[2]), pts)
		for i in pts.size():
			job.solid.append(pts[i])
			job.solid.append(pts[(i + 1) % pts.size()])


func _building(job: Job, style: int, floors: int, look: int, pts: PackedVector2Array) -> void:
	var h := drawn_height(floors)
	var mine: PackedColorArray = _walls[job.zone]
	var wall := mine[look % mine.size()]
	mine = _slabs[job.zone]
	var roof := mine[(look / 7) % mine.size()]
	var cover := style                   # how the roof is painted in tall.gdshader
	var skin := 20.0                     # and the walls
	match style:
		Style.TILED:
			roof = Color(TILES[look % TILES.size()])
		Style.TIN:
			roof = Color(TINS[look % TINS.size()])
			if job.zone == City.Zone.BASTI and look % 3 == 0:
				roof = Color("3f78b0")       # blue tarpaulin
		Style.SHED:
			roof = Color(TINS[look % TINS.size()]).lightened(0.12)
			wall = Color("b7bec2")
			skin = 21.0
		Style.STONE:
			wall = Color("8f7a62")
			roof = Color("a08c72")
			h *= 0.8
			skin = 21.0
		Style.TEMPLE:
			wall = Color("e9d9b6")
			roof = [Color("f1ead9"), Color("dda862"), Color("efe0c4")][look % 3]
			skin = 21.0
		Style.CIVIC:
			wall = Color("8d7f70") if look % 2 else Color("b7745a")
			roof = Color("b0664a")
		Style.TERRACE:
			# waterproofing comes in whatever colour the contractor had left
			match look % 13:
				5: roof = Color("a8604a")
				9: roof = Color("dcdfda")
				11: roof = Color("7f9a78")
				12: roof = Color("8fa3ad")
		Style.SHOPS:
			wall = [Color("8fa6b0"), Color("c8c9c6"), Color("a98f7c")][look % 3]
		Style.GLASS:
			wall = Color(GLASSES[look % GLASSES.size()])
			roof = Color("a9adb0").lerp(roof, 0.4)
			skin = 22.0
		Style.APARTMENTS:
			skin = 23.0
		Style.MALL:
			wall = [Color("d9d4cb"), Color("c9b9a4"), Color("b9c2c9")][look % 3]
			roof = Color("bdbfbd")
			skin = 25.0
		Style.MOSQUE:
			wall = Color("eef0e8")
			roof = Color("e8ebe2")
			cover = 5
			skin = 21.0
		Style.CHURCH:
			wall = Color("e9ddc6") if look % 2 else Color("a8604a")
			roof = Color("a9563a")
			cover = 1
			skin = 21.0
		Style.HOSPITAL:
			wall = Color("e9eeee")
			roof = Color("d3d8d6")
			cover = 0
		Style.SCHOOL:
			wall = [Color("f0d58a"), Color("e8b9a0"), Color("d9e0c8")][look % 3]
			cover = 0
		Style.COACH:
			wall = Color("2f5f9e") if look % 3 else Color("b03a34")
			roof = Color("9aa3a8")
			h = 13.0
			skin = 26.0
	var n := pts.size()
	var longest := 0.0
	var axis := Vector2.RIGHT
	var run := 0.0
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var length := a.distance_to(b)
		if length < 0.5:
			continue
		if length > longest:
			longest = length
			axis = (b - a) / length
		_wall(job, a, b, 0.0, h, wall, skin, run)
		run += length
		if run > 3000.0:
			run = 0.0
	var tris := Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		return
	# Roof, measured along the building so tiles and sheets line up with it.
	var band := job.roofs[_band(h)]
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
		band.uv.append(Vector2(cover * 8192.0 + 4096.0 + (p - pts[0]).dot(axis), p.dot(across) - ridge))
	for t in tris:
		band.ix.append(first + t)
	if not style in [Style.TILED, Style.TIN, Style.SHED, Style.TEMPLE, Style.CHURCH, Style.COACH]:
		# parapet, lit on the sunny side
		for i in n:
			var a := pts[i]
			var b := pts[(i + 1) % n]
			var e := (b - a).normalized()
			var inn := Vector2(-e.y, e.x) * 2.0
			band.quad(a, b, b + inn, a + inn, roof.lightened(0.32) if inn.y + inn.x > 0.0 else roof.darkened(0.2), h)
	_roof_things(style, look, floors, pts, tris, axis, h, band)
	if style in [Style.TERRACE, Style.SHOPS, Style.GLASS, Style.APARTMENTS, Style.MALL, Style.HOSPITAL, Style.SCHOOL]:
		_roof_clutter(style, look, job.zone, pts, tris, axis, h, band)


## One wall from a to b between two heights, cut where the height bands meet. The sun is in the
## north-west, so south and east faces are darker.
func _wall(job: Job, a: Vector2, b: Vector2, from: float, to: float, color: Color, skin: float, run: float) -> void:
	var e := b - a
	var length := e.length()
	var out := Vector2(e.y, -e.x) / length
	var c := color * (0.78 + 0.20 * out.dot(Vector2(-0.72, -0.69)))
	var low := 0.0
	for k in BANDS.size():
		var top: float = BANDS[k][0]
		var h0 := maxf(low, from)
		var h1 := minf(top, to)
		low = top
		if h1 > h0:
			job.walls[k].face([a, b, b, a], [h0, h0, h1, h1], c, skin, run, run + length, h0, h1)


## A plain column: pillar, crane mast, minaret.
func _post(job: Job, c: Vector2, half: Vector2, axis: Vector2, from: float, to: float, color: Color, skin := 21.0) -> void:
	var u := axis * half.x
	var v := axis.orthogonal() * half.y
	var p: Array[Vector2] = [c - u + v, c + u + v, c + u - v, c - u - v]
	for i in 4:
		_wall(job, p[i], p[(i + 1) % 4], from, to, color, skin, 0.0)


## Water tanks, stair heads, solar heaters, washing, spires, domes: put where the roof is widest.
func _roof_things(style: int, look: int, floors: int, pts: PackedVector2Array, tris: PackedInt32Array, axis: Vector2, h: float, out: Builder) -> void:
	if style == Style.TIN or style == Style.SHED or style == Style.STONE or style == Style.COACH or (style == Style.TILED and look % 5):
		return
	var area_of := PackedFloat32Array([0.0, 0.0, 0.0])
	var mid_of := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var total := 0.0
	for i in range(0, tris.size(), 3):
		var a := pts[tris[i]]
		var b := pts[tris[i + 1]]
		var c := pts[tris[i + 2]]
		var area := absf((b - a).cross(c - a)) * 0.5
		total += area
		for k in 3:
			if area > area_of[k]:
				area_of.insert(k, area)
				mid_of.insert(k, (a + b + c) / 3.0)
				break
	var p0 := mid_of[0]
	var p1 := mid_of[1]
	var side := axis.orthogonal()
	match style:
		Style.TEMPLE:
			var s := clampf(sqrt(area_of[0]) * 0.40, 5.0, 30.0)
			var paint: Array = [["b8834a", "fff3d6"], ["c2553a", "ffd9a0"], ["d8d2c4", "ffffff"], ["e0862c", "ffe9b0"]][look % 4]
			for k in 9:
				# the corners step in as it climbs
				var w := s * (1.0 - k * 0.1)
				var tint := Color(paint[0]).lerp(Color(paint[1]), k / 8.0)
				out.box(p0, Vector2(w, w * 0.72), axis, tint.darkened(0.10 if k % 2 else 0.0), minf(h + 6.0 + k * 6.0, 248.0))
				out.box(p0, Vector2(w * 0.72, w), axis, tint, minf(h + 6.5 + k * 6.0, 249.0))
			out.disc(p0, 2.6, Color("ffc229"), minf(h + 62.0, 250.0))
			out.box(p0 + axis * 5.0, Vector2(5.0, 1.8), axis, Color("ff7a1a"), minf(h + 70.0, 250.0))
			if area_of[1] > 700.0:
				# the hall in front, with its own little dome
				for k in 4:
					out.disc(p1, 9.0 - k * 2.2, Color(paint[0]).lerp(Color(paint[1]), k / 3.0), h + 3.0 + k * 3.0)
			return
		Style.MOSQUE:
			var s := clampf(sqrt(area_of[0]) * 0.34, 6.0, 22.0)
			for k in 6:
				out.disc(p0, s * cos(k * 0.26), Color("2f7a55").lerp(Color("8fd0a8"), k / 5.0), minf(h + k * s * 0.22, 250.0))
			out.disc(p0, 1.6, Color("f0d27a"), minf(h + s * 1.5, 250.0))
			for i in pts.size():
				if i < 4:
					var c := pts[i].lerp(p0, 0.12)
					for k in 4:
						out.disc(c, 3.6 - k * 0.5, Color("e3e8dc").lerp(Color("ffffff"), k / 3.0), h + 8.0 + k * 9.0)
					out.disc(c, 2.0, Color("2f7a55"), h + 40.0)
			return
		Style.CHURCH:
			out.box(p0, Vector2(6, 6), axis, Color("8f4a34"), h + 8.0)
			out.box(p0, Vector2(5, 5), axis, Color("b9694c"), h + 24.0)
			out.box(p0, Vector2(6.5, 1.3), axis, Color("fbf6e8"), h + 32.0)
			out.box(p0 + axis * 1.6, Vector2(1.3, 4.0), axis, Color("fbf6e8"), h + 32.0)
			return
		Style.HOSPITAL:
			if area_of[0] > 500.0:
				var s := clampf(sqrt(area_of[0]) * 0.26, 6.0, 20.0)
				out.box(p0, Vector2(s * 1.25, s * 1.25), axis, Color("f6f8f6"), h + 1.0)
				out.box(p0, Vector2(s, s * 0.34), axis, Color("2f9e6a"), h + 1.0)
				out.box(p0, Vector2(s * 0.34, s), axis, Color("2f9e6a"), h + 1.0)
				p0 = p1
		Style.SCHOOL:
			out.box(p0, Vector2(1.0, 1.0), axis, Color("e8e8e8"), h + 34.0)
			for k in 3:
				out.box(p0 + axis * 6.0 + side * (k - 1) * 2.4, Vector2(5.0, 1.2), axis, [Color("ff9933"), Color("ffffff"), Color("2f8a3a")][k], h + 34.0)
			p0 = p1
		Style.MALL:
			var s := clampf(sqrt(area_of[0]) * 0.32, 8.0, 46.0)
			out.box(p0, Vector2(s, s * 0.35), axis, Color("5f8fa8"), h + 3.0)
			for k in 4:
				out.box(p0 + axis * s * (k - 1.5) * 0.5, Vector2(1.2, s * 0.35), axis, Color("dfe8ea"), h + 4.0)
			out.box(p1, Vector2(s * 0.6, 5.0), axis, Color(POSTERS[look % POSTERS.size()]), h + 16.0)
			p0 = p1 + side * 14.0
	if area_of[0] < 260.0:
		return
	if style == Style.GLASS or (style == Style.SHOPS and look % 2):
		# air conditioning plant, and a helipad on the proud ones
		if style == Style.GLASS and floors >= 8 and look % 3 == 0 and area_of[0] > 1500.0:
			out.disc(p0, 17.0, Color("e8e6da"), h + 1.0)
			out.disc(p0, 14.5, Color("7d8588"), h + 1.0)
			out.box(p0 - side * 5.0, Vector2(6.5, 1.5), axis, Color("f2d24a"), h + 1.0)
			out.box(p0 + side * 5.0, Vector2(6.5, 1.5), axis, Color("f2d24a"), h + 1.0)
			out.box(p0, Vector2(1.5, 5.0), axis, Color("f2d24a"), h + 1.0)
			p0 = p1
		for k in 4:
			var c := p0 + axis * (k - 1.5) * 9.5
			out.box(c, Vector2(4.0, 4.6), axis, Color("7f878b"), h + 3.0)
			out.box(c, Vector2(4.0, 4.6), axis, Color("ccd2d3"), h + 9.0)
			out.disc(c, 2.9, Color("3c4448"), h + 9.5)
		if area_of[1] > 900.0:
			out.box(p1, Vector2(13, 9), axis, Color("8d9396"), h + 4.0)
			out.box(p1, Vector2(13, 9), axis, Color("d9dcdb"), h + 15.0)
		return
	if style == Style.APARTMENTS:
		out.box(p0, Vector2(10, 7), axis, Color("8a8178"), h + 4.0)
		out.box(p0, Vector2(10, 7), axis, Color("e3dccd"), h + 17.0)
		for k in 2:
			out.disc(p0 + axis * (4.5 if k else -4.5), 3.4, Color("33343a"), h + 23.0)
			out.disc(p0 + axis * (4.5 if k else -4.5) - Vector2(0.8, 0.8), 1.5, Color("6a6a72"), h + 24.0)
		if area_of[1] > 700.0:
			if look % 7 == 0:
				for k in 6:
					out.disc(p1 + Vector2.from_angle(k * 1.1) * 8.0, 4.6, Color("4f7a3a") if k % 2 else Color("6f9a48"), h + 5.0)
			else:
				for k in 4:
					out.box(p1 + axis * (k - 1.5) * 6.0, Vector2(2.4, 8.0), axis, Color("24385c"), h + 5.0)
					out.box(p1 + axis * ((k - 1.5) * 6.0 - 1.9), Vector2(0.5, 8.0), axis, Color("9fb4c8"), h + 5.0)
		return
	match look % 4:
		0, 1:
			out.disc(p0 + Vector2(1.5, 1.5), 4.6, Color("26242c"), h + 4.0)
			out.disc(p0, 4.2, Color("3a3a40"), h + 12.0)
			out.disc(p0 - Vector2(0.9, 0.9), 1.8, Color("6a6a72"), h + 13.0)
		2:
			out.box(p0, Vector2(6, 4.5), axis, Color("8a8178"), h + 4.0)
			out.box(p0, Vector2(6, 4.5), axis, Color("d4cab8"), h + 14.0)
		3:
			for k in 3:
				out.box(p0 + side * (k - 1) * 4.0, Vector2(6, 1.4), axis, Color("2b3f63"), h + 5.0)
	if area_of[1] > 260.0:
		match look % 5:
			0, 3:
				var cloth: Array[Color] = [Color("d8443c"), Color("f0e8d8"), Color("3b78b8"), Color("e8b33a"), Color("7a4a9a"), Color("5fa86a")]
				for k in 5:
					out.box(p1 + axis * (k - 2) * 4.2, Vector2(1.7, 2.6), axis, cloth[(k + look) % 6], h + 8.0)
			1:
				out.box(p1, Vector2(6, 5), axis, Color("cfc4b0"), h + 14.0)
				out.disc(p1 + axis * 9.0, 3.6, Color("d9d9d4"), h + 10.0)
			2:
				# papad and chillies drying on an old sari
				out.box(p1, Vector2(8, 6), axis, Color("d9b0c0") if look % 2 else Color("e6dcc2"), h + 1.0)
				for k in 8:
					out.disc(p1 + axis * ((k % 4) - 1.5) * 3.8 + side * (2.6 if k > 3 else -2.6), 1.4, Color("f4ead0") if look % 2 else Color("b8322a"), h + 1.5)
	if area_of[2] > 900.0 and look % 2:
		out.box(mid_of[2], Vector2(9, 6), axis, Color("3f78b0") if look % 3 else Color("3f8f6a"), h + 7.0)


## A large flat roof collects things.
func _roof_clutter(style: int, look: int, zone: City.Zone, pts: PackedVector2Array, tris: PackedInt32Array, axis: Vector2, h: float, out: Builder) -> void:
	var big := PackedFloat32Array()
	var total := 0.0
	for i in range(0, tris.size(), 3):
		total += absf((pts[tris[i + 1]] - pts[tris[i]]).cross(pts[tris[i + 2]] - pts[tris[i]])) * 0.5
		big.append(total)
	if total < 3800.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = look * 7919 + pts.size()
	var glassy := style == Style.GLASS or style == Style.MALL or style == Style.HOSPITAL
	var cafe := not glassy and look % 8 == 4 and (zone in [City.Zone.OFFICE, City.Zone.TOWERS, City.Zone.CAMP, City.Zone.BUNGALOW])
	var put := PackedVector2Array()
	var side := axis.orthogonal()
	var n := pts.size()
	for tries in mini(26, 4 + int(total / 1100.0)):
		var t := big.bsearch(rng.randf() * total) * 3
		if t + 2 >= tris.size():
			continue
		var u := rng.randf()
		var v := rng.randf()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var p := pts[tris[t]] + (pts[tris[t + 1]] - pts[tris[t]]) * u + (pts[tris[t + 2]] - pts[tris[t]]) * v
		var ok := true
		for q in put:
			if q.distance_squared_to(p) < 620.0:
				ok = false
				break
		for i in n:
			if ok and Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % n]).distance_squared_to(p) < 170.0:
				ok = false
		if not ok:
			continue
		put.append(p)
		var kind := rng.randi() % 10
		if cafe:
			# a rooftop café: umbrellas, and people paying three hundred for coffee
			var gay := Color(POSTERS[(look + kind) % POSTERS.size()])
			out.disc(p + Vector2(1.5, 1.5), 8.0, Color("6f675c"), h + 1.0)
			out.disc(p, 8.0, gay, h + 12.0)
			out.disc(p, 5.0, gay.lightened(0.35), h + 13.0)
			out.disc(p, 2.0, gay, h + 14.0)
		elif glassy:
			if kind < 5:
				for k in 2 + kind % 2:
					var c := p + axis * (k - 0.8) * 8.0
					out.box(c, Vector2(3.4, 4.2), axis, Color("7f878b"), h + 3.0)
					out.box(c, Vector2(3.4, 4.2), axis, Color("cdd3d4"), h + 8.0)
					out.disc(c, 2.4, Color("3c4448"), h + 8.5)
			elif kind < 8:
				for k in 3:
					out.box(p + side * (k - 1) * 5.0, Vector2(9.0, 1.9), axis, Color("24385c"), h + 4.0)
					out.box(p + side * ((k - 1) * 5.0 - 1.4), Vector2(9.0, 0.5), axis, Color("9fb4c8"), h + 4.0)
			else:
				out.box(p, Vector2(11.0, 1.6), axis, Color("a9aeb0"), h + 5.0)
				out.box(p + axis * 9.0, Vector2(1.6, 8.0), axis, Color("a9aeb0"), h + 5.0)
		else:
			match kind:
				0, 1, 2:
					var tank: Color = [Color("33343a"), Color("2f6fb0"), Color("e6e6de")][kind]
					out.disc(p + Vector2(1.5, 1.5), 4.4, Color("55504a"), h + 2.0)
					out.disc(p, 4.1, tank, h + 10.0)
					out.disc(p - Vector2(0.9, 0.9), 1.8, tank.lightened(0.3), h + 11.0)
				3, 4:
					var cloth: Array[Color] = [Color("d8443c"), Color("f0e8d8"), Color("3b78b8"), Color("e8b33a"), Color("7a4a9a"), Color("5fa86a"), Color("e89ab0")]
					for k in 6:
						out.box(p + axis * (k - 2.5) * 4.0, Vector2(1.6, 2.0 + (k * 5 + look) % 3), axis, cloth[(k * 3 + look) % 7], h + 7.0)
				5:
					for k in 3:
						out.box(p + side * (k - 1) * 4.0, Vector2(6, 1.4), axis, Color("2b3f63"), h + 5.0)
					out.box(p + axis * 7.5, Vector2(1.4, 5.0), axis, Color("e6e6de"), h + 7.0)
				6:
					for k in 5:
						out.disc(p + axis * (k - 2) * 4.4, 2.0, Color("a8553a"), h + 2.0)
						out.disc(p + axis * (k - 2) * 4.4, 1.6, Color("5f9a44") if k % 2 else Color("78b050"), h + 5.0)
				7:
					out.box(p, Vector2(6, 5), axis, Color("8a8178"), h + 3.0)
					out.box(p, Vector2(6, 5), axis, Color("d9cfbc"), h + 14.0)
					out.box(p + axis * 2.0, Vector2(3.4, 4.0), axis, Color("c1b6a2"), h + 14.5)
				8:
					out.disc(p + Vector2(1, 1), 3.4, Color("8a8a88"), h + 3.0)
					out.disc(p, 3.4, Color("e8e8e2"), h + 7.0)
					out.disc(p, 0.8, Color("55555a"), h + 9.0)
				9:
					# mattresses out in the sun
					for k in 2:
						out.box(p + side * (k * 8.0 - 4.0), Vector2(7.0, 3.2), axis, [Color("e8a0a8"), Color("8fb4d8"), Color("f0e0b0")][(look + k) % 3], h + 2.0)
						out.box(p + side * (k * 8.0 - 4.0), Vector2(7.0, 0.5), axis, Color("ffffff"), h + 2.2)


# --- pillars, cranes, hoardings, lamps, cables --------------------------------------------------

func _tall_things(job: Job) -> void:
	var c: Array = job.lists.get("c", [])
	for i in range(0, c.size(), 7):
		var at := Vector2(c[i + 1], c[i + 2])
		var dir := Vector2(c[i + 3], c[i + 4])
		var n := dir.orthogonal()
		var size: float = c[i + 5]
		var look := int(c[i + 6])
		match int(c[i]):
			0:
				_post(job, at, Vector2(size, size), dir, 0.0, look, Color("c2beb4"))
			1:
				_post(job, at, Vector2(4, 4), dir, 0.0, 190.0, Color("d9a02a"))
				var top := job.roofs[3]
				var paint := Color("e8b32e") if look % 2 else Color("d8503a")
				for k in 9:
					top.box(at + dir * (12.0 + k * 13.0), Vector2(5.0, 2.4), dir, paint if k % 2 else paint.lightened(0.5), 192.0)
				top.box(at - dir * 22.0, Vector2(20.0, 2.4), dir, paint, 192.0)
				top.box(at - dir * 38.0, Vector2(7.0, 6.0), dir, Color("77746e"), 193.0)
				top.box(at, Vector2(6, 6), dir, Color("f0ead8"), 198.0)
				top.box(at + dir * 86.0, Vector2(2.0, 3.4), dir, Color("26262b"), 190.0)
			2:
				for k: float in [-0.7, 0.7]:
					_post(job, at + dir * size * k, Vector2(1.4, 1.4), dir, 0.0, 18.0, Color("6f6a64"))
				var a := at - dir * size
				var b := at + dir * size
				var out := job.roofs[1]
				var paint := Color(POSTERS[look % POSTERS.size()])
				# facing both ways: whichever side the camera is on reads left to right or not, as in life
				out.face([a, b, b, a], [18.0, 18.0, 56.0, 56.0], paint, 24.0, look * 100.0, look * 100.0 + size * 2.0, 0.0, 38.0)
				out.box(at, Vector2(size, 1.4), dir, Color("4a463f"), 57.0)
			3:
				var out := job.roofs[1]
				out.face([at - n * 0.9, at + n * 0.9, at + n * 0.9, at - n * 0.9], [0.0, 0.0, 46.0, 46.0], Color("8d9290"), PLAIN, 0, 0, 0, 0)
				out.box(at + dir * size * 0.5, Vector2(size * 0.5, 0.8), dir, Color("a3a8a6"), 46.0)
				out.box(at + dir * size, Vector2(4.0, 2.0), dir, Color("e9e4cf"), 46.0)
			4:
				_across_the_road(job, job.roofs[1], at, dir, n, size, look)


## Bunting left over from the last festival, or the cable operator's whole life's work.
func _across_the_road(job: Job, out: Builder, at: Vector2, dir: Vector2, n: Vector2, size: float, look: int) -> void:
	if look < 4:
		var gay: Array[Color] = [Color("ff8a1c"), Color("ffd23a"), Color("e8405a"), Color("3ca0d8"), Color("5cb85c")]
		if look < 2:
			gay = [Color("ff8a1c"), Color("ff9a2c"), Color("ffb03a")]
		out.box(at, Vector2(size, 0.5), dir, Color("f0ead8"), 40.0)
		var count := int(size * 2.0 / 7.0)
		for k in count:
			var p := at + dir * (-size + (k + 0.5) * 7.0)
			var sag := 40.0 - 5.0 * cos((k + 0.5) / count * PI - PI / 2.0)
			var c := gay[(k + look) % gay.size()]
			out.quad(p - dir * 2.4, p + dir * 2.4, p + dir * 0.3 + n * 5.0, p - dir * 0.3 + n * 5.0, c, sag)
	else:
		for k in 3 + look % 2:
			var off := n * (k * 2.6 - 3.0)
			var slant := n * float((look * 7 + k * 5) % 13 - 6)
			var a := at - dir * size + off - slant
			var b := at + dir * size + off + slant
			var e := (b - a).normalized().orthogonal() * 0.34
			out.quad(a - e, b - e, b + e, a + e, Color("35323a"), 38.0 + k)
		for end: float in [-1.0, 1.0]:
			_post(job, at + dir * size * end, Vector2(1.2, 1.2), dir, 0.0, 39.0, Color("7d7a74"))
			out.box(at + dir * size * end, Vector2(1.0, 7.0), dir, Color("6a665f"), 40.0)
		if look % 3 == 0:
			out.disc(at + dir * size * 0.8, 2.6, Color("2a272e"), 41.0)


# --- what runs overhead --------------------------------------------------------------------------

func _decks(job: Job) -> void:
	job.flyover = Builder.new()
	job.shade = Builder.new()
	job.metro = Builder.new()
	var d: Array = job.lists.get("d", [])
	for i in range(0, d.size(), 14):
		var kind := int(d[i])
		var half: float = d[i + 1]
		var a := Vector2(d[i + 2], d[i + 3])
		var an := Vector2(d[i + 4], d[i + 5])
		var b := Vector2(d[i + 8], d[i + 9])
		var bn := Vector2(d[i + 10], d[i + 11])
		var ha: float = d[i + 6]
		var hb: float = d[i + 12]
		var sa: float = d[i + 7]
		var sb: float = d[i + 13]
		var out := job.flyover if kind == 1 else job.metro
		var thick := 9.0 if kind != 2 else 4.0
		if kind == 1:
			thick = 15.0                  # the girder under a road deck
			job.shade.face([a - an * half, a + an * half, b + bn * half, b - bn * half], [ha, ha, hb, hb], Color.BLACK, 3.0, 0, 0, 0, 0)
		for side: float in [-1.0, 1.0]:
			var p := a + an * half * side
			var q := b + bn * half * side
			out.face([p, q, q, p], [maxf(0.0, ha - thick), maxf(0.0, hb - thick), ha, hb], Color("77736d") if kind == 1 else Color("8f8b84"), 9.0, 0, 0, 0, 0)
		out.face([a - an * half, a + an * half, b + bn * half, b - bn * half], [ha, ha, hb, hb], Color("b5b1a8"), float(kind), -half, half, sa, sb)
		if kind == 1:
			for side: float in [-1.0, 1.0]:
				var p0 := a + an * half * side
				var q0 := b + bn * half * side
				var p1 := a + an * (half - 3.0) * side
				var q1 := b + bn * (half - 3.0) * side
				out.face([p1, q1, q0, p0], [ha + 3.0, hb + 3.0, hb + 3.0, ha + 3.0], Color("d6d2c6"), 9.0, 0, 0, 0, 0)


# --- trees -----------------------------------------------------------------------------------

func _trees(job: Job) -> void:
	job.trees = Builder.new()
	var out := job.trees
	var list: Array = job.lists.get("t", [])
	for layer in 2:
		for i in range(0, list.size(), 4):
			var c := Vector2(list[i], list[i + 1])
			var kind := int(list[i + 3])
			var r: float = list[i + 2] * (1.12 if layer == 0 else 0.86)
			if kind == 4:
				r *= 0.72
			var spin := Vector2.from_angle(float(int(list[i]) % 7)) * r if layer == 0 or kind == 4 else Vector2(r, 0)
			var side := spin.orthogonal()
			var n := out.pos.size()
			out.pos.append(c - spin - side)
			out.pos.append(c + spin - side)
			out.pos.append(c + spin + side)
			out.pos.append(c - spin + side)
			var col := Color(0.70, 0.72, 0.80, 30.0 / 255.0) if layer == 0 else Color(1, 1, 1, 46.0 / 255.0)
			var u := kind / 6.0
			var w := 1.0 / 6.0
			for q: Vector2 in [Vector2(u, 0), Vector2(u + w, 0), Vector2(u + w, 1), Vector2(u, 1)]:
				out.col.append(col)
				out.uv.append(q)
			out.ix.append_array(PackedInt32Array([n, n + 1, n + 2, n, n + 2, n + 3]))


# --- street furniture ------------------------------------------------------------------------

## Parked scooters, carts, stalls, bus stops. Scooters topple if you clip them, and take their
## neighbours with them.
class PropLayer:
	extends Node2D

	## How much room each kind takes up, by number (see _dev/tiles.py); 0 gives way.
	const RADIUS: Array[float] = [0.0, 9.0, 8.0, 0.0, 9.0, 3.0, 8.0, 0.0, 12.0, 0.0, 0.0, 7.0, 10.0, 7.0, 0.0,
		0.0, 0.0, 0.0, 7.0, 12.0, 0.0, 0.0, 4.0, 6.0, 8.0, 0.0, 6.0, 3.0, 9.0, 27.0, 7.0, 0.0, 12.0, 10.0, 0.0]
	const FLAT: Array[int] = [7, 15, 16, 19, 21, 25, 27, 31]       ## no square shadow under these
	var items: Array = []           # [kind, position, angle, look, fallen]
	var _topple: Array = []         # [index, delay]

	func _init() -> void:
		z_index = 3
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func fill(list: Array) -> void:
		for i in range(0, list.size(), 4):
			items.append([int(list[i]), Vector2(list[i + 1], list[i + 2]), float(list[i + 3]),
				(int(list[i + 1]) * 7 + int(list[i + 2])) % 97, false])
		# the same picture one after another draws faster
		items.sort_custom(func(a: Array, b: Array) -> bool: return a[0] * 8 + a[3] % 4 < b[0] * 8 + b[3] % 4)
		set_process(false)

	func _draw() -> void:
		for it: Array in items:
			if it[0] < 15 or FLAT.has(it[0]) or it[0] == 17:
				continue
			var s := Art.prop(it[0], it[3] % 4).get_size() / Art.SS
			draw_set_transform(it[1] + (Vector2(9, 7) if it[0] == 29 else Vector2(2.5, 2.5)), it[2])
			draw_rect(Rect2(-s * 0.5 + Vector2(1, 1), s - Vector2(2, 2)), Color(0.08, 0.06, 0.14, 0.35))
		for it: Array in items:
			var look: int = it[3]
			var t: ImageTexture
			match it[0]:
				0:
					var paint := SCOOTER_PAINT[look % SCOOTER_PAINT.size()]
					t = Art.fallen(paint) if it[4] else Art.parked(paint)
				4:
					t = Art.rickshaw(look % 4)
				8:
					t = Art.car(Vehicle.PAINTS[look % Vehicle.PAINTS.size()], look % 3)
				_:
					t = Art.prop(it[0], look % 4)
			var s := t.get_size() / Art.SS
			if it[0] < 15 and it[0] != 7:
				draw_set_transform(it[1] + Vector2(2, 2), it[2])
				draw_rect(Rect2(-s * 0.5 + Vector2(1, 1), s - Vector2(2, 2)), Color(0.08, 0.06, 0.14, 0.35))
			draw_set_transform(it[1], it[2])
			draw_texture_rect(t, Rect2(-s * 0.5, s), false)
		for it: Array in items:
			if it[0] == 1 or it[0] == 2 or it[0] == 13:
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

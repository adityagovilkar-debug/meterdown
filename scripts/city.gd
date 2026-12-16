class_name City
extends RefCounted
## The road network of Pune, from Hinjewadi to Kharadi, made by _dev/build_city.py from OpenStreetMap.
## data/roads.bin holds the network as plain arrays, so even 1,000s of kilometres load at once;
## data/city.json holds the names, signals, places and runs. 10 pixels = 1 metre.
##
## A road piece ("edge") joins two junctions ("nodes"). Anything that moves along one uses a directed
## edge number: edge * 2 for a→b, edge * 2 + 1 for b→a. Distances along it count from where it starts.

const ROADS := "res://data/roads.bin"
const LISTS := "res://data/city.json"
const TERRAIN := "res://data/terrain.bin"     ## heights, from _dev/terrain.py
const COVER := "res://data/cover.bin"         ## what covers the ground, every 10 m
const SLOPE_REACH := 300.0                     ## px each side of a point that a slope is judged over
const SLOPE_FLAT := 0.018                      ## gentler than this counts as flat (the height map is not that exact)
const CELL := 500.0
const PX_PER_M := 10.0
## Speed (px/s) a route planner assumes on each road class, trunk … service.
const CLASS_SPEED: Array[float] = [125.0, 125.0, 118.0, 100.0, 62.0, 48.0, 30.0]

enum Surface { ROAD, FOOTPATH, DIRT }
## What sort of neighbourhood a square is in. Same order as ZONES in _dev/build_city.py.
enum Zone { WILD, PETH, CAMP, BUNGALOW, FLATS, TOWERS, OFFICE, VILLAGE, BASTI, CANTONMENT, WORKS }

var size := Vector2.ZERO
var chunk_px := 1000
var floor_px := 18.0
var origin := Vector2.ZERO        ## latitude (x) and longitude (y) of the top left corner
var per_degree := Vector2.ONE     ## pixels per degree of latitude (x) and longitude (y)
var nodes := PackedVector2Array()
var border := {}
var names: Array = []
var landmarks: Array = []         ## [name, Marathi, x, y, area]
var places: Array = []            ## where you can ask to go: [name, Marathi, area, edge, along, x, y]
var suburbs: Array = []
var runs: Array = []
var signals: Array = []
var metro: Array = []             ## metro lines for the trains: [colour, [x, y, height, …]]
var stops: Array = []             ## real tea stalls, vada pav stalls and toilets: [kind, name, x, y]
var gantries: Array = []          ## green signs over the highway: [x, y, dir x, dir y, half span, [[Marathi, English, km], …]]
var highway := {}                 ## edges of the NH48 bypass, which looks and drives like a highway
var heights := PackedFloat32Array()   ## metres above the sea, on a grid every height_cell pixels
var deck := {}                    ## flyover deck pieces: edge -> [how far its start is from the ground, its end] in px
var deck_ramp := 1100.0           ## px from a deck's foot to its full height
var deck_top := 50.0              ## a full deck's height, in the pixels buildings lean by (5 m)
## Results of the last deck_at() call.
var deck_edge := -1
var deck_along := 0.0             ## from the piece's start (a to b)
var deck_side := 0.0              ## how far beyond its parapet: below zero is on it
var deck_h := 0.0                 ## 0 at the foot of the ramp, 1 at full height
var deck_dir := Vector2.RIGHT
var route_lift := PackedFloat32Array()   ## set by route_from(): how high each point of the route is
var height_cols := 0
var height_rows := 0
var height_cell := 200.0

var e_a := PackedInt32Array()
var e_b := PackedInt32Array()
var e_class := PackedInt32Array()
var e_oneway := PackedByteArray()
var e_width := PackedFloat32Array()
var e_foot := PackedFloat32Array()
var e_name := PackedInt32Array()
var e_traffic := PackedByteArray()
var e_length := PackedFloat32Array()
var e_zebra := {}
var stop_lines := {}                          ## directed edge -> [stop distance, phase group, signal index]

## Results of the last locate() call.
var at_point := Vector2.ZERO
var at_dir := Vector2.RIGHT

## Results of the last nearest() call.
var near_edge := -1
var near_dist := 0.0
var near_along := 0.0

## Route to the current goal: best next directed edge from every node, the cost in seconds, and the
## distance in pixels.
var goal_edge := -1
var goal_along := 0.0
var next_hop := PackedInt32Array()
var cost := PackedFloat32Array()
var dist := PackedFloat32Array()

# every edge's points, one after another; edge e owns _first[e] … _first[e + 1] - 1
var _first := PackedInt32Array()
var _pts := PackedVector2Array()
var _along := PackedFloat32Array()
var _out_first := PackedInt32Array()          # legal ways out of a node
var _out := PackedInt32Array()
var _all_first := PackedInt32Array()          # every way out, one-ways ignored
var _all := PackedInt32Array()
var _grid_w := 0
var _grid_h := 0
var _grid_first := PackedInt32Array()
var _grid := PackedInt32Array()
var _zone_w := 0
var _zone_h := 0
var _zones := PackedByteArray()
var _task := -1
var _solved: Array = []


func _load_terrain() -> void:
	if not FileAccess.file_exists(TERRAIN):
		return
	var f := FileAccess.open(TERRAIN, FileAccess.READ)
	f.get_32()
	height_cols = f.get_32()
	height_rows = f.get_32()
	height_cell = f.get_float()
	heights = f.get_buffer(height_cols * height_rows * 4).to_float32_array()


## Height of the ground at p, in metres (0 if the map has no heights).
func height(p: Vector2) -> float:
	if heights.is_empty():
		return 0.0
	var g := p / height_cell
	var i := clampi(floori(g.x), 0, height_cols - 2)
	var j := clampi(floori(g.y), 0, height_rows - 2)
	var fx := clampf(g.x - i, 0.0, 1.0)
	var fy := clampf(g.y - j, 0.0, 1.0)
	var k := j * height_cols + i
	var top := lerpf(heights[k], heights[k + 1], fx)
	var low := lerpf(heights[k + height_cols], heights[k + height_cols + 1], fx)
	return lerpf(top, low, fy)


## How high deck piece e is at s px from its start (a to b): 0 at the foot of a ramp, 1 at full height.
## Every other road is at 0.
func deck_lift(e: int, s: float) -> float:
	var g: Variant = deck.get(e)
	if g == null:
		return 0.0
	return clampf(minf(float(g[0]) + s, float(g[1]) + e_length[e] - s) / deck_ramp, 0.0, 1.0)


## The same for a directed piece (edge * 2 + reversed) and a distance from where that starts.
func lift_on(de: int, s: float) -> float:
	var e := de >> 1
	if not deck.has(e):
		return 0.0
	return deck_lift(e, e_length[e] - s if de & 1 else s)


## How steeply deck piece e climbs at s going from a to b (a ramp is about 4.5%).
func deck_slope(e: int, s: float) -> float:
	var g: Variant = deck.get(e)
	if g == null:
		return 0.0
	var u := float(g[0]) + s
	var v := float(g[1]) + e_length[e] - s
	if minf(u, v) >= deck_ramp:
		return 0.0
	return deck_top / deck_ramp * (1.0 if u < v else -1.0)


## Is p on (or within reach of) a flyover deck? Fills deck_edge, deck_along, deck_side, deck_h, deck_dir.
func deck_at(p: Vector2, reach := 10.0) -> bool:
	deck_edge = -1
	var best := reach
	for e in edges_near(p):
		if not deck.has(e):
			continue
		var half := e_width[e] * 0.5
		for k in range(_first[e], _first[e + 1] - 1):
			var q := Geometry2D.get_closest_point_to_segment(p, _pts[k], _pts[k + 1])
			var d := p.distance_to(q) - half
			if d < best:
				best = d
				deck_edge = e
				deck_side = d
				deck_along = _along[k] + _pts[k].distance_to(q)
				deck_dir = (_pts[k + 1] - _pts[k]).normalized()
	if deck_edge < 0:
		return false
	deck_h = deck_lift(deck_edge, deck_along)
	return true


## How steeply the ground climbs going from p in direction dir: 0.06 is a 6% climb, -0.06 a 6% descent.
## Slopes gentler than SLOPE_FLAT count as flat.
func grade(p: Vector2, dir: Vector2) -> float:
	if heights.is_empty():
		return 0.0
	var g := (height(p + dir * SLOPE_REACH) - height(p - dir * SLOPE_REACH)) / (2.0 * SLOPE_REACH / PX_PER_M)
	return signf(g) * maxf(absf(g) - SLOPE_FLAT, 0.0)


## The height grid as a picture, for the ground shader's hill shading.
func height_texture() -> ImageTexture:
	if heights.is_empty():
		return null
	return ImageTexture.create_from_image(Image.create_from_data(height_cols, height_rows, false, Image.FORMAT_RF, heights.to_byte_array()))


## The land cover grid as a picture (one byte a cell), and its cell size.
func cover_texture() -> Array:
	if not FileAccess.file_exists(COVER):
		return [null, 100.0]
	var f := FileAccess.open(COVER, FileAccess.READ)
	f.get_32()
	var cols := f.get_32()
	var rows := f.get_32()
	var cell := f.get_float()
	var raw := f.get_buffer(f.get_length() - 16).decompress(cols * rows, FileAccess.COMPRESSION_DEFLATE)
	return [ImageTexture.create_from_image(Image.create_from_data(cols, rows, false, Image.FORMAT_R8, raw)), cell]


func load_data() -> void:
	var f := FileAccess.open(ROADS, FileAccess.READ)
	f.get_32()
	var n_nodes := f.get_32()
	var n_edges := f.get_32()
	var n_pts := f.get_32()
	var n_out := f.get_32()
	var n_all := f.get_32()
	_grid_w = f.get_32()
	_grid_h = f.get_32()
	var n_grid := f.get_32()
	_zone_w = f.get_32()
	_zone_h = f.get_32()
	nodes = f.get_buffer(n_nodes * 8).to_vector2_array()
	e_a = f.get_buffer(n_edges * 4).to_int32_array()
	e_b = f.get_buffer(n_edges * 4).to_int32_array()
	e_class = f.get_buffer(n_edges * 4).to_int32_array()
	e_oneway = f.get_buffer(n_edges)
	e_traffic = f.get_buffer(n_edges)
	e_width = f.get_buffer(n_edges * 4).to_float32_array()
	e_foot = f.get_buffer(n_edges * 4).to_float32_array()
	e_name = f.get_buffer(n_edges * 4).to_int32_array()
	e_length = f.get_buffer(n_edges * 4).to_float32_array()
	_first = f.get_buffer((n_edges + 1) * 4).to_int32_array()
	_pts = f.get_buffer(n_pts * 8).to_vector2_array()
	_along = f.get_buffer(n_pts * 4).to_float32_array()
	_out_first = f.get_buffer((n_nodes + 1) * 4).to_int32_array()
	_out = f.get_buffer(n_out * 4).to_int32_array()
	_all_first = f.get_buffer((n_nodes + 1) * 4).to_int32_array()
	_all = f.get_buffer(n_all * 4).to_int32_array()
	_grid_first = f.get_buffer((_grid_w * _grid_h + 1) * 4).to_int32_array()
	_grid = f.get_buffer(n_grid * 4).to_int32_array()
	_zones = f.get_buffer(_zone_w * _zone_h)
	f.close()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LISTS))
	size = Vector2(d.w, d.h)
	chunk_px = int(d.chunk)
	floor_px = d.floor
	origin = Vector2(d.geo[0], d.geo[1])
	per_degree = Vector2(d.geo[2], d.geo[3])
	names = d.names
	landmarks = d.landmarks
	places = d.places
	suburbs = d.suburbs
	runs = d.runs
	signals = d.signals
	metro = d.metro
	stops = d.get("stops", [])
	gantries = d.get("gantries", [])
	var dk: Dictionary = d.get("deck", {})
	for k: String in dk:
		deck[int(k)] = dk[k]
	deck_ramp = d.get("ramp", deck_ramp)
	deck_top = d.get("deck_top", deck_top)
	for e: float in d.get("highway", []):
		highway[int(e)] = true
	_load_terrain()
	for n in d.border:
		border[int(n)] = true
	for k: String in d.zebra:
		e_zebra[int(k)] = d.zebra[k]
	for i in signals.size():
		for a: Array in signals[i][2]:
			var de := int(a[0]) * 2 + int(a[1])
			stop_lines[de] = [_start_dist(de, a[2]), int(a[3]), i]


func _start_dist(de: int, s: float) -> float:
	return e_length[de >> 1] - s if de & 1 else s


## Directed edges you may legally leave a node on.
func ways_out(node: int) -> PackedInt32Array:
	return _out.slice(_out_first[node], _out_first[node + 1])


## Directed edges leaving a node, one-ways ignored.
func roads_at(node: int) -> PackedInt32Array:
	return _all.slice(_all_first[node], _all_first[node + 1])


## Latitude and longitude to world pixels.
func geo(ll: Vector2) -> Vector2:
	return Vector2((ll.y - origin.y) * per_degree.y, (origin.x - ll.x) * per_degree.x)


func zone_at(p: Vector2) -> Zone:
	var x := clampi(floori(p.x / chunk_px), 0, _zone_w - 1)
	var y := clampi(floori(p.y / chunk_px), 0, _zone_h - 1)
	return _zones[y * _zone_w + x] as Zone


# --- geometry --------------------------------------------------------------------------------

func edges_near(p: Vector2) -> PackedInt32Array:
	var x := floori(p.x / CELL)
	var y := floori(p.y / CELL)
	if x < 0 or y < 0 or x >= _grid_w or y >= _grid_h:
		return PackedInt32Array()
	var c := y * _grid_w + x
	return _grid.slice(_grid_first[c], _grid_first[c + 1])


## Set at_point and at_dir to the spot `s` pixels along directed edge `de`.
func locate(de: int, s: float) -> void:
	var e := de >> 1
	var back := de & 1
	if back:
		s = e_length[e] - s
	var last := _first[e + 1] - 2
	var k := _first[e]
	while k < last and _along[k + 1] < s:
		k += 1
	var a := _pts[k]
	var dir := (_pts[k + 1] - a).normalized()
	at_point = a + dir * (s - _along[k])
	at_dir = -dir if back else dir


## Find the road piece closest to p. Sets near_edge (-1 if none close), near_dist and near_along.
## level 0: the roads on the ground (a ramp counts only near its foot); 1: only flyover decks; 2: no part of a
## flyover at all; -1: any road.
func nearest(p: Vector2, traffic_only := false, level := 0) -> void:
	near_edge = -1
	near_dist = 1e9
	for e in edges_near(p):
		if traffic_only and e_traffic[e] == 0:
			continue
		var up := deck.has(e)
		if (level == 1 and not up) or (level == 2 and up):
			continue
		var half := e_width[e] * 0.5
		# Judge by distance beyond the kerb, so wide roads win over a lane that merely ends there.
		for k in range(_first[e], _first[e + 1] - 1):
			var q := Geometry2D.get_closest_point_to_segment(p, _pts[k], _pts[k + 1])
			var d := p.distance_to(q) - half
			if d < near_dist:
				var s := _along[k] + _pts[k].distance_to(q)
				if level == 0 and up and deck_lift(e, s) > 0.25:
					continue
				near_dist = d
				near_edge = e
				near_along = s


func surface() -> Surface:
	if near_edge < 0 or near_dist > e_foot[near_edge] + 2.0:
		return Surface.DIRT
	return Surface.ROAD if near_dist <= 1.0 else Surface.FOOTPATH


func road_name(e: int) -> Array:
	return names[e_name[e]] if e >= 0 else ["", ""]


## The neighbourhood p is in, as [name, Marathi, x, y, size].
func area_at(p: Vector2) -> Array:
	var best: Array = suburbs[0]
	var best_d := INF
	for s: Array in suburbs:
		var d: float = p.distance_squared_to(Vector2(s[2], s[3])) / (s[4] * s[4])
		if d < best_d:
			best_d = d
			best = s
	return best


# --- routes ----------------------------------------------------------------------------------

func _edge_cost(e: int, length: float) -> float:
	return length / CLASS_SPEED[e_class[e]] + 0.6


## Work out the quickest legal way to the goal from everywhere at once. The whole city takes most of a
## second, so it runs beside the game: ask goal_ready() until it says yes.
func set_goal(edge: int, along: float) -> void:
	if edge == goal_edge and is_equal_approx(along, goal_along):
		return
	_finish_task()
	goal_edge = edge
	goal_along = along
	next_hop.clear()
	_task = WorkerThreadPool.add_task(_solve.bind(edge, along))


func clear_goal() -> void:
	_finish_task()
	goal_edge = -1
	next_hop.clear()


func goal_ready(wait := false) -> bool:
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)):
		_finish_task()
	return goal_edge >= 0 and not next_hop.is_empty()


## Wait for a half-finished route before the game closes.
func stop() -> void:
	_finish_task()


func _finish_task() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	next_hop = _solved[0]
	cost = _solved[1]
	dist = _solved[2]
	_solved = []


## Dijkstra, backwards from the goal. Reads only the fixed road arrays.
func _solve(edge: int, along: float) -> void:
	var hop := PackedInt32Array()
	var secs := PackedFloat32Array()
	var far := PackedFloat32Array()
	hop.resize(nodes.size())
	hop.fill(-1)
	secs.resize(nodes.size())
	secs.fill(INF)
	far.resize(nodes.size())
	var heap: Array[Vector2] = []   # (cost, node)
	var a := e_a[edge]
	secs[a] = _edge_cost(edge, along)
	far[a] = along
	hop[a] = edge * 2
	_push(heap, Vector2(secs[a], a))
	if e_oneway[edge] == 0:
		var b := e_b[edge]
		var c := _edge_cost(edge, e_length[edge] - along)
		if c < secs[b]:
			secs[b] = c
			far[b] = e_length[edge] - along
			hop[b] = edge * 2 + 1
			_push(heap, Vector2(c, b))
	while not heap.is_empty():
		var top := _pop(heap)
		var n := int(top.y)
		if top.x > secs[n] + 0.001:
			continue
		for i in range(_all_first[n], _all_first[n + 1]):   # roads touching n; we want those that can be driven INTO n
			var de := _all[i]
			var e := de >> 1
			if e_traffic[e] == 0:
				continue                 # car parks and back lanes: yours to use, but never advised
			if (de & 1) == 0 and e_oneway[e] == 1:
				continue                 # leaves n only
			var m := e_b[e] if (de & 1) == 0 else e_a[e]
			var c := top.x + _edge_cost(e, e_length[e])
			if c < secs[m]:
				secs[m] = c
				far[m] = far[n] + e_length[e]
				hop[m] = de ^ 1
				_push(heap, Vector2(c, m))
	_solved = [hop, secs, far]


func _push(h: Array[Vector2], v: Vector2) -> void:
	h.append(v)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if h[p].x <= v.x:
			break
		h[i] = h[p]
		i = p
	h[i] = v


func _pop(h: Array[Vector2]) -> Vector2:
	var top := h[0]
	var v: Vector2 = h.pop_back()
	var n := h.size()
	if n > 0:
		var i := 0
		while true:
			var c := i * 2 + 1
			if c >= n:
				break
			if c + 1 < n and h[c + 1].x < h[c].x:
				c += 1
			if h[c].x >= v.x:
				break
			h[i] = h[c]
			i = c
		h[i] = v
	return top


## Seconds to the goal from `s` along directed edge `de`.
func cost_from(de: int, s: float) -> float:
	var e := de >> 1
	if e == goal_edge:
		var g := _start_dist(de, goal_along)
		if g >= s:
			return (g - s) / CLASS_SPEED[e_class[e]]
	var end := e_a[e] if de & 1 else e_b[e]
	return (e_length[e] - s) / CLASS_SPEED[e_class[e]] + cost[end]


## Pixels still to drive after a route that ends at `s` along directed edge `de`.
func _dist_from(de: int, s: float) -> float:
	var e := de >> 1
	if e == goal_edge:
		var g := _start_dist(de, goal_along)
		if g >= s:
			return g - s
	return e_length[e] - s + dist[e_a[e] if de & 1 else e_b[e]]


## Set by route_from(): the whole distance to the goal in pixels, even when the route was cut short,
## and the seconds the part that was returned takes at each road's usual speed.
var route_length := 0.0
var route_seconds := 0.0


## The way to the goal from where you stand, as points, up to max_len pixels. `heading` avoids
## telling you to turn round for a saving of a second or two.
func route_from(p: Vector2, heading: Vector2, max_len := 1e9, level := 0) -> PackedVector2Array:
	var out := PackedVector2Array()
	route_lift.clear()
	nearest(p, true, level)
	if near_edge < 0 or not goal_ready():
		return out
	# On a road with no way through to the goal (a dead end at the edge of the map, a car park), start from the
	# nearest road that has one, and draw the way there first.
	var gap := 0.0
	if not _gets_there(near_edge):
		if not _way_back(p):
			return out
		gap = near_dist
		out.append(p)
		route_lift.append(0.0)
	var e := near_edge
	var best := -1
	var best_cost := INF
	for rev in 2:
		if rev == 1 and e_oneway[e] == 1:
			continue
		var de := e * 2 + rev
		var s := _start_dist(de, near_along)
		locate(de, s)
		var c := cost_from(de, s) + (4.0 if at_dir.dot(heading) < -0.2 else 0.0)
		if c < best_cost:
			best_cost = c
			best = de
	if best < 0:
		best = e * 2
	var s0 := _start_dist(best, near_along)
	route_length = _dist_from(best, s0) + gap
	var total := 0.0
	route_seconds = 0.0
	var de := best
	for guard in 5000:
		var ed := de >> 1
		var stop := e_length[ed]
		var final := false
		if ed == goal_edge and _start_dist(de, goal_along) >= s0:
			stop = _start_dist(de, goal_along)
			final = true
		locate(de, s0)
		out.append(at_point)
		route_lift.append(deck_top * lift_on(de, s0))
		var lo := _first[ed]
		var hi := _first[ed + 1] - 1
		for k in range(1, hi - lo):
			var idx := hi - k if de & 1 else lo + k
			var d := e_length[ed] - _along[idx] if de & 1 else _along[idx]
			if d > s0 and d < stop:
				out.append(_pts[idx])
				route_lift.append(deck_top * lift_on(de, d))
		locate(de, stop)
		out.append(at_point)
		route_lift.append(deck_top * lift_on(de, stop))
		total += stop - s0
		route_seconds += (stop - s0) / CLASS_SPEED[e_class[ed]]
		if final or total > max_len:
			break
		var node := e_a[ed] if de & 1 else e_b[ed]
		de = next_hop[node]
		s0 = 0.0
		if de < 0:
			break
	return out


## Can the goal be reached from road piece e, going whichever way it may be driven?
func _gets_there(e: int) -> bool:
	return e == goal_edge or not is_inf(cost[e_b[e]]) or (e_oneway[e] == 0 and not is_inf(cost[e_a[e]]))


## The nearest point, within about 400 m, on a road from which the goal can be reached. Sets near_edge,
## near_along and near_dist (straight-line distance, here) as nearest() does.
func _way_back(p: Vector2) -> bool:
	var best_d := INF
	var found := -1
	var found_along := 0.0
	for ring in 9:
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				for e in edges_near(p + Vector2(x, y) * CELL):
					if e_traffic[e] == 0 or not _gets_there(e):
						continue
					for k in range(_first[e], _first[e + 1] - 1):
						var q := Geometry2D.get_closest_point_to_segment(p, _pts[k], _pts[k + 1])
						var d := p.distance_to(q)
						if d < best_d:
							best_d = d
							found = e
							found_along = _along[k] + _pts[k].distance_to(q)
		if found >= 0 and best_d <= ring * CELL:
			break                        # nothing in a further ring can be nearer
	if found < 0:
		return false
	near_edge = found
	near_along = found_along
	near_dist = best_d
	return true


static func path_length(pts: PackedVector2Array) -> float:
	var t := 0.0
	for i in range(1, pts.size()):
		t += pts[i - 1].distance_to(pts[i])
	return t

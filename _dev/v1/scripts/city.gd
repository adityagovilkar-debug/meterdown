class_name City
extends RefCounted
## The road network of central Pune, loaded from data/city.json (made by _dev/build_city.py from
## OpenStreetMap). 10 pixels = 1 metre.
##
## A road piece ("edge") joins two junctions ("nodes"). Anything that moves along one uses a directed
## edge number: edge * 2 for a→b, edge * 2 + 1 for b→a. Distances along it count from where it starts.

const PATH := "res://data/city.json"
const CELL := 500.0
const PX_PER_M := 10.0
## Speed (px/s) a route planner assumes on each road class, trunk … service.
const CLASS_SPEED: Array[float] = [125.0, 125.0, 118.0, 100.0, 62.0, 48.0, 30.0]

enum Surface { ROAD, FOOTPATH, DIRT }

var size := Vector2.ZERO
var chunk_px := 1000
var floor_px := 18.0
var nodes := PackedVector2Array()
var border := {}
var names: Array = []
var chunks := {}
var landmarks: Array = []
var suburbs: Array = []
var runs: Array = []
var signals: Array = []

var e_a := PackedInt32Array()
var e_b := PackedInt32Array()
var e_class := PackedInt32Array()
var e_oneway := PackedByteArray()
var e_width := PackedFloat32Array()
var e_foot := PackedFloat32Array()
var e_name := PackedInt32Array()
var e_traffic := PackedByteArray()
var e_length := PackedFloat32Array()
var e_points: Array[PackedVector2Array] = []
var e_along: Array[PackedFloat32Array] = []
var e_zebra: Array = []
var out_edges: Array[PackedInt32Array] = []   ## per node: directed edges you may legally leave on
var all_edges: Array[PackedInt32Array] = []   ## per node: directed edges leaving it, one-ways ignored
var stop_lines := {}                          ## directed edge -> [stop distance, phase group, signal index]

## Results of the last locate() call.
var at_point := Vector2.ZERO
var at_dir := Vector2.RIGHT

## Results of the last nearest() call.
var near_edge := -1
var near_dist := 0.0
var near_along := 0.0

## Route to the current goal: best next directed edge from every node, and the cost in seconds.
var goal_edge := -1
var goal_along := 0.0
var next_hop := PackedInt32Array()
var cost := PackedFloat32Array()

var _grid := {}


func load_data() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	size = Vector2(d.w, d.h)
	chunk_px = int(d.chunk)
	floor_px = d.floor
	names = d.names
	chunks = d.chunks
	landmarks = d.landmarks
	suburbs = d.suburbs
	runs = d.runs
	signals = d.signals
	for n in d.border:
		border[int(n)] = true
	var flat: Array = d.nodes
	nodes.resize(flat.size() / 2)
	for i in nodes.size():
		nodes[i] = Vector2(flat[i * 2], flat[i * 2 + 1])
		out_edges.append(PackedInt32Array())
		all_edges.append(PackedInt32Array())
	for e: Array in d.edges:
		_add_edge(e)
	for i in signals.size():
		for a: Array in signals[i][2]:
			stop_lines[int(a[0]) * 2 + int(a[1])] = [_start_dist(int(a[0]) * 2 + int(a[1]), a[2]), int(a[3]), i]


func _start_dist(de: int, s: float) -> float:
	return e_length[de >> 1] - s if de & 1 else s


func _add_edge(e: Array) -> void:
	var i := e_a.size()
	var a := int(e[0])
	var b := int(e[1])
	e_a.append(a)
	e_b.append(b)
	e_class.append(int(e[2]))
	e_oneway.append(int(e[3]))
	e_width.append(e[4])
	e_foot.append(e[5])
	e_name.append(int(e[6]))
	e_traffic.append(int(e[7]))
	e_zebra.append(e[8])
	var flat: Array = e[9]
	var pts := PackedVector2Array()
	var along := PackedFloat32Array()
	var total := 0.0
	var cells := {}
	for k in flat.size() / 2:
		var p := Vector2(flat[k * 2], flat[k * 2 + 1])
		if k > 0:
			var prev := pts[k - 1]
			var seg := prev.distance_to(p)
			var steps := int(seg / 200.0) + 1
			for m in steps + 1:
				var q := prev.lerp(p, float(m) / steps)
				for ox in [-70.0, 70.0]:
					for oy in [-70.0, 70.0]:
						cells[Vector2i(floori((q.x + ox) / CELL), floori((q.y + oy) / CELL))] = true
			total += seg
		pts.append(p)
		along.append(total)
	e_points.append(pts)
	e_along.append(along)
	e_length.append(total)
	for c: Vector2i in cells:
		if not _grid.has(c):
			_grid[c] = PackedInt32Array()
		_grid[c].append(i)
	all_edges[a].append(i * 2)
	all_edges[b].append(i * 2 + 1)
	out_edges[a].append(i * 2)
	if e_oneway[i] == 0:
		out_edges[b].append(i * 2 + 1)


# --- geometry --------------------------------------------------------------------------------

func edges_near(p: Vector2) -> PackedInt32Array:
	return _grid.get(Vector2i(floori(p.x / CELL), floori(p.y / CELL)), PackedInt32Array())


## Set at_point and at_dir to the spot `s` pixels along directed edge `de`.
func locate(de: int, s: float) -> void:
	var e := de >> 1
	var pts := e_points[e]
	var along := e_along[e]
	var back := de & 1
	if back:
		s = e_length[e] - s
	var last := pts.size() - 2
	var k := 0
	while k < last and along[k + 1] < s:
		k += 1
	var a := pts[k]
	var dir := (pts[k + 1] - a).normalized()
	at_point = a + dir * (s - along[k])
	at_dir = -dir if back else dir


## Find the road piece closest to p. Sets near_edge (-1 if none close), near_dist and near_along.
func nearest(p: Vector2, traffic_only := false) -> void:
	near_edge = -1
	near_dist = 1e9
	for e in edges_near(p):
		if traffic_only and e_traffic[e] == 0:
			continue
		var pts := e_points[e]
		# Judge by distance beyond the kerb, so wide roads win over a lane that merely ends there.
		for k in pts.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1])
			var d := p.distance_to(q) - e_width[e] * 0.5
			if d < near_dist:
				near_dist = d
				near_edge = e
				near_along = e_along[e][k] + pts[k].distance_to(q)


func surface() -> Surface:
	if near_edge < 0 or near_dist > e_foot[near_edge] + 2.0:
		return Surface.DIRT
	return Surface.ROAD if near_dist <= 1.0 else Surface.FOOTPATH


func road_name(e: int) -> Array:
	return names[e_name[e]] if e >= 0 else ["", ""]


# --- routes ----------------------------------------------------------------------------------

func _edge_cost(e: int, length: float) -> float:
	return length / CLASS_SPEED[e_class[e]] + 0.6


## Work out the quickest legal way to the goal from everywhere at once (Dijkstra, backwards).
func set_goal(edge: int, along: float) -> void:
	goal_edge = edge
	goal_along = along
	next_hop.resize(nodes.size())
	next_hop.fill(-1)
	cost.resize(nodes.size())
	cost.fill(INF)
	var heap: Array[Vector2] = []   # (cost, node)
	cost[e_a[edge]] = _edge_cost(edge, along)
	next_hop[e_a[edge]] = edge * 2
	_push(heap, Vector2(cost[e_a[edge]], e_a[edge]))
	if e_oneway[edge] == 0:
		var c := _edge_cost(edge, e_length[edge] - along)
		if c < cost[e_b[edge]]:
			cost[e_b[edge]] = c
			next_hop[e_b[edge]] = edge * 2 + 1
			_push(heap, Vector2(c, e_b[edge]))
	while not heap.is_empty():
		var top := _pop(heap)
		var n := int(top.y)
		if top.x > cost[n] + 0.001:
			continue
		for de in all_edges[n]:          # roads touching n; we want those that can be driven INTO n
			var e := de >> 1
			if (de & 1) == 0 and e_oneway[e] == 1:
				continue                 # leaves n only
			var m := e_b[e] if (de & 1) == 0 else e_a[e]
			var c := top.x + _edge_cost(e, e_length[e])
			if c < cost[m]:
				cost[m] = c
				next_hop[m] = de ^ 1
				_push(heap, Vector2(c, m))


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


## The way to the goal from where you stand, as points, up to max_len pixels. `heading` avoids
## telling you to turn round for a saving of a second or two.
func route_from(p: Vector2, heading: Vector2, max_len := 1e9) -> PackedVector2Array:
	var out := PackedVector2Array()
	nearest(p, true)
	if near_edge < 0 or goal_edge < 0:
		return out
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
	var total := 0.0
	var de := best
	for guard in 600:
		var ed := de >> 1
		var stop := e_length[ed]
		var final := false
		if ed == goal_edge and _start_dist(de, goal_along) >= s0:
			stop = _start_dist(de, goal_along)
			final = true
		locate(de, s0)
		out.append(at_point)
		var along := e_along[ed]
		var pts := e_points[ed]
		var n := pts.size()
		for k in range(1, n - 1):
			var idx := n - 1 - k if de & 1 else k
			var d := e_length[ed] - along[idx] if de & 1 else along[idx]
			if d > s0 and d < stop:
				out.append(pts[idx])
		locate(de, stop)
		out.append(at_point)
		total += stop - s0
		if final or total > max_len:
			break
		var node := e_a[ed] if de & 1 else e_b[ed]
		de = next_hop[node]
		s0 = 0.0
		if de < 0:
			break
	return out


static func path_length(pts: PackedVector2Array) -> float:
	var t := 0.0
	for i in range(1, pts.size()):
		t += pts[i - 1].distance_to(pts[i])
	return t

class_name Traffic
extends Node2D
## Pune traffic. A bubble of vehicles is kept alive around the player and recycled as he moves.
## Nobody keeps to a lane: each driver looks at five paths a little left and right of where they are
## and takes whichever has room. Red lights, one-ways and the centre line are matters of opinion.

signal near_miss(vehicle: Vehicle, gap: float)
signal said(agent: Agent, text: String)

const SHIFTS: Array[float] = [-22.0, -10.0, 0.0, 10.0, 22.0]
const KEEP_RADIUS := 1000.0        ## vehicles further away than this are recycled
const CELL := 140.0
const SIGNAL_GREEN := 12.0
const SIGNAL_CYCLE := 30.0
const CLASS_WEIGHT: Array[float] = [14.0, 13.0, 12.0, 8.0, 1.3, 0.5, 0.0]
const CLASS_PACE: Array[float] = [1.0, 1.0, 1.0, 0.86, 0.55, 0.45, 0.3]
const GRUMBLES: Array[String] = ["ओ रिक्षा!", "दिसत नाही का?", "अरे ए!", "काय घाई आहे?", "रस्ता विकत घेतलाय का?", "हळू चालव!", "पुणे आहे हे!", "आरसा बघ जरा!"]

var city: City
var player: Player
var amount := 190
var vehicles: Array[Vehicle] = []
var extra: Array[Agent] = []        ## people and dogs, filled in by crowd.gd each tick
var clock := 0.0
var view := Rect2()

var _grid := {}
var _tick := 0
var _free := PackedFloat32Array([0, 0, 0, 0, 0])
var _lead := PackedFloat32Array([0, 0, 0, 0, 0])


func setup(c: City, p: Player) -> void:
	city = c
	player = p


func clear() -> void:
	for v in vehicles:
		v.queue_free()
	vehicles.clear()


## Fill the streets around the player in one go, keeping a little space in front of him.
func populate(center: Vector2) -> void:
	_rebuild_grid()
	for i in amount * 6:
		if vehicles.size() >= amount:
			break
		_try_spawn(center, 70.0, KEEP_RADIUS * 0.9, true)


func signal_green(sig: int, group: int) -> bool:
	var t := fposmod(clock + sig * 7.3, SIGNAL_CYCLE)
	return t < SIGNAL_GREEN if group == 0 else t >= 15.0 and t < 15.0 + SIGNAL_GREEN


func _physics_process(delta: float) -> void:
	clock += delta
	_tick += 1
	_rebuild_grid()
	for i in range(vehicles.size() - 1, -1, -1):
		var v := vehicles[i]
		if v.agent.kind == Agent.Kind.COW:
			_cow(v, delta)
		else:
			_drive(v, delta, (i + _tick) % 4 == 0)
		v.sync_agent()
		_check_near_miss(v)
		var d := v.position.distance_to(player.position)
		if d > KEEP_RADIUS or (v.stuck > 14.0 and not view.grow(60.0).has_point(v.position)):
			vehicles.remove_at(i)
			v.queue_free()
	for k in (12 if vehicles.size() < amount * 0.9 else 3):
		if vehicles.size() < amount:
			_try_spawn(player.position, 0.0, KEEP_RADIUS * 0.96, false)


# --- who is where ----------------------------------------------------------------------------

func _rebuild_grid() -> void:
	_grid.clear()
	_put(player.agent)
	for v in vehicles:
		_put(v.agent)
	for a in extra:
		_put(a)


func _put(a: Agent) -> void:
	var k := Vector2i(floori(a.pos.x / CELL), floori(a.pos.y / CELL))
	if _grid.has(k):
		_grid[k].append(a)
	else:
		_grid[k] = [a]


func _clear_spot(p: Vector2, r: float) -> bool:
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x - 1, c.x + 2):
			for o: Agent in _grid.get(Vector2i(x, y), []):
				if o.pos.distance_to(p) < r + o.half_len:
					return false
	return true


## Look along five parallel paths ahead of `a`. Fills _free (clear distance) and _lead (how fast the
## thing in the way is moving the same direction).
func look(a: Agent, reach: float, squeeze: float) -> void:
	for k in 5:
		_free[k] = reach
		_lead[k] = 400.0
	var d := a.dir
	var n := Vector2(-d.y, d.x)
	var mid := a.pos + d * reach * 0.5
	var r := reach * 0.5 + 50.0
	for y in range(floori((mid.y - r) / CELL), floori((mid.y + r) / CELL) + 1):
		for x in range(floori((mid.x - r) / CELL), floori((mid.x + r) / CELL) + 1):
			var k := Vector2i(x, y)
			if not _grid.has(k):
				continue
			for o: Agent in _grid[k]:
				if o == a:
					continue
				var rel := o.pos - a.pos
				var f := rel.dot(d)
				if f < -a.half_len - o.half_len or f > reach + o.half_len + a.half_len:
					continue
				var c := absf(o.dir.dot(d))
				var s := absf(o.dir.dot(n))
				var gap := f - a.half_len - (o.half_len * c + o.half_wid * s)
				if f < 0.0 and gap < -a.half_len * 1.6:
					continue
				var side := rel.dot(n) + o.vel.dot(n) * 0.35
				var need := a.half_wid * squeeze + o.half_len * s + o.half_wid * c + 1.8 * squeeze
				var pace := o.vel.dot(d)
				for i in 5:
					if absf(side - SHIFTS[i]) < need:
						# something alongside blocks a sideways move but not going straight on
						if gap < 0.0 and i == 2 and f < a.half_len * 0.4:
							continue
						if gap < _free[i]:
							_free[i] = gap
							_lead[i] = pace


# --- driving ---------------------------------------------------------------------------------

static func _pace_for(gap: float, lead: float, top: float) -> float:
	if lead >= 0.0:
		return clampf(lead + (gap - 5.0) * 1.7, 0.0, top)
	return clampf((gap - 6.0) * 1.0 + lead * 0.3, 0.0, top)


func _drive(v: Vehicle, delta: float, think: bool) -> void:
	var a := v.agent
	if v.toppled > 0.0 or v.knocked > 0.0:
		v.knocked -= delta
		v.toppled -= delta
		if v.knocked <= 0.0 and v.toppled <= 0.0:
			v.stand_up()
			_rejoin(v)
		return
	var e := v.edge >> 1
	# keep track of how far along the road it is
	city.locate(v.edge, v.along)
	v.along += (v.position - city.at_point).dot(city.at_dir)
	var length := city.e_length[e]
	if v.along >= length:
		v.along = minf(v.along - length, 20.0)
		v.edge = v.next_edge
		if v.edge < 0:
			v.stuck = 99.0          # drove off the map
			v.edge = e * 2
			return
		e = v.edge >> 1
		length = city.e_length[e]
		v.next_edge = _choose_next(v)
		v.stops_at_red = randf() < v.obeys
		v.offset = _home_offset(v)
	v.along = maxf(v.along, 0.0)
	city.locate(v.edge, v.along)
	var path_dir := city.at_dir
	var side := (v.position - city.at_point).dot(Vector2(-path_dir.y, path_dir.x))
	if absf(side) > city.e_width[e] * 0.5 + 60.0 and v.along > 30.0 and v.along < length - 30.0:
		_rejoin(v)
		return
	if think:
		_think(v, side, delta * 4.0)

	# speed
	var rate := v.pick_up if v.want > v.speed else 260.0
	v.speed = move_toward(v.speed, v.want, rate * delta)
	# aim at a point further up the road
	var ahead := v.along + clampf(v.speed * 0.45, 16.0 + a.half_len * 0.4, 70.0)
	if ahead <= length or v.next_edge < 0:
		city.locate(v.edge, minf(ahead, length))
	else:
		city.locate(v.next_edge, ahead - length)
	var lim := city.e_width[(v.next_edge if ahead > length and v.next_edge >= 0 else v.edge) >> 1] * 0.5 - a.half_wid - 1.0
	var target := city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * clampf(v.offset, -lim, lim)
	var turn := angle_difference(v.rotation, (target - v.position).angle())
	var most := clampf(v.speed / maxf(a.half_len * 1.5, 16.0), 0.0, 3.6)
	v.angular_velocity = clampf(turn * 6.0, -most, most)
	if absf(turn) > 0.7:
		v.speed = minf(v.speed, 46.0)
	var fwd := Vector2.from_angle(v.rotation)
	# its own drive, plus whatever sideways shove it has not shaken off yet
	var slide := v.linear_velocity - fwd * v.linear_velocity.dot(fwd)
	v.linear_velocity = fwd * v.speed + slide * maxf(0.0, 1.0 - 7.0 * delta)


func _think(v: Vehicle, side: float, dt: float) -> void:
	var a := v.agent
	var e := v.edge >> 1
	var cls := city.e_class[e]
	var top := v.top_speed * CLASS_PACE[cls]
	var left := city.e_length[e] - v.along
	# ease off for the turn ahead
	if v.next_edge >= 0 and left < 90.0:
		city.locate(v.edge, city.e_length[e])
		var d0 := city.at_dir
		city.locate(v.next_edge, 0.0)
		var bend := d0.dot(city.at_dir)
		if bend < 0.75:
			top = minf(top, lerpf(38.0, 74.0, clampf(bend, 0.0, 1.0)) + left * 0.5)
	var reach := 30.0 + v.speed * 0.95 + a.half_len * 0.5
	look(a, reach, 0.72 if v.pushy > 0.0 else 1.0)
	# red light
	var waiting := false
	var line: Array = city.stop_lines.get(v.edge, [])
	if not line.is_empty() and v.stops_at_red and not signal_green(line[2], line[1]):
		var g: float = line[0] - v.along - a.half_len
		if g > -8.0 and g < reach:
			waiting = true
			for k in 5:
				if g < _free[k]:
					_free[k] = g + 3.0
					_lead[k] = 0.0
	# pick a path
	var half := city.e_width[e] * 0.5
	var lo := -half + a.half_wid + 1.5
	var oneway := city.e_oneway[e] == 1
	var mine := half - a.half_wid - 1.5 if oneway else maxf(-a.half_wid * 0.6, lo)
	var most := half - a.half_wid - 1.5
	var home := _home_offset(v)
	if v.halt > 0.0:
		v.halt -= dt
		home = lo
		top = 0.0 if side < lo + 8.0 else 30.0
	if v.yielding > 0.0:
		v.yielding -= dt
		home = clampf(side + v.yield_side * 26.0, lo, most)
	var best := 2
	var best_score := -INF
	for k in 5:
		var at := side + SHIFTS[k]
		var score := minf(_free[k], 120.0) + clampf(_lead[k], -120.0, 120.0) * 0.28
		score -= absf(SHIFTS[k]) * lerpf(1.5, 0.35, v.nimble)
		score -= absf(at - home) * (0.9 if v.yielding > 0.0 or v.halt > 0.0 else 0.22)
		if at > mine:
			score -= (at - mine) * lerpf(5.0, 0.7, v.courage * v.nimble)
		if at < lo - 2.0 or at > most + 2.0:
			score -= 60.0 + maxf(lo - at, at - most) * 6.0
		if score > best_score:
			best_score = score
			best = k
	v.offset = clampf(side + SHIFTS[best], lo, maxf(lo, most))
	if best == 2 and absf(home - side) < 14.0:
		v.offset = clampf(home, lo, maxf(lo, most))
	v.want = _pace_for(_free[best], _lead[best], top)
	if best != 2:
		var straight := _pace_for(_free[2], _lead[2], top)
		v.want = minf(v.want, maxf(straight, 30.0 if _free[2] > 8.0 else 0.0))
	# patience runs out
	if v.pushy > 0.0:
		v.pushy -= dt
		v.want = maxf(v.want, 20.0)
	if v.speed < 5.0 and not waiting and v.halt <= 0.0:
		v.stuck += dt
		if v.stuck > 2.4 + v.lane * 2.0 and v.pushy <= 0.0 and fmod(v.stuck, 3.0) < dt:
			v.pushy = randf_range(0.8, 1.6)
	elif v.speed > 12.0:
		v.stuck = maxf(0.0, v.stuck - dt * 2.0)
	# and so to the horn
	v.horn_wait -= dt
	if v.horn_wait <= 0.0 and v.horn_sound != "":
		if _free[2] < 30.0 or randf() < 0.06:
			Game.other_horn(v.horn_sound, v.position.distance_to(player.position), randf_range(0.9, 1.12))
		v.horn_wait = randf_range(1.5, 8.0)
	# a fare, a friend, a phone call: stop anywhere
	if v.halt <= 0.0 and cls <= 4:
		var odds := 0.0
		if a.kind == Agent.Kind.RICKSHAW:
			odds = 0.022
		elif a.kind == Agent.Kind.BUS:
			odds = 0.02
		elif a.kind == Agent.Kind.SCOOTER:
			odds = 0.006
		if randf() < odds * dt:
			v.halt = randf_range(2.0, 5.0)


func _home_offset(v: Vehicle) -> float:
	var e := v.edge >> 1
	var half := city.e_width[e] * 0.5
	var lo := -half + v.agent.half_wid + 2.0
	var hi := half - v.agent.half_wid - 2.0 if city.e_oneway[e] == 1 else -v.agent.half_wid - 1.0
	return lerpf(lo, maxf(lo, hi), v.lane)


func _choose_next(v: Vehicle) -> int:
	var e := v.edge >> 1
	var node := city.e_a[e] if v.edge & 1 else city.e_b[e]
	if city.border.has(node):
		return -1
	city.locate(v.edge, city.e_length[e])
	var d0 := city.at_dir
	var big := v.agent.half_len > 25.0
	var total := 0.0
	var pick := -1
	for de in city.out_edges[node]:
		if de >> 1 == e or city.e_traffic[de >> 1] == 0:
			continue
		var cls := city.e_class[de >> 1]
		city.locate(de, 0.0)
		var straight := d0.dot(city.at_dir)
		var w := (CLASS_WEIGHT[cls] + 0.1) * (0.25 + maxf(0.0, straight + 0.6))
		if big and cls > 3:
			w *= 0.01
		if straight < -0.7:
			w *= 0.1
		total += w
		if randf() * total < w:
			pick = de
	return pick if pick >= 0 else v.edge ^ 1       # dead end: turn round


## After a knock, find the road again.
func _rejoin(v: Vehicle) -> void:
	city.nearest(v.position, true)
	if city.near_edge < 0:
		v.stuck = 99.0
		return
	var e := city.near_edge
	var de := e * 2
	var s := city.near_along
	city.locate(de, s)
	if city.e_oneway[e] == 0 and city.at_dir.dot(Vector2.from_angle(v.rotation)) < 0.0:
		de += 1
		s = city.e_length[e] - s
	v.edge = de
	v.along = s
	v.next_edge = _choose_next(v)
	v.offset = _home_offset(v)


func _cow(v: Vehicle, delta: float) -> void:
	# Sits where it likes; now and then ambles a little. Nothing moves a cow.
	v.halt -= delta
	if v.halt <= 0.0:
		v.halt = randf_range(3.0, 12.0)
		v.want = randf_range(3.0, 6.0) if randf() < 0.45 else 0.0
		v.offset = randf_range(-0.12, 0.12)
	v.linear_velocity = v.linear_velocity.move_toward(Vector2.from_angle(v.rotation) * v.want, 160.0 * delta)
	v.angular_velocity = v.offset if v.want > 0.0 else 0.0


# --- coming and going ------------------------------------------------------------------------

func _try_spawn(center: Vector2, min_d: float, max_d: float, anywhere: bool) -> void:
	var p := center + Vector2.from_angle(randf() * TAU) * sqrt(randf_range(min_d * min_d, max_d * max_d))
	var list := city.edges_near(p)
	if list.is_empty():
		return
	var total := 0.0
	var e := -1
	for c in list:
		if city.e_traffic[c] == 0:
			continue
		var w := CLASS_WEIGHT[city.e_class[c]] * minf(city.e_length[c], 700.0) * city.e_width[c]
		total += w
		if randf() * total < w:
			e = c
	if e < 0 or city.e_length[e] < 70.0:
		return
	var cls := city.e_class[e]
	var kind := _pick_kind(cls)
	var rev := 1 if city.e_oneway[e] == 0 and randf() < 0.5 else 0
	if kind == Agent.Kind.SCOOTER and city.e_oneway[e] == 1 and randf() < 0.07:
		rev = 1                       # "just a short distance on the wrong side"
	var de := e * 2 + rev
	var s := randf_range(20.0, city.e_length[e] - 20.0)
	city.locate(de, s)
	var at := city.at_point
	var dir := city.at_dir
	var d := at.distance_to(center)
	if d < min_d or d > max_d or at.x < 40.0 or at.y < 40.0 or at.x > city.size.x - 40.0 or at.y > city.size.y - 40.0:
		return
	var half_len: float = Vehicle.SPEC[kind][0]
	if not anywhere and view.grow(half_len + 14.0).has_point(at):
		return
	var v := Vehicle.new()
	v.setup(kind)
	v.edge = de
	v.along = s
	var off := _home_offset(v)
	if kind == Agent.Kind.COW:
		off = randf_range(-0.35, 0.35) * city.e_width[e]
		dir = dir.rotated(randf() * TAU)
	var spot := at + Vector2(-city.at_dir.y, city.at_dir.x) * off
	if not _clear_spot(spot, half_len + 9.0):
		v.free()
		return
	v.offset = off
	v.next_edge = _choose_next(v)
	v.stops_at_red = randf() < v.obeys
	v.place(spot, dir, 0.0 if kind == Agent.Kind.COW else v.top_speed * CLASS_PACE[cls] * 0.6)
	add_child(v)
	vehicles.append(v)
	_put(v.agent)


func _pick_kind(cls: int) -> Agent.Kind:
	var r := randf() * 100.0
	if r < 45.0:
		return Agent.Kind.SCOOTER
	if r < 64.0:
		return Agent.Kind.RICKSHAW
	if r < 84.0:
		return Agent.Kind.CAR
	if r < 89.0:
		return Agent.Kind.BUS if cls <= 3 else Agent.Kind.SCOOTER
	if r < 93.5:
		return Agent.Kind.TEMPO
	if r < 95.5:
		return Agent.Kind.TRUCK if cls <= 2 else Agent.Kind.CYCLE
	if r < 98.6:
		return Agent.Kind.CYCLE
	return Agent.Kind.COW


# --- the player ------------------------------------------------------------------------------

## Horn: people ahead may move over. Scooters usually, buses rarely, cows never.
func hear_horn() -> void:
	var d := player.agent.dir
	for v in vehicles:
		var rel := v.position - player.position
		var f := rel.dot(d)
		if f < 0.0 or f > 190.0 or v.yielding > 0.0 or v.agent.kind == Agent.Kind.COW:
			continue
		var side := rel.dot(Vector2(-d.y, d.x))
		if absf(side) > 26.0 or randf() > 0.25 + v.nimble * 0.55:
			continue
		v.yielding = randf_range(1.0, 1.9)
		# sideways is measured along its own road, which may run the other way
		v.yield_side = (1.0 if side >= 0.0 else -1.0) * (1.0 if v.agent.dir.dot(d) >= 0.0 else -1.0)
		v.halt = 0.0


func hit_by_player(v: Vehicle, force: float) -> void:
	if v.agent.kind != Agent.Kind.COW:
		v.knock(force * clampf(5.0 / v.mass, 0.12, 1.4))
	v.near_done = true
	if force > 45.0 and randf() < 0.75:
		said.emit(v.agent, "हम्मा!" if v.agent.kind == Agent.Kind.COW else GRUMBLES.pick_random())
	if v.horn_sound != "":
		Game.other_horn(v.horn_sound, 60.0, randf_range(0.9, 1.1))


func _check_near_miss(v: Vehicle) -> void:
	var rel := v.position - player.position
	if rel.length_squared() > 22000.0:
		v.side_of_player = 0
		v.near_done = false
		return
	var d := player.agent.dir
	var now := 1 if rel.dot(d) > 0.0 else -1
	if v.side_of_player == 1 and now == -1 and not v.near_done:
		var n := Vector2(-d.y, d.x)
		var c := absf(v.agent.dir.dot(d))
		var s := absf(v.agent.dir.dot(n))
		var gap := absf(rel.dot(n)) - player.agent.half_wid - v.agent.half_wid * c - v.agent.half_len * s
		var closing := (player.agent.vel - v.agent.vel).length()
		if gap > -2.0 and gap < 8.0 and closing > 55.0 and player.agent.vel.length() > 85.0:
			v.near_done = true
			near_miss.emit(v, gap)
	v.side_of_player = now

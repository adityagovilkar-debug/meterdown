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
const COW_TROT := 115.0          ## px/s (41 km/h): a cow after grass, at a gallop
const HEAVY: Array[Agent.Kind] = [Agent.Kind.TRUCK, Agent.Kind.BUS, Agent.Kind.TRACTOR, Agent.Kind.TEMPO, Agent.Kind.GARBAGE, Agent.Kind.CART]
## Share of each kind on the road by neighbourhood, in the order of City.Zone:
## scooter, rickshaw, car, bus, tempo, truck, cycle, cow, | bullock cart, tractor, handcart, ambulance,
## garbage tempo, buffalo herd, procession.
const MIX: Array = [
	[38.0, 6.0, 34.0, 4.0, 8.0, 7.0, 1.5, 1.5, 1.2, 2.5, 0.0, 0.3, 0.0, 1.0, 0.1],
	[50.0, 23.0, 12.0, 4.0, 5.0, 0.4, 4.0, 1.6, 0.0, 0.0, 3.0, 0.4, 0.6, 0.0, 0.5],
	[42.0, 22.0, 25.0, 4.0, 3.0, 0.5, 3.0, 0.5, 0.0, 0.0, 2.0, 0.4, 0.5, 0.0, 0.3],
	[34.0, 14.0, 44.0, 2.0, 1.5, 0.5, 4.0, 0.2, 0.0, 0.0, 0.8, 0.3, 0.8, 0.0, 0.2],
	[45.0, 19.0, 22.0, 5.0, 4.0, 1.5, 2.5, 1.0, 0.0, 0.3, 1.2, 0.4, 0.8, 0.1, 0.3],
	[38.0, 11.0, 36.0, 4.0, 4.0, 5.0, 1.0, 0.6, 0.1, 2.0, 0.3, 0.3, 0.6, 0.2, 0.2],
	[34.0, 9.0, 39.0, 12.0, 3.0, 2.5, 0.5, 0.2, 0.0, 0.2, 0.2, 0.3, 0.2, 0.0, 0.05],
	[42.0, 9.0, 20.0, 3.0, 12.0, 6.0, 3.0, 5.0, 2.5, 4.0, 0.8, 0.2, 0.2, 1.5, 0.4],
	[50.0, 24.0, 10.0, 4.0, 6.0, 1.0, 2.5, 2.5, 0.2, 0.5, 2.5, 0.3, 0.5, 0.6, 0.6],
	[40.0, 12.0, 32.0, 4.0, 2.0, 4.0, 6.0, 0.2, 0.0, 0.1, 0.3, 0.3, 0.3, 0.0, 0.05],
	[34.0, 14.0, 14.0, 4.0, 18.0, 14.0, 1.5, 0.8, 0.3, 2.5, 0.3, 0.3, 0.2, 0.2, 0.05],
]
const KINDS: Array[Agent.Kind] = [Agent.Kind.SCOOTER, Agent.Kind.RICKSHAW, Agent.Kind.CAR, Agent.Kind.BUS, Agent.Kind.TEMPO, Agent.Kind.TRUCK, Agent.Kind.CYCLE, Agent.Kind.COW,
	Agent.Kind.CART, Agent.Kind.TRACTOR, Agent.Kind.HANDCART, Agent.Kind.AMBULANCE, Agent.Kind.GARBAGE, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION]
## What odd vehicles call out when they are near you.
const CALLS := {Agent.Kind.PROCESSION: "procession", Agent.Kind.HANDCART: "handcart", Agent.Kind.TRACTOR: "tractor", Agent.Kind.CART: "cart",
	Agent.Kind.BUFFALO: "buffalo", Agent.Kind.GARBAGE: "ghanta", Agent.Kind.AMBULANCE: "ambulance"}
## How often each kind stops for no reason, per second, and for how long.
const HALTS := {Agent.Kind.RICKSHAW: [0.022, 2.0, 5.0], Agent.Kind.SCOOTER: [0.006, 2.0, 5.0],
	Agent.Kind.HANDCART: [0.05, 3.0, 7.0], Agent.Kind.GARBAGE: [0.09, 3.0, 6.0]}

var city: City
var player: Player
var amount := 190
var vehicles: Array[Vehicle] = []
var extra: Array[Agent] = []        ## people and dogs, filled in by crowd.gd each tick
var clock := 0.0
var view := Rect2()
var zone := City.Zone.PETH     ## where the player is, kept up to date by main.gd
var drowse := 1.0              ## 1 normally; less while the whole city takes its 1-to-4 nap
var wet := 0.0                 ## 0 dry … 1 pouring: everyone drives a little slower
var force_kind := -1           ## tests: make this kind common (--mix)
var following := 0             ## cows following a bundle of grass, at the last count
var _talk_wait := 3.0
var _call_wait := 4.0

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
	var seen := view.grow(90.0)
	for i in range(vehicles.size() - 1, -1, -1):
		var v := vehicles[i]
		# out of sight, every other tick will do
		var near := seen.has_point(v.position)
		if v.steered:
			# the mama and the towing van: rules.gd drives them, and only rules.gd takes them away
			v.sync_agent()
			if near:
				_check_near_miss(v)
			continue
		if not near and (i + _tick) % 2:
			continue
		if v.agent.kind == Agent.Kind.COW:
			_cow(v, delta if near else delta * 2.0)
		else:
			_drive(v, delta if near else delta * 2.0, (i + _tick) % 4 == 0)
		v.sync_agent()
		if near:
			_check_near_miss(v)
		var d := v.position.distance_to(player.position)
		var racing := v.rival and v.fare_at >= 0.0       # after a fare: kept as long as the race is on
		if d > (2600.0 if racing else KEEP_RADIUS) or (v.stuck > (30.0 if racing else 14.0) and not view.grow(60.0).has_point(v.position)):
			vehicles.remove_at(i)
			v.queue_free()
	_talk_wait -= delta
	if _talk_wait <= 0.0:
		_talk_wait = randf_range(3.0, 7.0)
		_grumble()
	_call_wait -= delta
	if _call_wait <= 0.0:
		_call_wait = randf_range(2.5, 5.0)
		_odd_calls()
	for k in (6 if vehicles.size() < amount * 0.92 else 2):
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


func _clear_spot(p: Vector2, r: float, lift := 0.0) -> bool:
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x - 1, c.x + 2):
			for o: Agent in _grid.get(Vector2i(x, y), []):
				if o.pos.distance_to(p) < r + o.half_len and absf(o.lift - lift) < 18.0:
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
				if o == a or absf(o.lift - a.lift) > 18.0:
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
	if v.level == 1 or city.deck.has(e):
		v.set_lift(city.deck_top * city.lift_on(v.edge, v.along))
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
	var top := v.top_speed * CLASS_PACE[cls] * drowse * (1.0 - 0.18 * wet)
	if a.kind in Vehicle.SLOW:
		top = v.top_speed * drowse          # the road is irrelevant to a buffalo
	# hills: a loaded lorry crawls up, everyone else just slows a little
	var slope := city.grade(v.position, a.dir)
	if city.deck.has(e):
		var fwd_ab := v.edge & 1 == 0
		slope += city.deck_slope(e, v.along if fwd_ab else city.e_length[e] - v.along) * (1.0 if fwd_ab else -1.0)
	if slope != 0.0:
		top *= clampf(1.0 - slope * (7.0 if a.kind in HEAVY else 2.5), 0.3, 1.15)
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
	var bossy := false
	if a.kind == Agent.Kind.BUS:
		if v.swing > 0.0:
			v.swing -= dt
			home = lo
			top = minf(top, 75.0)
			bossy = true
			if side < lo + 5.0 or v.swing <= 0.0:
				v.swing = 0.0
				v.halt = randf_range(3.0, 5.0)
				v.out_t = -1.0
		elif v.out_t < 0.0 and v.halt <= 0.0:
			v.out_t = 2.2
		if v.out_t > 0.0:
			v.out_t -= dt
			bossy = true
		if v.halt <= 0.0 and v.swing <= 0.0 and v.out_t <= 0.0 and cls <= 4:
			v.stop_in -= dt
			if v.stop_in <= 0.0:
				v.stop_in = randf_range(25.0, 45.0)
				v.swing = 2.6
	# a rival rickshaw has seen somebody waving: over to the kerb, and stop right beside them
	if v.fare_at >= 0.0:
		if v.edge != v.fare_edge:
			if v.fare_seen:
				v.fare_at = -1.0            # went past
		else:
			v.fare_seen = true
			var to_go := v.fare_at - v.along
			if to_go < 150.0:
				home = lo
				top = minf(top, maxf(to_go, 0.0) * 1.5 + 6.0)
				if to_go < 10.0:
					v.halt = maxf(v.halt, 1.4)
	var best := 2
	var best_score := -INF
	if bossy:
		# whoever is alongside will just have to get out of the way
		for k in 5:
			if k != 2:
				_free[k] = maxf(_free[k], _free[2])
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
		var d := v.position.distance_to(player.position)
		match v.horn_sound:
			"siren", "band", "ghanta":
				# these play all the time, not just when something is in the way
				Game.other_horn(v.horn_sound, d * 0.6, 1.0)
				v.horn_wait = {"siren": 1.3, "band": 2.6, "ghanta": 5.0}[v.horn_sound]
			_:
				if _free[2] < 30.0 or randf() < 0.06:
					Game.other_horn(v.horn_sound, d, randf_range(0.9, 1.12))
				v.horn_wait = randf_range(1.5, 8.0)
	if a.kind == Agent.Kind.AMBULANCE:
		_clear_way(a, 230.0, 0.85)
	# a fare, a friend, a phone call, a customer: stop anywhere
	if v.halt <= 0.0 and cls <= 4 and HALTS.has(a.kind):
		var h: Array = HALTS[a.kind]
		if randf() < h[0] * dt:
			v.halt = randf_range(h[1], h[2])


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
	# a rival behind you follows your route, which runs past the fare it is after
	if v.rival and v.fare_at >= 0.0 and v.fare_edge != v.edge and city.goal_ready():
		var hop := city.next_hop[node]
		if hop >= 0 and hop >> 1 != e:
			return hop
	city.locate(v.edge, city.e_length[e])
	var d0 := city.at_dir
	var big := v.agent.half_len > 25.0
	var total := 0.0
	var pick := -1
	for de in city.ways_out(node):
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
	v.fare_at = -1.0                # and whatever it was racing for is forgotten
	city.nearest(v.position, true, v.level)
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
	if v.bolt > 0.0:
		# fire-crackers: the one thing that moves a cow
		v.bolt -= delta
		v.angular_velocity = clampf(angle_difference(v.rotation, v.bolt_dir.angle()) * 5.0, -4.0, 4.0)
		v.linear_velocity = v.linear_velocity.move_toward(v.bolt_dir * 70.0, 300.0 * delta)
		return
	if v.follow:
		# there is grass on that rickshaw: after it, at a cow's trot, to just behind it
		var goal := player.position - player.agent.dir * 30.0
		var to := goal - v.position
		var d := to.length()
		var want := clampf((d - 16.0) * 1.4, 0.0, COW_TROT)
		v.angular_velocity = clampf(angle_difference(v.rotation, to.angle()) * 3.0, -2.6, 2.6) if d > 10.0 else 0.0
		v.linear_velocity = v.linear_velocity.move_toward(Vector2.from_angle(v.rotation) * want, 160.0 * delta)
		return
	# Sits where it likes; now and then ambles a little. Nothing moves a cow.
	v.halt -= delta
	if v.halt <= 0.0:
		v.halt = randf_range(3.0, 12.0)
		v.want = randf_range(3.0, 6.0) if randf() < 0.45 else 0.0
		v.offset = randf_range(-0.12, 0.12)
	v.linear_velocity = v.linear_velocity.move_toward(Vector2.from_angle(v.rotation) * v.want, 160.0 * delta)
	v.angular_velocity = v.offset if v.want > 0.0 else 0.0


# --- coming and going ------------------------------------------------------------------------

func _try_spawn(center: Vector2, min_d: float, max_d: float, anywhere: bool, only := -1) -> Vehicle:
	var p := center + Vector2.from_angle(randf() * TAU) * sqrt(randf_range(min_d * min_d, max_d * max_d))
	var list := city.edges_near(p)
	if list.is_empty():
		return null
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
		return null
	var cls := city.e_class[e]
	var kind := _pick_kind(cls)
	if city.highway.has(e):
		kind = _highway_kind(kind)
	if city.deck.has(e):
		kind = _deck_kind(kind)
	if only >= 0:
		if city.highway.has(e) or city.deck.has(e):
			return null
		kind = only as Agent.Kind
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
		return null
	var half_len: float = Vehicle.SPEC[kind][0]
	if not anywhere and view.grow(half_len + 14.0).has_point(at):
		return null
	var v := Vehicle.new()
	v.setup(kind, zone)
	v.edge = de
	v.along = s
	if kind == Agent.Kind.HANDCART:
		v.lane = 0.0                      # hugs the kerb
	var off := _home_offset(v)
	if kind == Agent.Kind.COW:
		off = randf_range(-0.35, 0.35) * city.e_width[e]
		dir = dir.rotated(randf() * TAU)
	var spot := at + Vector2(-city.at_dir.y, city.at_dir.x) * off
	var up := city.deck_top * city.lift_on(de, s)
	if not _clear_spot(spot, half_len + 9.0, up):
		v.free()
		return null
	v.set_lift(up)
	v.offset = off
	v.next_edge = _choose_next(v)
	v.stops_at_red = randf() < v.obeys
	v.place(spot, dir, 0.0 if kind == Agent.Kind.COW else v.top_speed * CLASS_PACE[cls] * 0.6)
	add_child(v)
	vehicles.append(v)
	_put(v.agent)
	if kind == Agent.Kind.BUFFALO:
		_herd(v, randi_range(2, 5))
	return v


## Buffalo never travel alone: the rest of the herd follows on behind.
func _herd(lead: Vehicle, count: int) -> void:
	for k in count:
		var s := lead.along - 25.0 * (k + 1) - randf() * 8.0
		if s < 8.0:
			return
		city.locate(lead.edge, s)
		var spot := city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * (lead.offset + randf_range(-7.0, 7.0))
		if not _clear_spot(spot, 12.0):
			continue
		var b := Vehicle.new()
		b.setup(Agent.Kind.BUFFALO, zone)
		b.edge = lead.edge
		b.along = s
		b.offset = lead.offset
		b.lane = lead.lane
		b.next_edge = lead.next_edge
		b.top_speed = lead.top_speed
		b.place(spot, city.at_dir, lead.speed)
		add_child(b)
		vehicles.append(b)
		_put(b.agent)


## The bypass is for lorries, buses and cars; carts and cows stay off it, mostly.
func _highway_kind(k: Agent.Kind) -> Agent.Kind:
	if randf() < 0.22:
		return Agent.Kind.TRUCK
	if randf() < 0.06:
		return Agent.Kind.BUS
	if k in [Agent.Kind.HANDCART, Agent.Kind.CART, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION, Agent.Kind.GARBAGE] or (k == Agent.Kind.COW and randf() < 0.8):
		return Agent.Kind.TRUCK if randf() < 0.5 else Agent.Kind.CAR
	return k


## Nothing slow goes up a flyover.
func _deck_kind(k: Agent.Kind) -> Agent.Kind:
	if k in [Agent.Kind.HANDCART, Agent.Kind.CART, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION, Agent.Kind.COW, Agent.Kind.TRACTOR]:
		return Agent.Kind.SCOOTER if randf() < 0.6 else Agent.Kind.CAR
	return k


func _pick_kind(cls: int) -> Agent.Kind:
	if force_kind >= 0 and randf() < 0.3:
		return force_kind as Agent.Kind
	var mix: Array = MIX[zone]
	var total := 0.0
	for m: float in mix:
		total += m
	var r := randf() * total
	for i in KINDS.size():
		r -= mix[i]
		if r < 0.0:
			var k := KINDS[i]
			# nothing big down the small lanes, no wedding on the highway, one of each rare sight at a time
			if (k == Agent.Kind.BUS and cls > 3) or (k == Agent.Kind.TRUCK and cls > 3) or (k == Agent.Kind.PROCESSION and (cls < 2 or cls > 4)):
				return Agent.Kind.SCOOTER
			if k in [Agent.Kind.PROCESSION, Agent.Kind.AMBULANCE, Agent.Kind.GARBAGE] and _count(k) > 0:
				return Agent.Kind.SCOOTER
			return k
	return Agent.Kind.SCOOTER


func _count(kind: Agent.Kind) -> int:
	var n := 0
	for v in vehicles:
		if v.agent.kind == kind:
			n += 1
	return n


## Processions, vendors, buffalo and sirens make themselves heard when you are close.
func _odd_calls() -> void:
	if not player.active:
		return
	for v in vehicles:
		if CALLS.has(v.agent.kind) and view.grow(-40.0).has_point(v.position) and v.position.distance_squared_to(player.position) < 320.0 * 320.0:
			said.emit(v.agent, Banter.pick(CALLS[v.agent.kind]))
			return


## Stuck drivers think aloud.
func _grumble() -> void:
	if not player.active:
		return
	var near: Array[Vehicle] = []
	for v in vehicles:
		if v.speed < 5.0 and v.halt <= 0.0 and v.agent.kind != Agent.Kind.COW and view.grow(-50.0).has_point(v.position):
			near.append(v)
	if near.size() > 4:
		said.emit(near.pick_random().agent, Banter.pick("jam"))


# --- the player ------------------------------------------------------------------------------

## Horn: people ahead may move over. Scooters usually, buses rarely, cows never. With the pressure
## horn everybody does, further off.
func hear_horn(strong := false) -> void:
	_clear_way(player.agent, 300.0 if strong else 190.0, 1.0 if strong else -1.0)


## Make way for `from` (the player's horn, or an ambulance): vehicles ahead of it move to one side.
## odds < 0 means "by temperament". Returns true if anyone moved.
func _clear_way(from: Agent, reach: float, odds: float) -> bool:
	var d := from.dir
	var moved := false
	var wide := 40.0 if reach > 200.0 else 26.0
	for v in vehicles:
		if v.agent == from or absf(v.agent.lift - from.lift) > 18.0:
			continue
		var rel := v.position - from.pos
		var f := rel.dot(d)
		if f < 0.0 or f > reach or v.yielding > 0.0 or v.steered or v.agent.kind in [Agent.Kind.COW, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION]:
			continue
		if v.agent.kind == Agent.Kind.BUS and odds < 0.0 and from == player.agent:
			continue                      # a city bus owns the lane: an ordinary horn means nothing to it
		var side := rel.dot(Vector2(-d.y, d.x))
		if absf(side) > wide or randf() > (odds if odds >= 0.0 else 0.25 + v.nimble * 0.55):
			continue
		v.yielding = randf_range(1.0, 1.9)
		# sideways is measured along its own road, which may run the other way
		v.yield_side = (1.0 if side >= 0.0 else -1.0) * (1.0 if v.agent.dir.dot(d) >= 0.0 else -1.0)
		v.halt = 0.0
		moved = true
		if from == player.agent and randf() < 0.10:
			said.emit(v.agent, Banter.pick("horn"))
	return moved


## The driver's foot. Finds whoever is right alongside, on the side that has someone, and shoves them
## away. Returns [the vehicle, or null, and whether it was too big to care].
func kick() -> Array:
	var d := player.agent.dir
	var n := Vector2(-d.y, d.x)
	var best: Vehicle = null
	var best_d := INF
	for v in vehicles:
		if v.agent.kind == Agent.Kind.AMBULANCE or v.toppled > 0.0:
			continue                      # not even in Pune
		if absf(v.agent.lift - player.lift) > 18.0:
			continue                      # up on the flyover, or down below it
		var rel := v.position - player.position
		var f := rel.dot(d)
		var s := rel.dot(n)
		var reach := v.agent.half_wid + player.agent.half_wid + 13.0
		if absf(f) > v.agent.half_len + 14.0 or absf(s) > reach or absf(s) < 3.0:
			continue
		var dd := absf(s) + absf(f) * 0.3
		if dd < best_d:
			best_d = dd
			best = v
	if best == null:
		return [null, false]
	var away := n * signf((best.position - player.position).dot(n))
	if best.agent.kind in Vehicle.KICKABLE:
		best.knock(160.0)
		best.linear_velocity += away * (230.0 if best.agent.kind != Agent.Kind.RICKSHAW else 170.0) + player.linear_velocity * 0.2
		best.angular_velocity = randf_range(-3.0, 3.0)
		best.near_done = true
		return [best, false]
	if best.agent.kind in [Agent.Kind.CAR, Agent.Kind.TEMPO, Agent.Kind.GARBAGE]:
		best.knock(60.0)
		best.linear_velocity += away * 50.0
		return [best, false]
	return [best, true]


## A rival rickshaw, put on directed edge de at distance s along it, out of sight, racing for a fare
## further up the same road. Returns it, or null if there is no room for one there.
## A rival rickshaw at s along directed road de, racing for somebody waving at fare_at along fare_de.
## Out of sight, or not at all (null).
func spawn_rival(de: int, s: float, fare_de: int, fare_at: float, quick := 1.15, cab := false) -> Vehicle:
	var e := de >> 1
	if s < 15.0 or s > city.e_length[e] - 10.0 or city.deck.has(e):
		return null
	var v := Vehicle.new()
	if cab:
		# an app cab: it has the fare on its phone already, and it does not stop for lights either
		v.setup(Agent.Kind.CAR, zone)
		v.repaint(Art.cab())
		v.cab = true
		v.horn_sound = "horn_car"
		quick *= 0.97
	else:
		v.setup(Agent.Kind.RICKSHAW, zone)
		v.repaint(Art.rickshaw(4))
	v.rival = true
	v.edge = de
	v.along = s
	v.lane = 0.2
	city.locate(de, s)
	v.offset = _home_offset(v)
	var spot := city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * v.offset
	if view.grow(24.0).has_point(spot) or not _clear_spot(spot, 24.0):
		v.free()
		return null
	v.top_speed *= quick              # quicker than the rest: about 51 to 58 km/h, to your 75
	v.courage = 1.0
	v.nimble = 1.0
	v.obeys = 0.0
	v.stops_at_red = false            # there is a fare waiting
	v.fare_edge = fare_de
	v.fare_at = fare_at
	v.next_edge = _choose_next(v)
	v.place(spot, city.at_dir, v.top_speed * 0.7)
	add_child(v)
	vehicles.append(v)
	_put(v.agent)
	return v


## Something rules.gd drives itself (the mama on his bike, the towing van): part of the traffic, so everyone
## else sees it and makes room, but never driven or taken away by traffic.gd.
func add_steered(kind: Agent.Kind, at: Vector2, dir: Vector2, v0: float, lift := 0.0) -> Vehicle:
	var v := Vehicle.new()
	v.setup(kind, zone)
	v.steered = true
	v.stops_at_red = false
	v.set_lift(lift)
	v.place(at, dir, v0)
	add_child(v)
	vehicles.append(v)
	_put(v.agent)
	return v


func remove_steered(v: Vehicle) -> void:
	vehicles.erase(v)
	v.queue_free()


## A mouthful of pan masala has landed on v. It swerves off your line, as far as its size allows, and
## somebody leans out to say so.
func spat_on(v: Vehicle) -> void:
	var d := player.agent.dir
	var n := Vector2(-d.y, d.x)
	var side := signf((v.position - player.position).dot(n))
	if side == 0.0:
		side = 1.0 if randf() < 0.5 else -1.0
	var push := 0.0
	match v.agent.kind:
		Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.MAMA:
			push = 250.0
		Agent.Kind.RICKSHAW, Agent.Kind.HANDCART:
			push = 210.0
		Agent.Kind.CAR, Agent.Kind.TEMPO, Agent.Kind.GARBAGE, Agent.Kind.AMBULANCE, Agent.Kind.TOW:
			push = 160.0
		Agent.Kind.TRUCK, Agent.Kind.BUS, Agent.Kind.TRACTOR, Agent.Kind.CART:
			push = 80.0
		_:
			push = 20.0                     # a cow considers it, and carries on chewing
	v.spat = 7.0
	v.near_done = true
	if push > 30.0:
		v.knock(push)
		v.linear_velocity += n * side * push + d * push * 0.25
		v.angular_velocity += randf_range(-1.6, 1.6)
	if v.horn_sound != "":
		Game.other_horn(v.horn_sound, 80.0, randf_range(0.85, 1.0))
	var line := "spat"
	if v.agent.kind in [Agent.Kind.COW, Agent.Kind.BUFFALO]:
		line = "cow"
	elif v.agent.kind == Agent.Kind.MAMA:
		line = "mama_spat"
	elif v.cab:
		line = "cab_spat"
	said.emit(v.agent, Banter.pick(line))


## Driving through a pan stain: it slides about.
func skid(v: Vehicle) -> void:
	if v.knocked > 0.0 or v.speed < 30.0 or v.agent.kind in Vehicle.SLOW:
		return
	v.knock(70.0)
	v.angular_velocity = randf_range(-2.6, 2.6)


## The rickshaw ahead has put a hand out of the side. Nobody knows what it means. Whoever is close behind,
## going the same way, brakes hard and pulls over to think about it. Returns them.
func baffle(from: Agent, reach: float) -> Array[Vehicle]:
	var d := from.dir
	var hit: Array[Vehicle] = []
	var who: Vehicle = null
	for v in vehicles:
		if v.agent.kind in [Agent.Kind.COW, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION, Agent.Kind.TOW] or absf(v.agent.lift - from.lift) > 18.0:
			continue
		var rel := v.position - from.pos
		var f := rel.dot(d)
		if f > -8.0 or f < -reach or absf(rel.dot(Vector2(-d.y, d.x))) > 46.0 or v.agent.dir.dot(d) < 0.3:
			continue
		v.halt = maxf(v.halt, randf_range(1.2, 2.4))
		v.speed *= 0.35
		v.pushy = 0.0
		hit.append(v)
		if who == null or randf() < 0.4:
			who = v
	if who != null:
		said.emit(who.agent, Banter.pick("baffled"))
		if who.horn_sound != "":
			Game.other_horn(who.horn_sound, 60.0, randf_range(0.85, 1.0))
	return hit


## A red beacon on the rickshaw's roof: whoever is ahead pulls over to the kerb and stops to let it by.
## Cows, buffalo and processions do not care who you are. Returns the ones that pulled over just now.
func vip(from: Agent, reach: float) -> Array[Vehicle]:
	var d := from.dir
	var hit: Array[Vehicle] = []
	var who: Vehicle = null
	for v in vehicles:
		if v.steered or v.agent.kind in [Agent.Kind.COW, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION, Agent.Kind.AMBULANCE] or absf(v.agent.lift - from.lift) > 18.0:
			continue
		var rel := v.position - from.pos
		var f := rel.dot(d)
		if f < 0.0 or f > reach or absf(rel.dot(Vector2(-d.y, d.x))) > 60.0 or v.halt > 0.3:
			continue
		v.halt = randf_range(1.8, 3.0)
		v.yielding = 0.0
		hit.append(v)
		if who == null or randf() < 0.3:
			who = v
	if who != null and randf() < 0.45:
		said.emit(who.agent, Banter.pick("vip"))
	return hit


## Dhol-tasha on the roof: everyone ahead moves over, as for a Ganpati procession.
func part(from: Agent, reach: float) -> void:
	_clear_way(from, reach, 0.85)


## Fire-crackers going off at `at`: whatever drives into them swerves about, and a cow bolts. seen: the
## vehicles this string has scared already (once each). Returns [how many just now, how many of them rivals].
func scare(at: Vector2, reach: float, seen: Dictionary, talk := true) -> Array:
	var n := 0
	var rivals := 0
	var spoke := 0
	for v in vehicles:
		var id := v.get_instance_id()
		if seen.has(id) or v.agent.lift > 10.0:
			continue
		var rel := v.position - at
		if rel.length_squared() > reach * reach:
			continue
		seen[id] = true
		var away := rel.normalized() if rel.length_squared() > 1.0 else Vector2.from_angle(randf() * TAU)
		match v.agent.kind:
			Agent.Kind.COW, Agent.Kind.BUFFALO:
				v.bolt_dir = away
				v.bolt = randf_range(1.5, 2.5)
				v.follow = false
			Agent.Kind.TRUCK, Agent.Kind.BUS, Agent.Kind.TRACTOR, Agent.Kind.PROCESSION:
				v.speed *= 0.5
				v.halt = maxf(v.halt, 0.8)
			_:
				v.knock(randf_range(80.0, 130.0))
				v.linear_velocity = v.linear_velocity * 0.5 + away * 70.0
				v.angular_velocity = randf_range(-3.4, 3.4)
				v.near_done = true
		n += 1
		if v.rival:
			rivals += 1
		if v.horn_sound != "":
			Game.other_horn(v.horn_sound, 70.0, randf_range(0.9, 1.15))
		if talk and spoke == 0 and randf() < 0.5:
			spoke = 1
			said.emit(v.agent, Banter.pick("cow" if v.agent.kind in [Agent.Kind.COW, Agent.Kind.BUFFALO] else "crackers"))
	return [n, rivals, spoke]


## A bundle of grass on the back of the rickshaw: every cow near enough gets up and follows it.
## on false: the grass has gone, and so has their interest; they stop wherever they are. Returns how many follow.
func lure_cows(to: Agent, reach: float, on: bool) -> int:
	var n := 0
	for v in vehicles:
		if v.agent.kind != Agent.Kind.COW:
			continue
		if not on:
			if v.follow:
				v.follow = false
				v.halt = randf_range(8.0, 20.0)     # and sits down, right there, in the road
				v.want = 0.0
			continue
		if v.follow or (v.position.distance_squared_to(to.pos) < reach * reach and v.bolt <= 0.0):
			if not v.follow:
				v.follow = true
				if randf() < 0.5:
					Game.play("moo", randf_range(0.85, 1.1), -8.0 - v.position.distance_to(to.pos) / 60.0)
			n += 1
	following = n
	return n


## Word of the grass gets round: n cows come from round a corner, out of sight, to follow.
func call_cows(n: int) -> void:
	var made := 0
	for k in n * 12:
		if made >= n:
			return
		var v := _try_spawn(player.position, 260.0, 520.0, false, Agent.Kind.COW)
		if v != null and (v.position - player.position).dot(player.agent.dir) > 120.0 and k < n * 10:
			v.queue_free()                 # one up ahead would not be following: they come from behind
			vehicles.erase(v)
		elif v != null:
			v.follow = true
			made += 1


func hit_by_player(v: Vehicle, force: float) -> void:
	if v.agent.kind != Agent.Kind.COW:
		v.knock(force * clampf(5.0 / v.mass, 0.12, 1.4))
	v.near_done = true
	if force > 45.0 and randf() < 0.75:
		said.emit(v.agent, Banter.crash(v.agent.kind))
	if v.horn_sound != "":
		Game.other_horn(v.horn_sound, 60.0, randf_range(0.9, 1.1))


func _check_near_miss(v: Vehicle) -> void:
	if absf(v.agent.lift - player.lift) > 18.0:
		return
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
			if randf() < 0.22 and v.agent.kind != Agent.Kind.COW:
				said.emit(v.agent, Banter.pick("near"))
	v.side_of_player = now

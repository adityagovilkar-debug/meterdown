class_name Tricks
extends Node2D
## Phase C: driving tricks, four new things to pick up, and running out of CNG.
##
## Tricks. Most need no key, only driving:
##   On two wheels      a fast, hard corner lifts the inside wheels. Josh while it lasts; whoever sits on the
##                      high side may go over it (seats.gd).
##   Handbrake U-turn   hold Space (slide) and swing it round through about 140° from a good speed. Josh, more
##                      at a chowk, and somebody always flies out.
##   Speed breaker flat out   everyone bounces up. If they all come down in their seats again, a bonus.
##   The hand signal    V: the driver's hand goes out of the side, meaning nothing at all. Whoever is close
##                      behind brakes, and pulls over to think about it.
## Things to pick up (pickups.gd): fire-crackers (Z drops a string behind you), a dhol-tasha speaker (traffic
## parts, and people dance, some of them in the road), a red beacon (everyone ahead pulls over) and a bundle
## of grass (every cow near enough follows you, and gets in the way of whoever is behind).
## Out of CNG: now and then on a long ride the tank runs dry. Everybody out to push, to a pump up the road.

signal did(what: String, at: Vector2, n: float)

const TILT_MIN := 0.2           ## seconds up on two wheels before it counts as a trick
const TILT_JOSH := 0.07          ## josh a second, while up on two wheels
const SPIN := 2.45               ## radians (140°) of turn in one slide that make a U-turn
const SPIN_SPEED := 100.0        ## px/s (36 km/h) going into the slide, at least
const SPIN_TIME := 2.4           ## seconds to get it round in
const BREAKER_FAST := 150.0      ## px/s (54 km/h): over a speed breaker faster than this, everyone bounces
const HAND_REACH := 190.0        ## px behind you that the hand signal confuses
const HAND_WAIT := 2.5           ## seconds between signals
const CRACKERS := 2              ## strings of fire-crackers in a pick-up
const CRACKERS_MOST := 6
const FUSE := 0.6                ## seconds from dropping a string to the first bang
const BURN := 2.6                ## and how long it goes on banging
const SCARE := 70.0              ## px from a string going off: vehicles swerve, people jump, cows bolt
const STRING_LEN := 24.0
const PUMP_NEAR := 1500.0        ## px up the road that the CNG pump turns up: 150 to 250 m
const PUMP_FAR := 2500.0
const PUMP_REACH := 42.0         ## px from the pump that counts as there
const FILL := 2.5                ## seconds at the pump
const EMPTY_ODDS := 0.3          ## a ride at least EMPTY_RIDE long runs dry this often
const EMPTY_RIDE := 25000.0      ## px (2.5 km)
const COWS_CALLED := 3           ## cows that come round the corner when you pick up grass
const DANCE_REACH := 230.0
const VIP_REACH := 340.0

var city: City
var player: Player
var traffic: Traffic
var crowd: Crowd
var seats: Seats
var view := Rect2()
var live := false                ## main.gd: only while a ride is on
var dhol := false                ## main.gd keeps these in step with the power-ups
var beacon := false
var grass := false
var strings: Array = []          ## fire-crackers on the road: [where, angle, age, {vehicles already scared}]
var hand := 0.0                  ## seconds left of the driver's hand out of the side
var empty := false               ## out of CNG: everybody out to push
var pump := Vector2.INF          ## where to stop at the CNG pump
var pump_side := Vector2.ZERO    ## and which way the booth is from there
var filling := 0.0
var pushed := 0.0                ## px pushed on this ride
# what happened on this ride, for the paper
var tilt_best := 0.0             ## metres on two wheels, in one go
var tilt_street := ""
var uturns := 0
var landed_all := 0
var swerved := 0                 ## vehicles that drove into fire-crackers
var rivals_scared := 0
var dancers := 0
var pulled := 0                  ## vehicles that pulled over for the beacon
var cows := 0                    ## the most cows following at once
var baffled := 0                 ## vehicles confused by the hand signal (each counted once)
var _seen := {}                  # vehicles already counted, for baffled and pulled

var _tilt_t := 0.0
var _tilt_m := 0.0
var _spin := 0.0
var _spin_t := 0.0
var _spin_in := 0.0
var _spin_off := 0.0
var _spin_wait := 0.0
var _bounced: Array = []
var _bounce_t := -1.0
var _hand_wait := 0.0
var _tick := 0.0
var _clock := 0.0
var _was_grass := false
var _was_dhol := false
var _flashes: Array = []         ## bangs: [where, age]
var _smoke: Array = []           ## [where, age, drift]
var _old_pump := Vector2.INF     ## a pump just used: drawn until it is out of sight
var _talk_t := 0.0               # fire-crackers: one remark every so often, not one from everybody
var _low: Node2D
var _high: Node2D


func setup(c: City, p: Player, t: Traffic, w: Crowd, s: Seats) -> void:
	city = c
	player = p
	traffic = t
	crowd = w
	seats = s
	p.over_breaker.connect(_on_breaker)
	_low = Node2D.new()
	_high = Node2D.new()
	for k in 2:
		var layer: Node2D = [_low, _high][k]
		layer.z_as_relative = false
		layer.z_index = 8 if k == 0 else Streets.FLYOVER_Z + 2
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		layer.draw.connect(_paint.bind(layer, k == 1))
		add_child(layer)


func clear() -> void:
	strings.clear()
	_flashes.clear()
	_smoke.clear()
	hand = 0.0
	refill(false)
	_old_pump = Vector2.INF
	pushed = 0.0
	tilt_best = 0.0
	tilt_street = ""
	uturns = 0
	landed_all = 0
	swerved = 0
	rivals_scared = 0
	dancers = 0
	pulled = 0
	cows = 0
	baffled = 0
	_seen.clear()
	_tilt_t = 0.0
	_tilt_m = 0.0
	_spin_t = 0.0
	_bounce_t = -1.0
	_bounced.clear()
	dhol = false
	beacon = false
	grass = false
	_was_grass = false
	_was_dhol = false
	Game.dhol(false)


func _physics_process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	_strings(delta)
	if live:
		_tilt(delta)
		_uturn(delta)
		_bounce(delta)
		_hand_wait -= delta
		_powers(delta)
		if empty:
			_push(delta)
	hand = maxf(0.0, hand - delta)
	if _old_pump != Vector2.INF and _old_pump.distance_squared_to(player.position) > 1400.0 * 1400.0:
		_old_pump = Vector2.INF
	_low.queue_redraw()
	_high.queue_redraw()


# --- tricks ----------------------------------------------------------------------------------

func _tilt(delta: float) -> void:
	if player.on_two:
		_tilt_t += delta
		_tilt_m += absf(player.speed) * delta / 10.0
		player.josh = minf(1.0, player.josh + TILT_JOSH * delta)
	elif _tilt_t > 0.0:
		if _tilt_t >= TILT_MIN:
			if _tilt_m > tilt_best:
				tilt_best = _tilt_m
				tilt_street = _street()
			did.emit("tilt", player.position, _tilt_m)
		_tilt_t = 0.0
		_tilt_m = 0.0


## Space held, and the rickshaw swung round: a handbrake U-turn, if it got round far enough, fast enough.
func _uturn(delta: float) -> void:
	_spin_wait -= delta
	# still moving, whichever way it points: halfway round a slide it is going sideways
	if player.sliding and player.linear_velocity.length() > 20.0 and player.level == 0:
		if _spin_t <= 0.0:
			_spin_in = absf(player.speed)
			_spin = 0.0
		_spin_t += delta
		_spin += player.angular_velocity * delta
		_spin_off = 0.0
		if absf(_spin) >= SPIN and _spin_in >= SPIN_SPEED and _spin_t <= SPIN_TIME and _spin_wait <= 0.0:
			_spin_wait = 1.5
			_spin_t = 0.0
			uturns += 1
			did.emit("uturn", player.position, 1.0 if _at_chowk() else 0.0)
	else:
		_spin_off += delta
		if _spin_off > 0.3:
			_spin_t = 0.0


func _at_chowk() -> bool:
	city.nearest(player.position, false, player.level)
	var e := city.near_edge
	if e < 0:
		return false
	for end in 2:
		var gap := city.near_along if end == 0 else city.e_length[e] - city.near_along
		if gap < 34.0 and city.ways_out(city.e_a[e] if end == 0 else city.e_b[e]).size() >= 3:
			return true
	return false


## Over a speed breaker: fast enough, and everybody aboard goes up in the air.
func _on_breaker(v: float) -> void:
	if not live or empty or v < BREAKER_FAST or player.level != 0:
		return
	_bounced = seats.seated()
	if _bounced.is_empty():
		return
	seats.hop = 0.6
	_bounce_t = 0.8


## A moment later: did they all come down in their seats?
func _bounce(delta: float) -> void:
	if _bounce_t < 0.0:
		return
	_bounce_t -= delta
	if _bounce_t >= 0.0:
		return
	var out := 0
	for r: Seats.Rider in _bounced:
		if r.state in [Seats.State.FLYING, Seats.State.DAZED, Seats.State.RUNNING]:
			out += 1
	if out == 0:
		landed_all += 1
		did.emit("landed", player.position, float(_bounced.size()))
	else:
		did.emit("breaker", player.position, float(out))
	_bounced.clear()


## V: the hand out of the side. Returns how many behind were baffled by it, or -1 if it is too soon.
func signal_hand() -> int:
	if not live or _hand_wait > 0.0:
		return -1
	_hand_wait = HAND_WAIT
	hand = 1.1
	var who := traffic.baffle(player.agent, HAND_REACH)
	baffled += _new(who, "b")
	did.emit("signal", player.position - player.agent.dir * 40.0, float(who.size()))
	return who.size()


## How many of these vehicles have not been counted for this before.
func _new(list: Array[Vehicle], what: String) -> int:
	var n := 0
	for v in list:
		var key := "%s%d" % [what, v.get_instance_id()]
		if not _seen.has(key):
			_seen[key] = true
			n += 1
	return n


# --- things picked up ------------------------------------------------------------------------

## Z: a string of fire-crackers, lit, dropped behind.
func drop_crackers() -> void:
	var t := player.drawn_at()
	strings.append([t * Vector2(-19.0, 0.0), t.get_rotation() + PI * 0.5 + randf_range(-0.5, 0.5), 0.0, {}])
	Game.play("fuse", randf_range(0.9, 1.1), -6.0)


func _strings(delta: float) -> void:
	for i in range(strings.size() - 1, -1, -1):
		var s: Array = strings[i]
		s[2] += delta
		var age: float = s[2]
		if age > FUSE + BURN + 0.4:
			strings.remove_at(i)
			continue
		if age < FUSE or age > FUSE + BURN:
			continue
		var at: Vector2 = s[0]
		var along := Vector2.from_angle(s[1]) * STRING_LEN
		var lit: Vector2 = at - along * 0.5 + along * ((age - FUSE) / BURN)
		if randf() < delta * 16.0:
			var bang := lit + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
			_flashes.append([bang, 0.0])
			_smoke.append([bang, 0.0, Vector2(randf_range(-6.0, 6.0), randf_range(-9.0, -3.0))])
			if view.grow(200.0).has_point(bang):
				Game.play("cracker", randf_range(0.8, 1.35), -4.0 - bang.distance_to(player.position) / 50.0)
		if live:
			var talk := _clock >= _talk_t
			var hit: Array = traffic.scare(lit, SCARE, s[3], talk)
			if hit[0] > 0:
				swerved += hit[0]
				rivals_scared += hit[1]
				did.emit("crackers", lit, float(hit[0]))
			if crowd.scare(lit, SCARE * 0.8, talk and hit[2] == 0) or hit[2] > 0:
				_talk_t = _clock + 1.6
	for f: Array in _flashes:
		f[1] += delta
	_flashes = _flashes.filter(func(f: Array) -> bool: return f[1] < 0.16)
	for m: Array in _smoke:
		m[1] += delta
		m[0] += m[2] * delta
	_smoke = _smoke.filter(func(m: Array) -> bool: return m[1] < 1.4)


## The dhol, the beacon and the grass, while they last. Every 0.3 s is often enough.
func _powers(delta: float) -> void:
	if dhol != _was_dhol:
		_was_dhol = dhol
		Game.dhol(dhol)
		if dhol:
			crowd.dance_round += 1         # a new dhol: everybody may dance again
	if not grass and _was_grass:
		traffic.lure_cows(player.agent, 0.0, false)     # the grass is gone; so is their interest
	_was_grass = grass
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.3
	if beacon:
		var who := traffic.vip(player.agent, VIP_REACH)
		if not who.is_empty():
			pulled += _new(who, "p")
			did.emit("pulled", player.position + player.agent.dir * 120.0, float(who.size()))
	if dhol:
		traffic.part(player.agent, 270.0)
		var n := crowd.dance(player.position, DANCE_REACH, 3.0)
		if n > 0:
			dancers += n
			did.emit("dance", player.position, float(n))
	if grass:
		var before := traffic.following
		var n := traffic.lure_cows(player.agent, 460.0, true)
		cows = maxi(cows, n)
		if n > before:
			did.emit("cows", player.position, float(n))


## The grass has just been picked up: word gets round, and a few cows come from round the corner.
func call_cows() -> void:
	traffic.call_cows(COWS_CALLED)


# --- out of CNG ------------------------------------------------------------------------------

## The tank is dry. Everybody out to push; the pump is a little way up the road.
## route: the way ahead (empty on a free ride: then up whatever road this is).
func run_dry(route: PackedVector2Array) -> void:
	empty = true
	player.out_of_gas = true
	seats.pushing = true
	filling = 0.0
	if not _pump_on(route, randf_range(PUMP_NEAR, PUMP_FAR)):
		_pump_ahead(randf_range(PUMP_NEAR, PUMP_FAR))
	Game.play("sputter", 1.0, -2.0)
	did.emit("dry", player.position, 0.0)


func _pump_on(route: PackedVector2Array, ahead: float) -> bool:
	var walked := 0.0
	for i in range(1, route.size()):
		var a := route[i - 1]
		var b := route[i]
		var d := a.distance_to(b)
		if walked + d >= ahead:
			return _put_pump(a.lerp(b, (ahead - walked) / maxf(d, 0.1)), (b - a).normalized())
		walked += d
	return false


func _pump_ahead(ahead: float) -> void:
	var at := player.position + player.agent.dir * ahead
	if not _put_pump(at, player.agent.dir):
		_put_pump(player.position + player.agent.dir * 300.0, player.agent.dir)


## at: on a road; dir: the way you would come. The pump goes on your side of it, just off the kerb.
func _put_pump(at: Vector2, dir: Vector2) -> bool:
	city.nearest(at, true)
	if city.near_edge < 0:
		return false
	var e := city.near_edge
	city.locate(e * 2, city.near_along)
	var mid := city.at_point
	var d := city.at_dir if city.at_dir.dot(dir) >= 0.0 else -city.at_dir
	var left := Vector2(d.y, -d.x)          # traffic keeps left, so that is the kerb you are by
	var half := city.e_width[e] * 0.5
	pump = mid + left * maxf(half - 8.0, 2.0)
	pump_side = left
	return true


func _push(delta: float) -> void:
	player.pushers = seats.pushers()
	pushed += absf(player.speed) * delta
	if pump == Vector2.INF:
		return
	if pump.distance_to(player.position) < PUMP_REACH and absf(player.speed) < 30.0:
		if filling == 0.0:
			did.emit("pump", pump, 0.0)
		filling += delta
		if filling >= FILL:
			refill()
	else:
		filling = 0.0


## A full tank, at the pump or from a cylinder picked up in the road: everybody back in.
func refill(tell := true) -> void:
	var was := empty
	empty = false
	filling = 0.0
	if player:
		player.out_of_gas = false
		player.pushers = 0
	if seats:
		seats.pushing = false
	if pump != Vector2.INF:
		_old_pump = pump
	pump = Vector2.INF
	if was and tell:
		did.emit("filled", player.position, pushed / 10.0)


## How far to the pump, in metres (-1 if there is none to go to).
func pump_m() -> float:
	return pump.distance_to(player.position) / 10.0 if pump != Vector2.INF else -1.0


func _street() -> String:
	city.nearest(player.position, false, player.level)
	if city.near_edge < 0:
		return "the road"
	var n := city.road_name(city.near_edge)
	return n[0] if n[0] != "" else "the road"


# --- drawing ---------------------------------------------------------------------------------

func _paint(c: Node2D, high: bool) -> void:
	if player == null:
		return
	var up := player.lift > 2.5
	var r := view.grow(60.0)
	var now := Time.get_ticks_msec() * 0.001
	if not high:
		for p: Vector2 in [pump, _old_pump]:
			if p != Vector2.INF and r.has_point(p):
				_paint_pump(c, p, now)
		for s: Array in strings:
			if r.has_point(s[0]):
				_paint_string(c, s, now)
		for m: Array in _smoke:
			var u: float = m[1] / 1.4
			c.draw_circle(m[0], 4.0 + u * 9.0, Color(0.82, 0.80, 0.78, 0.5 * (1.0 - u)))
		for f: Array in _flashes:
			var u: float = f[1] / 0.16
			var at: Vector2 = f[0]
			c.draw_circle(at, 8.0 + u * 8.0, Color(1.0, 0.55, 0.12, 0.5 * (1.0 - u)))
			c.draw_circle(at, 3.6, Color(1.0, 0.97, 0.8, 1.0 - u))
			for k in 8:
				var a := k * TAU / 8.0 + at.x
				c.draw_line(at + Vector2.from_angle(a) * 3.5, at + Vector2.from_angle(a) * (8.0 + u * 8.0), Color(1.0, 0.85, 0.3, 1.0 - u), 1.2)
	if up == high:
		_paint_rickshaw(c, now)


## What rides on the rickshaw: the beacon, the speaker, the grass, and the driver's hand.
func _paint_rickshaw(c: Node2D, now: float) -> void:
	var t := player.drawn_at()
	if grass:
		c.draw_set_transform_matrix(t * Transform2D(0.0, Vector2(-9.5, 0.0)))
		c.draw_rect(Rect2(-3.4, -5.0, 6.8, 10.0), Color("b8b04a"))
		for k in 7:
			var y := -4.6 + k * 1.5
			c.draw_line(Vector2(-4.2, y), Vector2(3.8 + sin(now * 3.0 + k) * 0.8, y + 0.4), Color("6fae3a") if k % 2 else Color("d8cf6a"), 0.9)
		c.draw_line(Vector2(0.0, -5.4), Vector2(0.0, 5.4), Color("7a5a2a"), 0.9)
	if dhol:
		# a loudspeaker horn on the roof, pointing forwards, pulsing with the beat
		var beat := absf(sin(now * PI * 116.0 / 60.0))
		c.draw_set_transform_matrix(t * Transform2D(0.0, Vector2(1.0, 0.0)))
		c.draw_colored_polygon(PackedVector2Array([Vector2(-2.0, -1.0), Vector2(4.5, -3.6 - beat), Vector2(4.5, 3.6 + beat), Vector2(-2.0, 1.0)]), Color("d8dce0"))
		c.draw_line(Vector2(4.5, -3.6 - beat), Vector2(4.5, 3.6 + beat), Color("6a6e72"), 0.8)
		for k in 2:
			var u := fmod(now * 1.9 + k * 0.5, 1.0)
			c.draw_arc(Vector2(5.0, 0.0), 4.0 + u * 9.0, -0.7, 0.7, 8, Color(1.0, 0.85, 0.3, 0.6 * (1.0 - u)), 0.8)
	if beacon:
		var on := fmod(now * 2.6, 1.0) < 0.5
		c.draw_set_transform_matrix(t * Transform2D(0.0, Vector2(-1.0, 0.0)))
		c.draw_circle(Vector2.ZERO, 22.0 if on else 15.0, Color(1.0, 0.1, 0.1, 0.13 if on else 0.07))
		# the beam, going round
		var a := now * 7.0
		for k in 2:
			var d := a + k * PI
			c.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2.from_angle(d - 0.28) * 30.0, Vector2.from_angle(d + 0.28) * 30.0]), Color(1.0, 0.25, 0.2, 0.22))
		c.draw_circle(Vector2.ZERO, 3.6, Color("4a0e0a"))
		c.draw_circle(Vector2.ZERO, 3.0, Color("ff3b30") if on else Color("c0281e"))
		c.draw_circle(Vector2(-0.8, -0.8), 1.2, Color(1.0, 0.85, 0.85, 0.95 if on else 0.4))
	if hand > 0.0:
		# out of the right-hand side, flapping, meaning nothing whatsoever
		var flap := sin(now * 14.0) * 0.7
		c.draw_set_transform_matrix(t * Transform2D(flap, Vector2(4.0, 5.6)))
		c.draw_line(Vector2.ZERO, Vector2(0.0, 9.0), Color("3a2e1a"), 3.4)
		c.draw_line(Vector2.ZERO, Vector2(0.0, 9.0), Color("c8b06a"), 2.4)
		c.draw_circle(Vector2(0.0, 10.4), 2.1, Color("3a2e1a"))
		c.draw_circle(Vector2(0.0, 10.4), 1.6, Seats.SKIN)
		for k in 4:
			c.draw_line(Vector2(-1.2 + k * 0.8, 11.4), Vector2(-1.6 + k * 1.05, 13.6), Seats.SKIN, 0.7)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A lit string of fire-crackers: red tubes along a fuse, burnt black behind the spark.
func _paint_string(c: Node2D, s: Array, now: float) -> void:
	var age: float = s[2]
	var done := clampf((age - FUSE) / BURN, 0.0, 1.0)
	c.draw_set_transform(s[0], s[1], Vector2.ONE)
	c.draw_line(Vector2(-STRING_LEN * 0.5, 0.0), Vector2(STRING_LEN * 0.5, 0.0), Color("3a2a1a"), 0.9)
	for k in 10:
		var u := (k + 0.5) / 10.0
		var x := -STRING_LEN * 0.5 + u * STRING_LEN
		var side := 1.6 if k % 2 else -1.6
		if u < done:
			c.draw_circle(Vector2(x, side * 0.6), 0.9, Color(0.18, 0.16, 0.15, 0.8))
		else:
			c.draw_line(Vector2(x, 0.0), Vector2(x, side * 1.4), Color("7a1410"), 2.4)
			c.draw_line(Vector2(x, 0.0), Vector2(x, side * 1.3), Color("e8382e"), 1.7)
	if age < FUSE + BURN:
		var spark := Vector2(-STRING_LEN * 0.5 + done * STRING_LEN, 0.0)
		c.draw_circle(spark, 1.2 + 0.6 * sin(now * 40.0), Color(1.0, 0.9, 0.5))
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A CNG pump at the kerb: a booth, a green sign, and a queue of rickshaws that got there first.
func _paint_pump(c: Node2D, p: Vector2, now: float) -> void:
	var out := pump_side if pump_side != Vector2.ZERO else Vector2.UP
	var along := Vector2(-out.y, out.x)
	var booth := p + out * 22.0
	c.draw_set_transform(booth, along.angle(), Vector2.ONE)
	c.draw_rect(Rect2(-13.0 + 2.0, -7.0 + 2.5, 26.0, 14.0), Color(0.07, 0.05, 0.14, 0.35))
	c.draw_rect(Rect2(-13.0, -7.0, 26.0, 14.0), Color("e8e4d8"))
	c.draw_rect(Rect2(-13.0, -7.0, 26.0, 4.5), Color("1f8a4a"))
	c.draw_rect(Rect2(-13.0, -7.0, 26.0, 14.0), Color("2a3a30"), false, 0.7)
	for k in 2:
		c.draw_rect(Rect2(-8.0 + k * 11.0, -1.0, 4.0, 6.0), Color("3a4a5a"))
		c.draw_line(Vector2(-6.0 + k * 11.0, 5.0), Vector2(-6.0 + k * 11.0 + sin(now + k) * 1.5, 10.0), Color("23252b"), 0.7)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
	# the sign, on a pole at the roadside
	var sign_at := p + out * 9.0 - along * 16.0
	c.draw_rect(Rect2(sign_at - Vector2(7.0, 4.0), Vector2(14.0, 8.0)), Color("1f8a4a"))
	c.draw_rect(Rect2(sign_at - Vector2(7.0, 4.0), Vector2(14.0, 8.0)), Color("e8f4ea"), false, 0.7)
	for k in 3:
		c.draw_rect(Rect2(sign_at + Vector2(-5.0 + k * 3.8, -1.6), Vector2(2.6, 3.2)), Color("e8f4ea"), false, 0.6)
	# the queue: three rickshaws nose to tail along the kerb, past the pump
	var tex := Art.rickshaw(0)
	var s := tex.get_size() / Art.SS
	for k in 3:
		var at := p + along * (34.0 + k * 30.0) + out * 2.0
		c.draw_set_transform(at, along.angle(), Vector2.ONE)
		c.draw_texture_rect(tex, Rect2(-s * 0.5, s), false)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
	if pump == p and filling > 0.0:
		var u := clampf(filling / FILL, 0.0, 1.0)
		c.draw_arc(p, 12.0, -PI * 0.5, -PI * 0.5 + TAU * u, 24, Color("4fd07a"), 2.0)

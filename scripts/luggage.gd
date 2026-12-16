class_name Luggage
extends Node2D
## What passengers bring along. A sack of onions or a crate of chickens rides tied on at the back; a sofa
## rides on the roof. Throw the owner out, or crash hard, and the onions spill across the road (other
## drivers skid on them) and the chickens get loose. Drive back to them slowly and they are gathered up:
## fast, and onions squash, and chickens flap out of the way. Whatever is not back in when the owner gets
## out comes off the fare. The sofa sticks out past both sides and swings on corners: scooters and cycles it
## meets go flying, and it does not mind. Cars, buses and crashes knock it about: six knocks, or one big
## crash, and it comes off the roof, and its owner gets out to sit on it.

signal swept(v: Vehicle)                          ## the sofa caught a vehicle
signal spilled(owner: Variant, bag: int, n: int)  ## onions or chickens out on the road
signal gathered(owner: Variant, bag: int)         ## one back in
signal lost_one(owner: Variant, bag: int)         ## one squashed, or run off
signal sofa_off(owner: Variant)                   ## the sofa has come off the roof

const ONIONS := 10
const CHICKENS := 5
const CATCH := 16.0            ## px: this close to the rickshaw, and slow enough, and it is back in
const CATCH_SPEED := 75.0      ## px/s (27 km/h); any faster and onions squash, chickens get out of the way
const SOFA_HALF := 11.5        ## px from the middle of the sofa to each end: 5 px past each side of the rickshaw
const SOFA_HITS := 6           ## knocks (cars, buses, crashes) it takes before it comes off
const SWEEP_SPEED := 45.0      ## px/s (16 km/h) going past each other: slower than that, and it only rubs
const SOFA_CRASH := 140.0      ## a crash this hard takes it off in one go
const STRAY := 1100.0          ## px from the rickshaw: a chicken this far behind is gone for good
const LEASH := 110.0           ## chickens wander, but not far from where they got out
const BACK := Vector2(-15.5, 0.0)   ## where the sack and crate ride, in the rickshaw's frame
const GRAVITY := 560.0


class Loose:
	extends Agent
	var bag := 0                 ## Quirks.Bag.ONIONS or CHICKENS
	var owner: Variant = null    ## the Seats.Rider it belongs to
	var h := 0.0
	var vz := 0.0
	var think := 0.0
	var pace := 0.0
	var home := Vector2.ZERO
	var squashed := -1.0         ## onions: seconds since being run over, or -1
	var gone := false
	var fade := 1.0
	var flap := 0.0


class Fallen:
	extends Agent
	var h := 8.0
	var vz := 130.0
	var spin := 0.0
	var angle := 0.0
	var age := 0.0
	var look: ImageTexture       ## the owner, who comes and sits on it
	var down := false


var player: Player
var traffic: Traffic
var view := Rect2()
var items: Array[Loose] = []
var sacks: Array = []            ## riders whose sack or crate is tied on at the back
var sofa: Variant = null         ## the rider whose sofa is on the roof
var sofa_ang := 0.0              ## how far it has swung round on the roof (radians)
var sofa_slide := 0.0            ## and slid sideways (px)
var fallen: Array[Fallen] = []
var _swing := 0.0
var _hit_at := {}
var _clock := 0.0
var _low := Node2D.new()
var _high := Node2D.new()


func setup(p: Player, t: Traffic) -> void:
	player = p
	traffic = t
	for k in 2:
		var layer: Node2D = [_low, _high][k]
		layer.z_as_relative = false
		layer.z_index = 8 if k == 0 else Streets.FLYOVER_Z + 2
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		layer.draw.connect(_paint.bind(layer, k == 1))
		add_child(layer)


func clear() -> void:
	items.clear()
	sacks.clear()
	sofa = null
	fallen.clear()
	sofa_ang = 0.0
	sofa_slide = 0.0
	_swing = 0.0
	if player:
		player.load_extra = 0.0


## Somebody with luggage has got in for the first time: tie it on.
func tie_on(r: Variant) -> void:
	match r.bag:
		Quirks.Bag.ONIONS, Quirks.Bag.CHICKENS:
			r.bag_in = ONIONS if r.bag == Quirks.Bag.ONIONS else CHICKENS
			sacks.append(r)
		Quirks.Bag.SOFA:
			sofa = r
			sofa_ang = 0.0
			sofa_slide = 0.0
			_swing = 0.0
			player.load_extra = 2.0       # a sofa weighs about as much as two passengers
	queue_redraw()


## Their owner has got out: the luggage goes too, and anything still on the road is lost.
func untie(r: Variant) -> void:
	sacks.erase(r)
	if sofa == r:
		sofa = null
		player.load_extra = 0.0
	for it in items:
		if it.owner == r and not it.gone:
			it.gone = true
			it.fade = 1.0 if it.bag == Quirks.Bag.CHICKENS else 0.0
			r.bag_loose -= 1
			r.bag_lost += 1


func has_sofa() -> bool:
	return sofa != null


## The owner has gone out of the rickshaw, or there was a crash: out it all comes.
func burst(r: Variant) -> void:
	if not sacks.has(r) or r.bag_in <= 0 or player.lift > 2.5:
		return
	var t := player.drawn_at()
	var at := t * BACK
	var n: int = r.bag_in
	for k in n:
		var it := Loose.new()
		it.kind = Agent.Kind.DOG
		it.half_len = 2.0
		it.half_wid = 1.6
		it.bag = r.bag
		it.owner = r
		it.pos = at + Vector2.from_angle(randf() * TAU) * randf_range(0.0, 3.0)
		it.home = at
		var out := Vector2.from_angle(randf() * TAU)
		if r.bag == Quirks.Bag.ONIONS:
			it.vel = player.linear_velocity * randf_range(0.25, 0.5) + out * randf_range(30.0, 90.0)
			it.vz = randf_range(40.0, 110.0)
		else:
			it.vel = player.linear_velocity * 0.4 + out * randf_range(50.0, 110.0)
			it.vz = randf_range(90.0, 160.0)       # a great deal of flapping
			it.think = randf_range(0.5, 1.0)
		it.h = 4.0
		it.dir = out
		it.flap = randf() * 10.0
		items.append(it)
	r.bag_loose += n
	r.bag_in = 0
	spilled.emit(r, r.bag, n)
	Game.play("clank", 0.8 if r.bag == Quirks.Bag.ONIONS else 1.4, -6.0)


## A crash of this force: sacks split, crates spring open, the sofa takes a knock or comes off.
func knocked(force: float) -> void:
	for r in sacks.duplicate():
		if r.state != Seats.State.SEATED:
			continue                       # thrown out already: it went with them
		if force > (80.0 if r.bag == Quirks.Bag.ONIONS else 85.0) and randf() < 0.7:
			burst(r)
	if sofa != null:
		if force > SOFA_CRASH:
			_sofa_falls()
		elif force > 90.0:
			_knock_sofa(1)


func _knock_sofa(n: int) -> void:
	sofa.bag_lost += n
	if sofa.bag_lost >= SOFA_HITS:
		_sofa_falls()


func _sofa_falls() -> void:
	if sofa == null:
		return
	var t := player.drawn_at()
	var side := signf(sofa_slide) if absf(sofa_slide) > 0.5 else (1.0 if randf() < 0.5 else -1.0)
	var f := Fallen.new()
	f.kind = Agent.Kind.CART
	f.half_len = 5.0
	f.half_wid = SOFA_HALF
	f.pos = t * Vector2(-1.0, sofa_slide)
	f.angle = player.rotation + sofa_ang
	f.dir = Vector2.from_angle(f.angle)
	f.vel = player.linear_velocity * 0.75 + t.basis_xform(Vector2(0.0, side)).normalized() * 70.0
	f.spin = randf_range(2.0, 4.5) * side
	f.lift = player.lift
	f.look = sofa.looks[2]
	fallen.append(f)
	var who: Variant = sofa
	sofa = null
	player.load_extra = 0.0
	Game.play("crash", 1.3, -4.0)
	sofa_off.emit(who)


# --- every tick ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	if sofa != null:
		_sofa(delta)
	var space := get_world_2d().direct_space_state
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]
		if it.gone:
			it.fade -= delta * (0.5 if it.bag == Quirks.Bag.CHICKENS else 0.25)
			if it.bag == Quirks.Bag.CHICKENS:
				it.pos += it.dir * 60.0 * delta   # off it goes, for good
				it.flap += delta * 20.0
			if it.fade <= 0.0:
				items.remove_at(i)
			continue
		if it.squashed >= 0.0:
			it.squashed += delta
			continue
		_move(it, delta, space)
		if it.bag == Quirks.Bag.ONIONS:
			_onion(it)
		else:
			_chicken(it, delta)
		if not it.gone and it.squashed < 0.0 and it.bag == Quirks.Bag.CHICKENS:
			traffic.extra.append(it)
	for f in fallen:
		_fallen(f, delta, space)
	_low.queue_redraw()
	_high.queue_redraw()


## Into the air and down, rolling or running, but not through walls.
func _move(it: Loose, delta: float, space: PhysicsDirectSpaceState2D) -> void:
	if it.h > 0.0 or it.vz > 0.0:
		it.vz -= GRAVITY * delta
		it.h = maxf(0.0, it.h + it.vz * delta)
		if it.h <= 0.0 and it.vz < 0.0:
			it.vz = -it.vz * 0.35 if it.vz < -70.0 else 0.0
	var step := it.vel * delta
	if step.length_squared() > 0.0001:
		var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(it.pos, it.pos + step, Streets.SOLID_LAYER))
		if hit.is_empty():
			it.pos += step
		else:
			var n: Vector2 = hit.normal
			it.pos = (hit.position as Vector2) + n * 1.5
			it.vel = it.vel.bounce(n) * 0.4
			it.dir = it.vel.normalized() if it.vel.length() > 1.0 else n
	if it.h <= 0.0 and it.bag == Quirks.Bag.ONIONS:
		it.vel = it.vel.move_toward(Vector2.ZERO, 160.0 * delta)


func _onion(it: Loose) -> void:
	if it.h > 1.5:
		return
	# the rickshaw: slowly, and they are picked up; fast, and they go under the wheels
	if player.lift < 2.5:
		var d := it.pos.distance_to(player.position)
		if d < CATCH and absf(player.speed) < CATCH_SPEED:
			_gather(it)
			return
		if d < 9.0 and absf(player.speed) >= CATCH_SPEED:
			_squash(it)
			player.slick = maxf(player.slick, 0.45)
			return
	for v in traffic.vehicles:
		if v.agent.lift < 2.5 and absf(v.position.x - it.pos.x) < 24.0 and absf(v.position.y - it.pos.y) < 24.0 and _inside(v, it.pos, 1.0):
			_squash(it)
			traffic.skid(v)
			return


func _chicken(it: Loose, delta: float) -> void:
	it.flap += delta * (22.0 if it.h > 0.0 else 9.0)
	var me := player.position
	var away := it.pos - me
	var d := away.length()
	var fast := absf(player.speed) >= CATCH_SPEED
	if d > STRAY or (it.pos.distance_to(it.home) > LEASH * 3.0):
		_lose(it)
		return
	if player.lift < 2.5 and d < CATCH and not fast:
		_gather(it)
		return
	if it.h > 0.0:
		return
	it.think -= delta
	if fast and d < 46.0:
		# a rickshaw at speed: out of the way, with a great deal of noise
		it.dir = (away / maxf(d, 0.01)).rotated(randf_range(-0.7, 0.7))
		it.pace = 120.0
		if it.think < 0.6:
			it.vz = 70.0
			it.h = 0.5
		it.think = 0.6
	elif it.think <= 0.0:
		it.think = randf_range(0.3, 0.9)
		if randf() < 0.3:
			it.pace = 0.0                  # stops to peck at something
		else:
			var to := Vector2.from_angle(randf() * TAU)
			if it.pos.distance_to(it.home) > LEASH:
				to = (it.home - it.pos).normalized().rotated(randf_range(-0.8, 0.8))
			it.dir = to
			it.pace = randf_range(35.0, 75.0)
	it.vel = it.dir * it.pace


func _gather(it: Loose) -> void:
	it.gone = true
	it.fade = 0.0
	var r: Variant = it.owner
	r.bag_loose -= 1
	r.bag_in += 1
	gathered.emit(r, it.bag)
	Game.play("ting", 1.7 if it.bag == Quirks.Bag.ONIONS else 2.0, -9.0)


func _squash(it: Loose) -> void:
	it.squashed = 0.0
	it.gone = true
	it.fade = 1.0
	var r: Variant = it.owner
	r.bag_loose -= 1
	r.bag_lost += 1
	lost_one.emit(r, it.bag)
	Game.play("slap", 1.7, -10.0)


func _lose(it: Loose) -> void:
	it.gone = true
	it.fade = 0.6
	var r: Variant = it.owner
	r.bag_loose -= 1
	r.bag_lost += 1
	lost_one.emit(r, it.bag)


## Is world point p within this vehicle's outline (grown by margin px)?
func _inside(v: Vehicle, p: Vector2, margin: float) -> bool:
	var local := (p - v.position).rotated(-v.rotation)
	return absf(local.x) < v.agent.half_len + margin and absf(local.y) < v.agent.half_wid + margin


## The sofa on the roof: it lags behind every turn and slides out on the outside of a bend, and
## whatever it meets out there gets swept.
func _sofa(delta: float) -> void:
	var lat := player.angular_velocity * player.speed
	var want_slide := clampf(-lat / Player.GRIP_TURN * 4.0, -3.5, 3.5)
	sofa_slide = lerpf(sofa_slide, want_slide, 1.0 - exp(-6.0 * delta))
	# a loosely tied sofa: a spring that the turn keeps pulling round, and that overshoots
	var want := clampf(-player.angular_velocity * 0.35, -0.6, 0.6)
	_swing += ((want - sofa_ang) * 42.0 - _swing * 4.5) * delta
	sofa_ang = clampf(sofa_ang + _swing * delta, -0.85, 0.85)
	if absf(sofa_ang) < 0.2 and absf(sofa_slide) < 1.5:
		return                         # riding straight, scooters duck under it; on a corner it swings out
	var t := player.drawn_at()
	var ends: Array[Vector2] = []
	for y: float in [-SOFA_HALF, -SOFA_HALF + 4.0, SOFA_HALF - 4.0, SOFA_HALF]:
		ends.append(t * (Vector2(-1.0, sofa_slide) + Vector2(0.0, y).rotated(sofa_ang)))
	for v in traffic.vehicles:
		var rel := v.position - player.position
		if absf(rel.x) > 50.0 or absf(rel.y) > 50.0 or absf(v.agent.lift - player.lift) > 10.0:
			continue
		var touched := false
		for e in ends:
			if _inside(v, e, 1.2):
				touched = true
				break
		if not touched:
			continue
		var id := v.get_instance_id()
		if _clock - float(_hit_at.get(id, -9.0)) < 1.6 or (player.linear_velocity - v.linear_velocity).length() < SWEEP_SPEED:
			continue
		_hit_at[id] = _clock
		var small := v.agent.kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.HANDCART, Agent.Kind.CART]
		var out := rel.normalized()
		if small:
			v.knock(170.0)
			v.linear_velocity += out * 130.0
		elif v.agent.kind != Agent.Kind.COW:
			v.knock(60.0)
		Game.play("slap", 0.7, -2.0)
		swept.emit(v)
		if sofa != null and not small:
			_knock_sofa(1)                 # a scooter is soft; a car is not
		if sofa == null:
			return


func _fallen(f: Fallen, delta: float, space: PhysicsDirectSpaceState2D) -> void:
	f.age += delta
	if not f.down:
		f.vz -= GRAVITY * delta
		f.h = maxf(0.0, f.h + f.vz * delta)
		f.angle += f.spin * delta
		var step := f.vel * delta
		var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(f.pos, f.pos + step, Streets.SOLID_LAYER))
		if hit.is_empty():
			f.pos += step
		else:
			f.vel = f.vel.bounce(hit.normal) * 0.3
		if f.h <= 0.0:
			if f.vz < -80.0:
				f.vz = -f.vz * 0.25
				f.vel *= 0.5
				Game.play("land", 0.7, -4.0)
			else:
				f.vz = 0.0
				f.vel = f.vel.move_toward(Vector2.ZERO, 400.0 * delta)
				f.spin = move_toward(f.spin, 0.0, 12.0 * delta)
				if f.vel.length() < 3.0:
					f.down = true
					f.age = 0.0
		f.dir = Vector2.from_angle(f.angle)
	if f.down:
		traffic.extra.append(f)
		# drive into it and you stop
		if player.lift < 2.5 and player.position.distance_to(f.pos) < 13.0 and absf(player.speed) > 40.0:
			player.linear_velocity *= 0.6
			Game.play("clank", 0.7, -6.0)


# --- drawing ---------------------------------------------------------------------------------

func _paint(c: Node2D, high: bool) -> void:
	if player == null:
		return
	var up := player.lift > 2.5
	var r := view.grow(40.0)
	if not high:
		for f in fallen:
			if r.has_point(f.pos):
				var at := f.pos + Vector2(0.0, -f.h * 0.6)
				c.draw_set_transform(f.pos + Vector2(2.0, 2.4), f.angle, Vector2.ONE)
				c.draw_rect(Rect2(-5.0, -SOFA_HALF, 10.0, SOFA_HALF * 2.0), Color(0.07, 0.05, 0.14, 0.35))
				var xf := Transform2D(f.angle, Vector2.ONE * (1.0 + f.h / 60.0), 0.0, at)
				c_sofa(c, xf)
				if f.down and f.age > 1.2:
					# its owner, sitting on it, arms folded, not going anywhere
					var s := f.look.get_size() / Art.SS
					c.draw_set_transform_matrix(xf * Transform2D(PI, Vector2(1.0, 0.0)))
					c.draw_texture_rect(f.look, Rect2(-s * 0.5, s), false)
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
		var now := Time.get_ticks_msec() * 0.001
		for it in items:
			if not r.has_point(it.pos):
				continue
			var a := clampf(it.fade, 0.0, 1.0) if it.gone else 1.0
			if it.bag == Quirks.Bag.ONIONS:
				if it.squashed >= 0.0:
					c_squashed(c, it.pos, a)
				elif not it.gone:
					c.draw_circle(it.pos + Vector2(0.8, 1.0), 1.6, Color(0.07, 0.05, 0.14, 0.35))
					c_onion(c, it.pos + Vector2(0.0, -it.h * 0.5), 1.0)
			else:
				if not it.gone or it.fade > 0.0:
					c.draw_circle(it.pos + Vector2(0.9, 1.2), 1.8, Color(0.07, 0.05, 0.14, 0.3 * a))
					c_chicken(c, it.pos + Vector2(0.0, -it.h * 0.5), it.dir.angle(), it.flap + now, a)
	if up == high:
		_paint_aboard(c)


## Tied on at the back, and up on the roof.
func _paint_aboard(c: Node2D) -> void:
	var t := player.drawn_at()
	var k := 0
	for r in sacks:
		var at := Vector2(BACK.x, -3.4 if k == 0 else 3.4) if sacks.size() > 1 else BACK
		k += 1
		if r.bag == Quirks.Bag.ONIONS:
			c_sack(c, t * Transform2D(0.0, at), r.bag_in)
		else:
			c_crate(c, t * Transform2D(0.0, at), r.bag_in, Time.get_ticks_msec() * 0.001)
	if sofa != null:
		var xf := t * Transform2D(sofa_ang, Vector2(-1.0, sofa_slide))
		c.draw_set_transform_matrix(Transform2D(0.0, Vector2(1.6, 2.0)) * t * Transform2D(sofa_ang, Vector2(-1.0, sofa_slide)))
		c.draw_rect(Rect2(-5.0, -SOFA_HALF, 10.0, SOFA_HALF * 2.0), Color(0.07, 0.05, 0.14, 0.32))
		c_sofa(c, xf, true)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A three-seater in maroon velvet, its long side across the rickshaw. ropes: tied on.
static func c_sofa(c: CanvasItem, xf: Transform2D, ropes := false) -> void:
	var body := Color("8c2f45")
	var dark := Color("5e1f2e")
	var seam := Color("b85a6e")
	c.draw_set_transform_matrix(xf)
	c.draw_rect(Rect2(-4.6, -SOFA_HALF, 9.2, SOFA_HALF * 2.0), body)
	c.draw_rect(Rect2(-4.6, -SOFA_HALF, 2.8, SOFA_HALF * 2.0), dark)          # the back
	c.draw_rect(Rect2(-4.6, -SOFA_HALF, 9.2, 2.5), dark)                       # and the arms
	c.draw_rect(Rect2(-4.6, SOFA_HALF - 2.5, 9.2, 2.5), dark)
	for y: float in [-3.6, 3.6]:
		c.draw_line(Vector2(-1.8, y), Vector2(4.6, y), seam, 0.6)
	c.draw_rect(Rect2(-4.6, -SOFA_HALF, 9.2, SOFA_HALF * 2.0), Color("2a1016"), false, 0.6)
	if ropes:
		for y: float in [-7.0, 7.0]:
			c.draw_line(Vector2(-5.4, y), Vector2(5.4, y + 0.8), Color("e8dcc0"), 0.7)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A jute sack of onions; n: how many are still in it.
static func c_sack(c: CanvasItem, xf: Transform2D, n: int) -> void:
	c.draw_set_transform_matrix(xf * Transform2D(0.0, Vector2(1.0, 0.85), 0.0, Vector2.ZERO))
	var full := clampf(n / float(ONIONS), 0.25, 1.0)
	c.draw_circle(Vector2(0.6, 0.8), 3.8 * full + 0.6, Color(0.07, 0.05, 0.14, 0.35))
	c.draw_circle(Vector2.ZERO, 3.6 * full + 0.6, Color("b08a55"))
	c.draw_circle(Vector2(-0.8, -0.7), 1.6 * full, Color("c9a66c"))
	c.draw_circle(Vector2(-3.4 * full, 0.0), 0.9, Color("7a5a32"))           # the tie
	if n > 0:
		c_onion(c, Vector2(-2.4 * full, 1.2), 0.75)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A wooden crate of chickens, heads poking out between the slats.
static func c_crate(c: CanvasItem, xf: Transform2D, n: int, now: float) -> void:
	c.draw_set_transform_matrix(xf)
	c.draw_rect(Rect2(-2.6, -3.4, 6.2, 7.6), Color(0.07, 0.05, 0.14, 0.35))
	c.draw_rect(Rect2(-3.2, -3.8, 6.4, 7.6), Color("a3743f"))
	for x: float in [-1.6, 0.0, 1.6]:
		c.draw_line(Vector2(x, -3.8), Vector2(x, 3.8), Color("6e4a22"), 0.5)
	c.draw_rect(Rect2(-3.2, -3.8, 6.4, 7.6), Color("4e3216"), false, 0.5)
	for k in mini(n, 5):
		var p := Vector2(-2.0 + (k % 3) * 2.0, -2.0 + (k / 3) * 3.6) + Vector2(sin(now * 7.0 + k * 2.1), 0.0) * 0.4
		c.draw_circle(p, 0.95, Color("f6f2e8"))
		c.draw_circle(p + Vector2(0.0, -0.8), 0.45, Color("d8302a"))
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


static func c_onion(c: CanvasItem, at: Vector2, k: float) -> void:
	c.draw_circle(at, 1.55 * k, Color("9b3b62"))
	c.draw_circle(at + Vector2(-0.45, -0.45) * k, 0.6 * k, Color("cf7a9c"))
	c.draw_line(at + Vector2(0.9, -0.9) * k, at + Vector2(1.6, -1.6) * k, Color("6f8a3a"), 0.4)


static func c_squashed(c: CanvasItem, at: Vector2, a: float) -> void:
	c.draw_set_transform(at, 0.6, Vector2(1.4, 0.8))
	c.draw_circle(Vector2.ZERO, 2.1, Color(0.85, 0.65, 0.75, 0.75 * a))
	c.draw_circle(Vector2(0.5, 0.2), 1.0, Color(0.95, 0.9, 0.92, 0.7 * a))
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A hen, seen from above: body, tail, head with comb and beak, and wings going like anything.
static func c_chicken(c: CanvasItem, at: Vector2, angle: float, flap: float, a := 1.0, base := Transform2D.IDENTITY) -> void:
	c.draw_set_transform_matrix(base * Transform2D(angle, at))
	var w := 1.2 + absf(sin(flap)) * 1.6
	var white := Color(0.97, 0.95, 0.9, a)
	c.draw_colored_polygon(PackedVector2Array([Vector2(0.4, -0.6), Vector2(-0.8, -0.8 - w), Vector2(-1.4, -0.4)]), Color(0.86, 0.83, 0.76, a))
	c.draw_colored_polygon(PackedVector2Array([Vector2(0.4, 0.6), Vector2(-0.8, 0.8 + w), Vector2(-1.4, 0.4)]), Color(0.86, 0.83, 0.76, a))
	c.draw_set_transform_matrix(base * Transform2D(angle, Vector2(1.25, 0.9), 0.0, at))
	c.draw_circle(Vector2.ZERO, 1.6, white)
	c.draw_set_transform_matrix(base * Transform2D(angle, at))
	c.draw_circle(Vector2(-2.0, 0.0), 0.8, Color(0.25, 0.2, 0.18, a))       # tail
	c.draw_circle(Vector2(1.9, 0.0), 0.95, white)                           # head
	c.draw_circle(Vector2(1.9, 0.0), 0.45, Color(0.85, 0.18, 0.16, a))       # comb
	c.draw_colored_polygon(PackedVector2Array([Vector2(2.7, -0.35), Vector2(3.5, 0.0), Vector2(2.7, 0.35)]), Color(0.95, 0.72, 0.15, a))
	c.draw_set_transform_matrix(base)

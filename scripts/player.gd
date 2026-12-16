class_name Player
extends RigidBody2D
## Your auto-rickshaw. Short, turns on a coin when slow, slides if you ask it to, tips if you push it.
## Seven horsepower and four gears: it pulls away briskly and takes its time over the last few km/h. Its brakes
## are drums: they bite, the nose dips, and from speed the wheels lock and it skids.

signal crashed(force: float, other: Node)
signal toppled_scooters(count: int)
signal jolted(strength: float)
signal over_breaker(v: float)    ## just went over a speed breaker at v px/s
signal shifted(gear: int)        ## changed up a gear (0 … 3)
signal locked_up                 ## stamped on the brakes at speed: the wheels lock

const LAYER := 4
const DECK_LAYER := 32           ## its physics layer while up on a flyover
const TOP := 210.0               ## px/s: 76 km/h
const TOP_JOSH := 290.0          ## 104 km/h with a burst
const REVERSE := 62.0
const PUSH := 170.0              ## px/s²: only for pushing it now (out of CNG); the engine goes by GEAR_PULL
const GEAR_TOP: Array[float] = [0.30, 0.55, 0.80, 1.0]          ## share of TOP each gear runs to: 23, 42, 61, 76 km/h
const GEAR_PULL: Array[float] = [150.0, 104.0, 70.0, 46.0]      ## px/s² each gear pulls with at its best
const SHIFT := 0.18              ## s with no drive while the driver changes up
const BURST_PULL := 110.0        ## px/s²: the least a josh burst pulls with, even in top gear
const BRAKE := 170.0             ## px/s²: a full stop from 72 km/h takes about 1.2 s and 12 m
const BRAKE_BITE := 0.12         ## s for the brakes to bite fully
const LOCK_SPEED := 120.0        ## px/s (43 km/h): stamp on the brakes faster than this and the wheels lock
const LOCK_STEER := 0.6          ## share of the steering left while they are locked
const REVERSE_WAIT := 0.35       ## s stopped with the brake held before it goes backwards
const TURN_RADIUS := 33.0
const GRIP_TURN := 230.0         ## sideways pull it can hold before it runs wide (px/s², about 2.3 g)
const SLIDE_GRIP := 2.6          ## how much more it can swing round with the handbrake on
const SETTLE_SLOW := 8.5         ## how fast a sideways slide dies away at low speed …
const SETTLE_FAST := 5.0         ## … and at top speed, where the back steps out a little in a hard corner
const CLIMB := 3.2               ## top speed lost per unit of slope: a 6% climb takes a fifth off
const PULL := 5.0                ## and pulling power lost per unit of slope
const TILT_SPEED := 140.0        ## px/s (50 km/h): slower than this, it stays on three wheels
const TILT_PULL := 0.80          ## share of the grip a corner must use before the inside wheels lift
const TILT_RISE := 3.0           ## how fast they lift (a quick flick of the wheel does not do it; holding a corner does)
const PUSHED: Array[float] = [25.0, 40.0, 52.0, 62.0, 70.0]   ## px/s it can be pushed at, by 0 … 4+ people

var agent := Agent.new()
var city: City
var streets: Streets
var active := false
var speed := 0.0                 ## forwards, px/s
var josh := 0.35                 ## 0 … 1, spent on bursts
var boosting := false
var condition := 1.0             ## 0 … 1
var honking := false
var surface := City.Surface.ROAD
var level := 0                   ## 0 on the ground, 1 up on a flyover deck
var lift := 0.0                  ## how high it is (City.deck_top on a full deck)
var _deck_g := 0.0
var free_burst := false          ## a full tank of CNG: bursts cost no josh
var bursts_locked := false       ## the driver badly needs a urinal and cannot concentrate
var wet := 0.0                   ## rain: less grip, longer slides
var grade := 0.0                 ## the slope ahead: 0.06 a 6% climb, negative going down (City.grade)
var load := 1                    ## people aboard: every one past the first makes it slower to pick up
var load_extra := 0.0            ## luggage, counted in passengers (a sofa on the roof is two)
var slick := 0.0                 ## seconds left sliding on a pan stain
var tilt := 0.0                  ## -1 … 1: up on two wheels, and which way (the sign of the turn)
var on_two := false              ## far enough up on two wheels to count
var sliding := false             ## the handbrake (Space) is on
var out_of_gas := false          ## no CNG: it goes only as fast as the passengers can push it
var pushers := 0                 ## and that is how many are pushing
var gear := 0                    ## 0 … 3
var rpm := 0.0                   ## 0 … 1 through the gear (a burst takes it past 1)
var shifting := false            ## changing up just now: no drive
var skidding := false            ## brakes locked at speed
var long_acc := 0.0              ## px/s², smoothed: positive pulling away, negative braking
var pitch := 0.0                 ## the body on its springs: + nose down (braking), - squatting (pulling away)
var held := 0.0                  ## seconds the traffic mama keeps you pulled over: no gas (rules.gd)
var towed_by: Vehicle = null     ## the towing van that has hooked on and is dragging it away (rules.gd)

# the test driver sets these instead of the keyboard
var auto := false
var auto_gas := 0.0
var auto_turn := 0.0
var auto_josh := false
var auto_slide := false

var _before := Vector2.ZERO      # velocity we asked for, to judge how hard a hit was
var _hit_wait := 0.0
var _jolt_wait := 0.0
var _hop := 0.0
var _lean := 0.0
var _turn := 0.0
var _gear_wait := 0.0
var _brake_t := 0.0
var _stop_t := 0.0
var _rev_ok := false
var _brake_was := false
var _speed_was := 0.0
var _pitch_v := 0.0
var _breaker_side := {}
var _sprite := Sprite2D.new()
var _shadow := Sprite2D.new()
var _dust: CPUParticles2D
var _smoke: CPUParticles2D
var _leg := Sprite2D.new()
var _leg_t := 0.0
var _spray: CPUParticles2D


func setup(c: City, s: Streets) -> void:
	city = c
	streets = s
	agent.kind = Agent.Kind.PLAYER
	agent.body = self
	agent.half_len = 13.5
	agent.half_wid = 6.6
	mass = 3.4
	gravity_scale = 0.0
	can_sleep = false
	collision_layer = LAYER
	collision_mask = Streets.SOLID_LAYER | Vehicle.LAYER
	contact_monitor = true
	max_contacts_reported = 6
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	var mat := PhysicsMaterial.new()
	mat.friction = 0.05
	mat.bounce = 0.22
	physics_material_override = mat
	var cap := CapsuleShape2D.new()
	cap.radius = agent.half_wid
	cap.height = agent.half_len * 2.0
	var cs := CollisionShape2D.new()
	cs.shape = cap
	cs.rotation = PI / 2.0
	add_child(cs)
	_dust = _puffs(Color(0.80, 0.70, 0.54, 0.5), 26, 0.55)
	_smoke = _puffs(Color(0.32, 0.32, 0.35, 0.5), 18, 0.9)
	_spray = _puffs(Color(0.80, 0.86, 0.95, 0.45), 30, 0.4)
	_leg.texture = Art.leg()
	_leg.scale = Vector2.ONE / Art.SS
	_leg.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_leg.visible = false
	_leg.z_index = -1
	add_child(_leg)
	for sp: Sprite2D in [_shadow, _sprite]:
		sp.texture = Art.rickshaw(9)
		sp.scale = Vector2.ONE / Art.SS
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(sp)
	_shadow.modulate = Color(0.07, 0.05, 0.14, 0.48)
	_shadow.z_index = -1
	z_index = 7
	body_entered.connect(_on_hit)


func _puffs(color: Color, count: int, life: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = count
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.position = Vector2(-13, 0)
	p.direction = Vector2.LEFT
	p.spread = 38.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 26.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	p.color = color
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	p.z_index = -1
	add_child(p)
	return p


## Up a ramp onto a flyover, or back down at its foot. The level decides what it can hit and how it is drawn.
func _check_level(fwd: Vector2) -> void:
	var on := city.deck_at(position, 12.0)
	var h := city.deck_h if on else 0.0
	if level == 0:
		# up the ramp from its foot, lined up with it; or, if it came in at an angle and is now between the low
		# walls of the ramp with no road of the ground under it, on the ramp anyway, rather than boxed in
		if on and city.deck_side < -2.0:
			var lined_up := absf(fwd.dot(city.deck_dir)) > 0.6
			if (h < 0.1 and lined_up) or (h >= 0.08 and h < 0.55 and not _on_ground_road()):
				set_level(1)
	elif not on or city.deck_side > 8.0 or h < 0.03:
		set_level(0)
	_deck_g = city.deck_slope(city.deck_edge, city.deck_along) * signf(fwd.dot(city.deck_dir)) if level == 1 and on else 0.0
	lift = city.deck_top * h if level == 1 else 0.0
	agent.lift = lift


## On a road of the ground (not any part of a flyover)? Leaves city.deck_* as they were.
func _on_ground_road() -> bool:
	city.nearest(position, false, 2)
	return city.near_edge >= 0 and city.near_dist < -4.0


func set_level(to: int) -> void:
	level = to
	collision_layer = DECK_LAYER if to == 1 else LAYER
	collision_mask = (Streets.DECK_LAYER | Vehicle.DECK_LAYER) if to == 1 else (Streets.SOLID_LAYER | Vehicle.LAYER)
	z_index = Streets.FLYOVER_Z + 1 if to == 1 else 7
	if to == 0:
		lift = 0.0
		agent.lift = 0.0


func place(p: Vector2, dir: Vector2) -> void:
	set_level(0)
	position = p
	rotation = dir.angle()
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	# a moving body must be told directly, or the physics step puts it back
	PhysicsServer2D.body_set_state(get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rotation, p))
	_before = Vector2.ZERO
	speed = 0.0
	josh = 0.35
	condition = 1.0
	boosting = false
	_hop = 0.0
	tilt = 0.0
	on_two = false
	gear = 0
	rpm = 0.0
	skidding = false
	long_acc = 0.0
	pitch = 0.0
	_pitch_v = 0.0
	_speed_was = 0.0
	_breaker_side.clear()
	held = 0.0
	towed_by = null
	_sync()


## Hooked onto a towing van (v), or let go of (null). While hooked it goes where the van goes, nose in the air.
func tow(v: Vehicle) -> void:
	towed_by = v
	if v != null:
		Game.play("clank", 0.7, -2.0)


func _physics_process(delta: float) -> void:
	var fwd := Vector2.from_angle(rotation)
	var right := fwd.orthogonal() * -1.0
	speed = linear_velocity.dot(fwd)
	var slip := linear_velocity.dot(right)
	var gas := 0.0
	var brake := 0.0
	var steer := 0.0
	var slide := false
	honking = false
	var want_josh := false
	if active:
		if auto:
			gas = maxf(auto_gas, 0.0)
			brake = maxf(-auto_gas, 0.0)
			steer = auto_turn
			want_josh = auto_josh
			slide = auto_slide
			honking = Input.is_action_pressed("horn")
		else:
			gas = Input.get_action_strength("accelerate")
			brake = Input.get_action_strength("brake")
			steer = Input.get_axis("left", "right")
			slide = Input.is_action_pressed("slide")
			honking = Input.is_action_pressed("horn")
			want_josh = Input.is_action_pressed("josh")
	if held > 0.0 or towed_by != null:
		held = maxf(0.0, held - delta)
		gas = 0.0
		brake = 0.7 if towed_by == null else 0.0
		want_josh = false
		slide = false
		steer = 0.0

	_check_level(fwd)
	city.nearest(position, false, level)
	surface = city.surface()
	var was := boosting
	sliding = slide
	boosting = want_josh and (free_burst or josh > (0.0 if boosting else 0.12)) and gas > 0.1 and not bursts_locked and not out_of_gas
	if boosting and not free_burst:
		josh = maxf(0.0, josh - delta * 0.30)
		if not was:
			Game.play("josh", 1.0, -8.0)

	# speed
	var top := TOP_JOSH if boosting else TOP
	top *= lerpf(0.72, 1.0, clampf(condition / 0.4, 0.0, 1.0))
	if surface == City.Surface.FOOTPATH:
		top *= 0.82
	elif surface == City.Surface.DIRT:
		top *= 0.60
	# hills: seven horsepower and three people make a climb slow work; coming down, it runs away with you
	grade = city.grade(position, fwd) + _deck_g
	top *= clampf(1.0 - grade * CLIMB, 0.5, 1.22)
	var crammed := maxf(0.0, load + load_extra - 1.0)
	top *= 1.0 - 0.02 * crammed
	# four gears, changed up by hand at the top of each, with a moment of no drive while it happens
	var ahead_speed := maxf(speed, 0.0)
	_gear_wait = maxf(0.0, _gear_wait - delta)
	if gear < 3 and ahead_speed > GEAR_TOP[gear] * TOP * 0.97 and gas > 0.1 and not out_of_gas:
		gear += 1
		_gear_wait = SHIFT
		shifted.emit(gear)
	elif gear > 0 and ahead_speed < GEAR_TOP[gear - 1] * TOP * 0.72:
		gear -= 1
	rpm = ahead_speed / (GEAR_TOP[gear] * TOP)
	shifting = _gear_wait > 0.0
	var drive: float = GEAR_PULL[gear] * clampf(1.05 - 0.45 * rpm * rpm, 0.35, 1.0)
	if boosting:
		drive = maxf(drive * 1.65, BURST_PULL)
	if out_of_gas:
		# the engine is dead: gas means "push, everybody"
		top = minf(top, PUSHED[mini(pushers, PUSHED.size() - 1)] * clampf(1.0 - grade * CLIMB * 1.5, 0.4, 1.6))
		drive = PUSH * 0.4
	elif shifting:
		drive = 0.0
	if gas > 0.0 and speed < top:
		speed += drive / (1.0 + 0.09 * crammed) * gas * clampf(1.0 - grade * PULL, 0.3, 1.6) * delta
	if speed > top:
		speed = move_toward(speed, top, 210.0 * delta)
	# drum brakes: they bite over a moment, lock the wheels if stamped on at speed, and only once it has
	# stood still for a moment with the brake held does it go backwards
	var fresh := brake > 0.0 and not _brake_was
	_brake_was = brake > 0.0
	var was_skidding := skidding
	skidding = false
	if brake > 0.0:
		if speed > 4.0:
			_brake_t += delta
			_stop_t = 0.0
			var bite := clampf(0.4 + 0.6 * _brake_t / BRAKE_BITE, 0.0, 1.0)
			skidding = brake > 0.6 and speed > LOCK_SPEED and level == 0 and surface != City.Surface.DIRT
			speed = maxf(0.0, speed - BRAKE * brake * bite * (0.9 if skidding else 1.0) * delta)
		else:
			if fresh and speed > -8.0:
				_rev_ok = true              # a fresh press when already stopped: straight into reverse
			_stop_t += delta
			if _rev_ok or _stop_t >= REVERSE_WAIT:
				_rev_ok = true
				speed = maxf(speed - 110.0 * brake * delta, -REVERSE)
	else:
		_brake_t = 0.0
		_stop_t = 0.0
		_rev_ok = false
	if skidding and not was_skidding:
		locked_up.emit()
	if gas == 0.0 and brake == 0.0:
		# downhill it coasts; uphill it stops sooner
		speed = move_toward(speed, 0.0, (34.0 + absf(speed) * 0.30) * clampf(1.0 + grade * 6.0, 0.35, 1.8) * delta)
	if slide:
		speed = move_toward(speed, 0.0, 95.0 * delta)

	# steering: tight when slow, held back by grip when fast
	var fast := clampf(absf(speed) / TOP, 0.0, 1.0)
	_turn = move_toward(_turn, steer, delta * (lerpf(9.0, 6.0, fast) if absf(steer) > absf(_turn) else 12.0))
	slick = maxf(0.0, slick - delta)
	var greasy := maxf(wet, 1.0 if slick > 0.0 else 0.0)
	var hold := GRIP_TURN * (SLIDE_GRIP if slide else 1.0) * (1.0 - 0.3 * greasy)
	var v_turn := absf(speed)
	var sense := signf(speed)
	if slide and speed > -40.0:
		# handbrake on: the nose swings round on the way it is still going, even once it points across it
		v_turn = maxf(v_turn, linear_velocity.length())
		sense = 1.0
	var most := minf(v_turn / TURN_RADIUS, hold / maxf(v_turn, 1.0))
	if skidding:
		most *= LOCK_STEER
	angular_velocity = lerpf(angular_velocity, _turn * most * sense, clampf(delta * 11.0, 0.0, 1.0))
	# hard and fast round a corner, the inside wheels come up off the road
	var pull := absf(angular_velocity * speed) / GRIP_TURN
	var want_tilt := clampf((pull - TILT_PULL) / 0.12, 0.0, 1.0) if speed > TILT_SPEED and level == 0 and not slide else 0.0
	tilt = move_toward(tilt, want_tilt * signf(angular_velocity), delta * (TILT_RISE if want_tilt > absf(tilt) else 3.5))
	on_two = absf(tilt) > 0.5
	var settle := 2.1 if slide else lerpf(lerpf(SETTLE_SLOW, SETTLE_FAST, fast), 4.2, greasy)
	if skidding:
		settle = minf(settle, 3.0)
	slip *= exp(-settle * delta)
	linear_velocity = fwd * speed + right * slip
	if towed_by != null and is_instance_valid(towed_by):
		# on the hook: pulled along behind the van by its front wheels
		var vd := Vector2.from_angle(towed_by.rotation)
		var hitch := towed_by.position - vd * (towed_by.agent.half_len + agent.half_len + 3.0)
		linear_velocity = towed_by.linear_velocity + (hitch - position) * 9.0
		angular_velocity = clampf(angle_difference(rotation, towed_by.rotation) * 5.0, -2.5, 2.5)
		speed = linear_velocity.dot(fwd)
		tilt = 0.0
	# the body on its springs: it dips under braking and squats pulling away, and bobs back
	long_acc = lerpf(long_acc, (speed - _speed_was) / maxf(delta, 0.001), clampf(delta * 12.0, 0.0, 1.0))
	_speed_was = speed
	var want_pitch := clampf(-long_acc / BRAKE, -0.7, 1.0) if absf(speed) > 3.0 or absf(long_acc) > 30.0 else 0.0
	_pitch_v += ((want_pitch - pitch) * 150.0 - _pitch_v * 15.0) * delta
	pitch = clampf(pitch + _pitch_v * delta, -1.2, 1.4)
	if towed_by != null:
		pitch = move_toward(pitch, -1.2, delta * 4.0)     # the front wheel up on the hook

	_hit_wait -= delta
	_jolt_wait -= delta
	_hop = maxf(0.0, _hop - delta * 3.6)
	_road_feel()
	_lean = lerpf(_lean, clampf(-angular_velocity * speed / 520.0, -1.0, 1.0), delta * 8.0)
	_dust.emitting = absf(speed) > 60.0 and (surface == City.Surface.DIRT or slide or on_two or skidding or absf(slip) > 45.0)
	_smoke.emitting = condition < 0.35
	_spray.emitting = wet > 0.3 and absf(speed) > 70.0 and surface != City.Surface.DIRT
	if _leg_t > 0.0:
		_leg_t -= delta
		_leg.visible = _leg_t > 0.0
	_before = linear_velocity
	_sync()


## Out goes the foot, to one side (1 right, -1 left), for a moment.
## Where the rickshaw is drawn (with its lean, hop and height), for things that ride on it.
func drawn_at() -> Transform2D:
	return Transform2D(rotation, _sprite.global_position)


func show_leg(side: float) -> void:
	_leg_t = 0.28
	_leg.visible = true
	_leg.rotation = PI / 2.0 * side
	_leg.position = Vector2(-1.0, side * 9.5)


func _sync() -> void:
	agent.pos = position
	agent.vel = linear_velocity
	agent.dir = Vector2.from_angle(rotation)
	# leaning into a bend lifts the inside wheel: the roof moves, the shadow spreads
	var up := sin(_hop * PI) * 5.0
	# up on a flyover it leans away from the camera like the deck under it
	var raised := ((position - Streets.cam) * (lift / (Streets.EYE - lift))).rotated(-rotation) if lift > 0.5 else Vector2.ZERO
	# up on two wheels it rolls right over towards the outside of the turn
	var roll := -tilt * 3.6
	_sprite.position = Vector2(pitch * 2.4, _lean * 2.4 + roll) + Vector2(-0.4, -0.7).rotated(-rotation) * up + raised
	_sprite.scale = Vector2(1.0 + up * 0.02 - absf(pitch) * 0.035, 1.0 - absf(_lean) * 0.10 - absf(tilt) * 0.30 + up * 0.02) / Art.SS
	_shadow.position = Vector2(2.8 + up * 0.5, 3.4 + up * 0.5).rotated(-rotation) - Vector2(pitch * 0.8, _lean * 1.5 + roll * 0.9) + raised


## Potholes, speed breakers, parked scooters, carts.
func _road_feel() -> void:
	var sq := streets.square_at(position)
	if sq == null:
		return
	var v := absf(speed)
	if _jolt_wait <= 0.0 and v > 40.0:
		for h in sq.potholes:
			if position.distance_squared_to(Vector2(h.x, h.y)) < (h.z + 5.0) * (h.z + 5.0):
				_jolt(0.35 + v / 400.0, 0.80)
				break
	for i in sq.breakers.size():
		var b: Array = sq.breakers[i]
		var rel: Vector2 = position - b[0]
		if absf(rel.x) > 70.0 or absf(rel.y) > 70.0:
			_breaker_side.erase(b)
			continue
		var f: float = rel.dot(b[1])
		var now := signf(f)
		if _breaker_side.has(b) and _breaker_side[b] != now and absf(rel.cross(b[1])) < b[2] + 4.0:
			_hop = maxf(_hop, clampf(v / 170.0, 0.15, 1.0))
			over_breaker.emit(v)
			if v > 95.0:
				_jolt(v / 260.0, 0.74)
			elif v > 25.0:
				Game.play("jolt", 1.3, -16.0)
		_breaker_side[b] = now
	if sq.props:
		if v > 30.0:
			var n := sq.props.bump(position + agent.dir * 7.0 * signf(speed), 10.5)
			if n > 0:
				linear_velocity *= 0.84
				Game.play("clank", randf_range(0.8, 1.1), -4.0)
				toppled_scooters.emit(n)
		var s := sq.props.solid_near(position, 7.5)
		if not s.is_empty():
			var out: Vector2 = (position - s[0]).normalized()
			var into := -linear_velocity.dot(out)
			if into > 0.0:
				linear_velocity += out * into * 1.25
				if into > 40.0 and _hit_wait <= 0.0:
					_hit_wait = 0.35
					crashed.emit(into, null)


func _jolt(strength: float, keep: float) -> void:
	_jolt_wait = 0.45
	linear_velocity *= keep
	_hop = maxf(_hop, 0.5)
	condition = maxf(0.0, condition - 0.006 * strength)
	Game.play("jolt", randf_range(0.85, 1.1), -5.0)
	jolted.emit(strength)


func _on_hit(other: Node) -> void:
	var force := (_before - linear_velocity).length()
	if other is Vehicle:
		force = maxf(force, (_before - other.agent.vel).length() * 0.55 * clampf(other.mass / 4.0, 0.3, 1.0))
	if force < 16.0 or _hit_wait > 0.0:
		return
	_hit_wait = 0.22
	crashed.emit(force, other)

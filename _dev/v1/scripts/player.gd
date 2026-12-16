class_name Player
extends RigidBody2D
## Your auto-rickshaw. Light, short, turns on a coin, slides if you ask it to, tips if you push it.

signal crashed(force: float, other: Node)
signal toppled_scooters(count: int)
signal jolted(strength: float)

const LAYER := 4
const TOP := 210.0               ## px/s: 76 km/h
const TOP_JOSH := 290.0          ## 104 km/h with a burst
const REVERSE := 62.0
const PUSH := 170.0
const BRAKE := 330.0
const TURN_RADIUS := 33.0
const GRIP_TURN := 500.0         ## sideways pull it can hold before it runs wide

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

# the test driver sets these instead of the keyboard
var auto := false
var auto_gas := 0.0
var auto_turn := 0.0
var auto_josh := false

var _before := Vector2.ZERO      # velocity we asked for, to judge how hard a hit was
var _hit_wait := 0.0
var _jolt_wait := 0.0
var _hop := 0.0
var _lean := 0.0
var _turn := 0.0
var _breaker_side := {}
var _sprite := Sprite2D.new()
var _shadow := Sprite2D.new()
var _dust: CPUParticles2D
var _smoke: CPUParticles2D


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


func place(p: Vector2, dir: Vector2) -> void:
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
	_breaker_side.clear()
	_sync()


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
		else:
			gas = Input.get_action_strength("accelerate")
			brake = Input.get_action_strength("brake")
			steer = Input.get_axis("left", "right")
			slide = Input.is_action_pressed("slide")
			honking = Input.is_action_pressed("horn")
			want_josh = Input.is_action_pressed("josh")

	city.nearest(position)
	surface = city.surface()
	var was := boosting
	boosting = want_josh and josh > (0.0 if boosting else 0.12) and gas > 0.1
	if boosting:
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
	if gas > 0.0 and speed < top:
		speed += PUSH * (1.65 if boosting else 1.0) * gas * (1.0 - clampf(speed / top, 0.0, 1.0) * 0.72) * delta
	if speed > top:
		speed = move_toward(speed, top, 210.0 * delta)
	if brake > 0.0:
		speed = speed - BRAKE * brake * delta if speed > 4.0 else maxf(speed - 110.0 * brake * delta, -REVERSE)
	if gas == 0.0 and brake == 0.0:
		speed = move_toward(speed, 0.0, (34.0 + absf(speed) * 0.30) * delta)
	if slide:
		speed = move_toward(speed, 0.0, 95.0 * delta)

	# steering: tight when slow, held back by grip when fast
	_turn = move_toward(_turn, steer, delta * (9.0 if absf(steer) > absf(_turn) else 12.0))
	var hold := GRIP_TURN * (1.6 if slide else 1.0)
	var most := minf(absf(speed) / TURN_RADIUS, hold / maxf(absf(speed), 1.0))
	angular_velocity = lerpf(angular_velocity, _turn * most * signf(speed), clampf(delta * 16.0, 0.0, 1.0))
	slip *= exp(-(2.1 if slide else 8.5) * delta)
	linear_velocity = fwd * speed + right * slip

	_hit_wait -= delta
	_jolt_wait -= delta
	_hop = maxf(0.0, _hop - delta * 3.6)
	_road_feel()
	_lean = lerpf(_lean, clampf(-angular_velocity * speed / 520.0, -1.0, 1.0), delta * 8.0)
	_dust.emitting = absf(speed) > 60.0 and (surface == City.Surface.DIRT or slide or absf(slip) > 45.0)
	_smoke.emitting = condition < 0.35
	_before = linear_velocity
	_sync()


func _sync() -> void:
	agent.pos = position
	agent.vel = linear_velocity
	agent.dir = Vector2.from_angle(rotation)
	# leaning into a bend lifts the inside wheel: the roof moves, the shadow spreads
	var up := sin(_hop * PI) * 5.0
	_sprite.position = Vector2(0, _lean * 2.4) + Vector2(-0.4, -0.7).rotated(-rotation) * up
	_sprite.scale = Vector2(1.0 + up * 0.02, 1.0 - absf(_lean) * 0.10 + up * 0.02) / Art.SS
	_shadow.position = Vector2(2.8 + up * 0.5, 3.4 + up * 0.5).rotated(-rotation) - Vector2(0, _lean * 1.5)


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

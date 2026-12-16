class_name Vehicle
extends RigidBody2D
## One vehicle (or cow) in the traffic. This file is its looks, size and temper; the driving
## decisions are in traffic.gd, which looks after all of them together.

const LAYER := 2
const PAINTS: Array[String] = ["#e9e9e6", "#e9e9e6", "#c9ccce", "#8d9196", "#2c2f36", "#a3282c", "#2d4f86", "#7c5a3a", "#b8b09a", "#5d6f58"]
const SHIRTS: Array[String] = ["#d8d4c8", "#8fb0c9", "#b5473f", "#4c6b9a", "#6a8f5a", "#d9a441", "#7a5a86", "#394150", "#cf7a94", "#e2ded2"]
const SCARVES: Array[String] = ["#e2e0da", "#e58fa8", "#7fb7c4", "#d9b45c", "#b88ac0", "#e07a5c"]
const HELMETS: Array[String] = ["#23252b", "#b02a2e", "#d8d8d4", "#2f5f9e", "#23252b"]

## kind -> [half length, half width, mass, top speed, pick-up, nimbleness, share of red lights obeyed, horn]
const SPEC := {
	Agent.Kind.SCOOTER: [9.5, 3.8, 1.0, 138.0, 130.0, 1.0, 0.35, "horn_scooter"],
	Agent.Kind.CYCLE: [8.5, 3.4, 0.8, 44.0, 40.0, 0.8, 0.2, ""],
	Agent.Kind.RICKSHAW: [13.5, 6.6, 3.0, 124.0, 90.0, 0.85, 0.3, "horn_rickshaw"],
	Agent.Kind.CAR: [20.0, 8.6, 6.0, 128.0, 85.0, 0.5, 0.75, "horn_car"],
	Agent.Kind.TEMPO: [18.5, 8.0, 6.0, 104.0, 60.0, 0.45, 0.6, "horn_car"],
	Agent.Kind.TRUCK: [34.0, 12.0, 24.0, 84.0, 36.0, 0.2, 0.7, "horn_bus"],
	Agent.Kind.BUS: [55.0, 13.0, 30.0, 98.0, 42.0, 0.25, 0.8, "horn_bus"],
	Agent.Kind.COW: [10.0, 5.2, 40.0, 5.0, 6.0, 0.0, 0.0, ""],
}

var agent := Agent.new()
var top_speed := 120.0
var pick_up := 80.0
var nimble := 0.5
var obeys := 0.5
var horn_sound := ""
var courage := 0.5            ## 0 timid … 1 will use the wrong side of the road

# where it is on the road network
var edge := 0                 ## directed edge (see city.gd)
var along := 0.0
var next_edge := -1
var lane := 0.0               ## 0 … 1, where across its side of the road it likes to be
var offset := 0.0             ## sideways target, pixels right of the centre line
var stops_at_red := true

var speed := 0.0
var want := 0.0
var knocked := 0.0            ## seconds left of being shoved about
var toppled := 0.0            ## seconds left lying on its side (two-wheelers)
var halt := 0.0               ## seconds left of an unannounced stop
var stuck := 0.0
var pushy := 0.0              ## after a long wait, squeezes through
var yielding := 0.0           ## making way for your horn
var yield_side := 0.0
var horn_wait := 0.0
var side_of_player := 0       ## for near misses: 1 ahead, -1 behind
var near_done := false

var _sprite := Sprite2D.new()
var _shadow := Sprite2D.new()
var _upright: ImageTexture
var _paint := ""


func setup(kind: Agent.Kind) -> void:
	var s: Array = SPEC[kind]
	agent.kind = kind
	agent.body = self
	agent.half_len = s[0]
	agent.half_wid = s[1]
	mass = s[2]
	top_speed = s[3] * randf_range(0.82, 1.12)
	pick_up = s[4]
	nimble = s[5]
	obeys = s[6]
	horn_sound = s[7]
	courage = randf()
	lane = randf()
	horn_wait = randf_range(1.0, 9.0)
	gravity_scale = 0.0
	collision_layer = LAYER
	collision_mask = Streets.SOLID_LAYER | LAYER | Player.LAYER
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false
	var mat := PhysicsMaterial.new()
	mat.friction = 0.15
	mat.bounce = 0.15
	physics_material_override = mat
	var cs := CollisionShape2D.new()
	if kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.COW]:
		var cap := CapsuleShape2D.new()
		cap.radius = agent.half_wid
		cap.height = agent.half_len * 2.0
		cs.shape = cap
		cs.rotation = PI / 2.0
	else:
		var box := RectangleShape2D.new()
		box.size = Vector2(agent.half_len, agent.half_wid) * 2.0
		cs.shape = box
	add_child(cs)
	_upright = _picture(kind)
	for sp: Sprite2D in [_shadow, _sprite]:
		sp.texture = _upright
		sp.scale = Vector2.ONE / Art.SS
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(sp)
	_shadow.modulate = Color(0.07, 0.05, 0.14, 0.42)
	_shadow.z_index = -1
	z_index = 5 if kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.COW] else 6


func _picture(kind: Agent.Kind) -> ImageTexture:
	match kind:
		Agent.Kind.SCOOTER:
			_paint = Streets.SCOOTER_PAINT.pick_random()
			var rider: int = [0, 1, 1, 2, 2].pick_random()
			var head: String = SCARVES.pick_random() if rider == 2 else HELMETS.pick_random()
			return Art.scooter(_paint, SHIRTS.pick_random(), rider, head if rider else "#1f1715", SHIRTS.pick_random() if randf() < 0.35 else "")
		Agent.Kind.CYCLE:
			return Art.cycle(SHIRTS.pick_random())
		Agent.Kind.RICKSHAW:
			return Art.rickshaw([0, 0, 1, 2, 3].pick_random())
		Agent.Kind.CAR:
			return Art.car(PAINTS.pick_random(), [0, 0, 0, 1, 2].pick_random())
		Agent.Kind.TEMPO:
			return Art.tempo(["#e8e6df", "#2f74b5", "#d9a62e"].pick_random(), randi() % 4)
		Agent.Kind.TRUCK:
			return Art.truck(randi() % 2)
		Agent.Kind.BUS:
			return Art.bus(randi() % 3)
	return Art.cow(randi() % 3)


func place(p: Vector2, d: Vector2, v: float) -> void:
	position = p
	rotation = d.angle()
	speed = v
	linear_velocity = d * v
	sync_agent()


func sync_agent() -> void:
	agent.pos = position
	agent.vel = linear_velocity
	agent.dir = Vector2.from_angle(rotation)
	_shadow.position = Vector2(2.6, 3.2).rotated(-rotation) * (0.7 if agent.half_wid < 5.0 else 1.0)


## Shoved by the player (or a wall of other traffic).
func knock(force: float) -> void:
	knocked = maxf(knocked, clampf(force / 170.0, 0.25, 1.3))
	linear_damp = 2.6
	angular_damp = 3.4
	if agent.kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE] and force > 95.0 and toppled <= 0.0:
		toppled = randf_range(2.6, 4.2)
		if agent.kind == Agent.Kind.SCOOTER:
			_sprite.texture = Art.fallen(_paint)
			_shadow.texture = _sprite.texture


func stand_up() -> void:
	_sprite.texture = _upright
	_shadow.texture = _upright
	linear_damp = 0.0
	angular_damp = 0.0
	speed = 0.0

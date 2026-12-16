class_name Vehicle
extends RigidBody2D
## One vehicle (or cow) in the traffic. This file is its looks, size and temper; the driving
## decisions are in traffic.gd, which looks after all of them together.

const LAYER := 2
const DECK_LAYER := 16           ## its physics layer while up on a flyover
const PAINTS: Array[String] = ["#e9e9e6", "#e9e9e6", "#c9ccce", "#8d9196", "#2c2f36", "#a3282c", "#2d4f86", "#7c5a3a", "#b8b09a", "#5d6f58"]
const SHIRTS: Array[String] = ["#d8d4c8", "#8fb0c9", "#b5473f", "#4c6b9a", "#6a8f5a", "#d9a441", "#7a5a86", "#394150", "#cf7a94", "#e2ded2"]
const SCARVES: Array[String] = ["#e2e0da", "#e58fa8", "#7fb7c4", "#d9b45c", "#b88ac0", "#e07a5c"]
const BOXES: Array[String] = ["#d8402e", "#f07a22", "#2f9e6a", "#5a3f9a", "#e8b92a"]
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
	Agent.Kind.CART: [27.0, 9.0, 14.0, 30.0, 20.0, 0.15, 0.3, ""],
	Agent.Kind.TRACTOR: [38.0, 11.0, 26.0, 70.0, 30.0, 0.2, 0.3, "horn_bus"],
	Agent.Kind.HANDCART: [16.0, 7.0, 3.0, 14.0, 20.0, 0.3, 0.1, ""],
	Agent.Kind.AMBULANCE: [23.0, 9.5, 7.0, 165.0, 120.0, 0.75, 0.0, "siren"],
	Agent.Kind.GARBAGE: [19.0, 8.5, 6.0, 70.0, 45.0, 0.4, 0.6, "ghanta"],
	Agent.Kind.BUFFALO: [11.5, 5.5, 30.0, 22.0, 10.0, 0.1, 0.0, ""],
	Agent.Kind.PROCESSION: [46.0, 14.0, 60.0, 12.0, 8.0, 0.0, 0.0, "band"],
	Agent.Kind.MAMA: [9.5, 3.8, 1.4, 228.0, 200.0, 1.0, 1.0, ""],
	Agent.Kind.TOW: [24.0, 10.0, 9.0, 130.0, 80.0, 0.4, 0.9, "horn_bus"],
}
## Things that crawl along and never think of stopping for a red light or making way.
const SLOW: Array[Agent.Kind] = [Agent.Kind.CART, Agent.Kind.HANDCART, Agent.Kind.BUFFALO, Agent.Kind.PROCESSION]
## Small enough to send flying with a kick.
const KICKABLE: Array[Agent.Kind] = [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.RICKSHAW, Agent.Kind.HANDCART, Agent.Kind.MAMA]
## Two wheels: a capsule to bump into, drawn under the cars, and knocked over by a hard enough shove.
const TWO_WHEELS: Array[Agent.Kind] = [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.MAMA]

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
var level := 0                 ## 0 on the ground, 1 up on a flyover deck
var lift := 0.0               ## how high (City.deck_top on a full deck)
var rival := false            ## a rickshaw from another stand, out to take your fares
var fare_edge := -1           ## a rival: the road where somebody is waving for a ride,
var fare_at := -1.0           ## and how far along it they stand (-1: nobody to race for)
var fare_seen := false        ## has been on that road (once off it again, the race is over)
var spat := 0.0               ## seconds of pan masala still running down its side
var follow := false           ## a cow after the grass on the back of your rickshaw
var bolt := 0.0               ## seconds a cow has left of running from fire-crackers
var bolt_dir := Vector2.RIGHT
var steered := false          ## driven by rules.gd (the mama, the towing van), not by traffic.gd
var cab := false              ## an app cab out for your fares (a rival, in a car)
var stop_in := 0.0            ## a city bus: seconds to its next stop (traffic.gd)
var swing := 0.0              ## seconds left of swinging over to the kerb for a stop, whoever is there
var out_t := 0.0              ## seconds left of pulling out again without looking (-1: waiting at the stop)
var _ground_z := 6

var _sprite := Sprite2D.new()
var _shadow := Sprite2D.new()
var _upright: ImageTexture
var _paint := ""
var _frames: Array[ImageTexture] = []     ## for flashing lights and dancing
var _frame_t := 0.0


func setup(kind: Agent.Kind, zone := City.Zone.FLATS) -> void:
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
	stop_in = randf_range(6.0, 40.0)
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
	if kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.COW, Agent.Kind.BUFFALO, Agent.Kind.HANDCART, Agent.Kind.MAMA]:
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
	_upright = _picture(kind, zone)
	for sp: Sprite2D in [_shadow, _sprite]:
		sp.texture = _upright
		sp.scale = Vector2.ONE / Art.SS
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(sp)
	_shadow.modulate = Color(0.07, 0.05, 0.14, 0.42)
	_shadow.z_index = -1
	z_index = 5 if kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE, Agent.Kind.COW, Agent.Kind.BUFFALO, Agent.Kind.HANDCART, Agent.Kind.MAMA] else 6
	_ground_z = z_index


## What drives about depends on where you are: delivery riders and cabs near the offices, school buses
## and cement mixers where the towers are going up, sugarcane in the villages.
func _picture(kind: Agent.Kind, zone: City.Zone) -> ImageTexture:
	var modern := zone in [City.Zone.OFFICE, City.Zone.TOWERS, City.Zone.BUNGALOW, City.Zone.FLATS]
	match kind:
		Agent.Kind.SCOOTER:
			_paint = Streets.SCOOTER_PAINT.pick_random()
			var rider: int = [0, 1, 1, 2, 2].pick_random()
			var behind: String = SHIRTS.pick_random() if randf() < 0.35 else ""
			var r := randf()
			if r < 0.06:
				return Art.scooter(_paint, SHIRTS.pick_random(), 3, SCARVES.pick_random())
			if r < (0.12 if modern else 0.07):
				return Art.scooter(_paint, SHIRTS.pick_random(), 4, SHIRTS.pick_random())
			if randf() < (0.22 if modern else 0.07):
				behind = "box" + BOXES.pick_random()
				rider = 1
			var head: String = SCARVES.pick_random() if rider == 2 else HELMETS.pick_random()
			return Art.scooter(_paint, SHIRTS.pick_random(), rider, head if rider else "#1f1715", behind)
		Agent.Kind.CYCLE:
			return Art.cycle(SHIRTS.pick_random())
		Agent.Kind.RICKSHAW:
			return Art.rickshaw([0, 0, 1, 2, 3].pick_random())
		Agent.Kind.CAR:
			if randf() < (0.38 if zone == City.Zone.OFFICE else 0.16):
				return Art.car("#f1f1ee", 3)
			if modern and randf() < 0.07:
				return Art.car("#f2c12e", 4)
			return Art.car(PAINTS.pick_random(), ([0, 1, 2, 2, 2] if modern else [0, 0, 0, 1, 2]).pick_random())
		Agent.Kind.TEMPO:
			var loads: Array = {City.Zone.VILLAGE: [0, 3, 3, 1], City.Zone.TOWERS: [4, 5, 5, 1, 2], City.Zone.OFFICE: [4, 4, 1]}.get(zone, [0, 1, 2, 3, 4, 5])
			return Art.tempo(["#e8e6df", "#2f74b5", "#d9a62e"].pick_random(), loads.pick_random())
		Agent.Kind.TRUCK:
			return Art.truck([0, 1, 2, 2].pick_random() if modern else randi() % 2)
		Agent.Kind.BUS:
			return Art.bus(([4, 4, 4, 3, 0] if zone == City.Zone.OFFICE else ([0, 1, 2, 3, 5, 4] if modern else [0, 1, 2, 2, 3])).pick_random())
		Agent.Kind.CART:
			return Art.cart([0, 0, 1, 2].pick_random())
		Agent.Kind.TRACTOR:
			return Art.tractor(([0, 0, 2] if zone in [City.Zone.VILLAGE, City.Zone.WILD] else [1, 2, 1]).pick_random())
		Agent.Kind.HANDCART:
			return Art.handcart(randi() % 4)
		Agent.Kind.AMBULANCE:
			_frames = [Art.ambulance(0), Art.ambulance(1)]
			return _frames[0]
		Agent.Kind.GARBAGE:
			return Art.garbage()
		Agent.Kind.BUFFALO:
			return Art.buffalo(randi() % 3)
		Agent.Kind.MAMA:
			_frames = [Art.mama(0), Art.mama(1)]
			return _frames[0]
		Agent.Kind.TOW:
			return Art.tow()
		Agent.Kind.PROCESSION:
			var look := randi() % 2
			_frames = [Art.procession(look, 0), Art.procession(look, 1)]
			return _frames[0]
	return Art.cow(randi() % 3)


func _process(delta: float) -> void:
	if _frames.size() < 2:
		set_process(false)          # Godot turns this on by itself for every vehicle
		return
	_frame_t += delta
	var k := int(_frame_t / (0.22 if agent.kind in [Agent.Kind.AMBULANCE, Agent.Kind.MAMA] else 0.4)) % _frames.size()
	if _sprite.texture != _frames[k] and knocked <= 0.0 and toppled <= 0.0:
		_sprite.texture = _frames[k]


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
	var raised := ((position - Streets.cam) * (lift / (Streets.EYE - lift))).rotated(-rotation) if lift > 0.5 else Vector2.ZERO
	_sprite.position = raised
	_shadow.position = Vector2(2.6, 3.2).rotated(-rotation) * (0.7 if agent.half_wid < 5.0 else 1.0) + raised


## How high it is (0 on the ground, City.deck_top on a full flyover): above a little it is on the deck,
## where it meets only the parapets and whoever else is up there, and is drawn above the deck.
func set_lift(px: float) -> void:
	lift = px
	agent.lift = px
	var want := 1 if px > 2.5 else 0
	if want == level:
		return
	level = want
	collision_layer = DECK_LAYER if want == 1 else LAYER
	collision_mask = (Streets.DECK_LAYER | DECK_LAYER | Player.DECK_LAYER) if want == 1 else (Streets.SOLID_LAYER | LAYER | Player.LAYER)
	z_index = Streets.FLYOVER_Z + 1 if want == 1 else _ground_z


## Shoved by the player (or a wall of other traffic).
func knock(force: float) -> void:
	knocked = maxf(knocked, clampf(force / 170.0, 0.25, 1.3))
	linear_damp = 2.6
	angular_damp = 3.4
	if agent.kind in TWO_WHEELS and force > 95.0 and toppled <= 0.0:
		toppled = randf_range(2.6, 4.2)
		if agent.kind == Agent.Kind.SCOOTER:
			_sprite.texture = Art.fallen(_paint)
			_shadow.texture = _sprite.texture
		elif agent.kind == Agent.Kind.MAMA:
			_sprite.texture = Art.mama_down()
			_shadow.texture = _sprite.texture


## A different picture, for rivals: setup() has already chosen an ordinary one.
func repaint(t: ImageTexture) -> void:
	_upright = t
	_sprite.texture = t
	_shadow.texture = t


func stand_up() -> void:
	_sprite.texture = _upright
	_shadow.texture = _upright
	linear_damp = 0.0
	angular_damp = 0.0
	speed = 0.0

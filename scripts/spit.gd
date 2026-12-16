class_name Spit
extends Node2D
## Pan masala, fired out of the side of the rickshaw. It homes in on whatever is in your way, ahead, and
## shoves it off your line: a scooter goes over, a car swerves, a bus barely notices. If it hits nothing it
## lands on the road as a red stain that the next driver to come along skids on. You included.

signal hit(v: Vehicle)

const SPEED := 420.0
const REACH := 190.0             ## px: how far ahead it looks for something to hit
const LIFE := 0.5                ## seconds in the air if it finds nothing
const STAIN_LIFE := 90.0
const MOST_STAINS := 50
const SKID := 9.0                ## px: radius of a stain that makes you slide
const RED := Color("b3221c")

var traffic: Traffic
var player: Player
var view := Rect2()
var blobs: Array = []            ## [where, velocity, target or null, age, height above its deck]
var stains: Array = []           ## [where, size, age, seed]
var _over := Node2D.new()        # mouthfuls in flight, and the smears on vehicles, above the traffic
var _tick := 0


func setup(t: Traffic, p: Player) -> void:
	traffic = t
	player = p
	z_index = 3
	_over.z_as_relative = false
	_over.z_index = 8
	_over.draw.connect(_paint_over)
	add_child(_over)


func clear() -> void:
	blobs.clear()
	stains.clear()


## Let fly. Returns what it is aimed at, or null when there is nothing ahead.
func fire() -> Vehicle:
	var d := player.agent.dir
	var n := Vector2(-d.y, d.x)
	var best: Vehicle = null
	var best_s := INF
	for v in traffic.vehicles:
		if absf(v.agent.lift - player.lift) > 18.0:
			continue
		var rel := v.position - player.position
		var f := rel.dot(d)
		if f < 4.0 or f > REACH:
			continue
		var side := absf(rel.dot(n))
		if side > f * 0.9 + 16.0:
			continue                  # outside a cone about ninety degrees wide
		var score := f + side * 1.6
		if score < best_s:
			best_s = score
			best = v
	var from := player.position + d * 5.0 + n * 7.0     # out of the right side, where the driver leans out
	var vel := player.linear_velocity + (d * 0.8 + n * 0.3).normalized() * SPEED
	if best != null:
		vel = player.linear_velocity * 0.5 + (best.position - from).normalized() * SPEED
	blobs.append([from, vel, best, 0.0, player.lift])
	Game.play("spit", randf_range(0.9, 1.1), -2.0)
	return best


func _physics_process(delta: float) -> void:
	_tick += 1
	for i in range(blobs.size() - 1, -1, -1):
		var b: Array = blobs[i]
		b[3] += delta
		var t: Vehicle = b[2]
		if t != null and is_instance_valid(t):
			var to: Vector2 = t.position - b[0]
			b[1] = (b[1] as Vector2).lerp(to.normalized() * maxf((b[1] as Vector2).length(), SPEED), 1.0 - exp(-14.0 * delta))
			var local: Vector2 = ((b[0] as Vector2) - t.position).rotated(-t.rotation)
			if absf(local.x) < t.agent.half_len + 3.0 and absf(local.y) < t.agent.half_wid + 3.0:
				blobs.remove_at(i)
				Game.play("splat", randf_range(0.9, 1.1), -4.0)
				traffic.spat_on(t)
				hit.emit(t)
				continue
		elif t != null:
			b[2] = null
		b[0] += b[1] * delta
		if b[3] > (LIFE if t == null else LIFE * 2.0):
			blobs.remove_at(i)
			if b[4] < 2.5:
				_stain(b[0])
	for i in range(stains.size() - 1, -1, -1):
		stains[i][2] += delta
		if stains[i][2] > STAIN_LIFE:
			stains.remove_at(i)
	if not stains.is_empty() and _tick % 3 == 0:
		_skids()
	for v in traffic.vehicles:
		if v.spat > 0.0:
			v.spat -= delta
	queue_redraw()
	_over.z_index = Streets.FLYOVER_Z + 2 if player.lift > 2.5 else 8
	_over.queue_redraw()


func _stain(at: Vector2) -> void:
	Game.play("splat", 1.3, -12.0)
	stains.append([at, randf_range(5.5, 8.0), 0.0, randi()])
	if stains.size() > MOST_STAINS:
		stains.remove_at(0)


## Whoever drives through a stain slides about, for a moment.
func _skids() -> void:
	var r := view.grow(200.0)
	for s: Array in stains:
		var at: Vector2 = s[0]
		if not r.has_point(at):
			continue
		for v in traffic.vehicles:
			if v.agent.lift < 2.5 and v.position.distance_squared_to(at) < pow(SKID + v.agent.half_wid, 2.0):
				traffic.skid(v)
		if player.lift < 2.5 and player.position.distance_squared_to(at) < pow(SKID + 5.0, 2.0) and absf(player.speed) > 40.0:
			player.slick = 0.6


func _draw() -> void:
	var r := view.grow(30.0)
	for s: Array in stains:
		var at: Vector2 = s[0]
		if not r.has_point(at):
			continue
		var fade := clampf((STAIN_LIFE - s[2]) / 20.0, 0.0, 1.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = s[3]
		var size: float = s[1]
		c_splat(self, at, size, Color(RED, 0.78 * fade), rng)


## A red splash: a blob with drops thrown out round it.
static func c_splat(c: CanvasItem, at: Vector2, size: float, col: Color, rng: RandomNumberGenerator) -> void:
	c.draw_circle(at, size * 0.55, col)
	for k in 6:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.3, 0.9) * size
		c.draw_circle(at + Vector2.from_angle(a) * d, rng.randf_range(0.18, 0.42) * size, col)
	for k in 4:
		var a := rng.randf() * TAU
		c.draw_circle(at + Vector2.from_angle(a) * size * rng.randf_range(1.1, 1.6), rng.randf_range(0.6, 1.1), col)


func _paint_over() -> void:
	var r := view.grow(30.0)
	var up := player.lift > 2.5
	for b: Array in blobs:
		if (b[4] > 2.5) != up:
			continue
		var at: Vector2 = b[0]
		var tail: Vector2 = at - (b[1] as Vector2).normalized() * 5.0
		_over.draw_line(tail, at, Color(RED, 0.6), 2.4)
		_over.draw_circle(at, 2.2, RED)
		_over.draw_circle(at + Vector2(-0.6, -0.6), 0.8, Color("e8503a"))
	for v in traffic.vehicles:
		if v.spat <= 0.0:
			continue
		if (v.agent.lift > 2.5) != up or not r.has_point(v.position):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = v.get_instance_id()
		var t := Transform2D(v.rotation, v.position)
		var at := t * Vector2(rng.randf_range(-0.4, 0.4) * v.agent.half_len, rng.randf_range(-0.5, 0.5) * v.agent.half_wid)
		c_splat(_over, at, 4.5, Color(RED, 0.85 * clampf(v.spat / 2.0, 0.0, 1.0)), rng)

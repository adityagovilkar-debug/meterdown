class_name Stalls
extends Node2D
## Tea stalls, vada pav carts and public urinals on the kerb. Pull up beside one and stop: the driver
## gets out, has his cutting, his vada pav or his moment of relief, and josh comes back. The passenger
## does not enjoy any of it (main.gd).
##
## The real ones from the map keep their names. The rest are placed by a fixed rule on each road, so the
## same stall is always in the same place, ride after ride. Each is placed only once its square of the
## city has loaded, so it can be kept out of buildings.

enum Kind { CHAI, VADA, LOO }

const NAMES: Array[String] = ["अमृततुल्य", "वडापाव", "मुतारी"]
const ENGLISH: Array[String] = ["Tea", "Vada pav", "Urinal"]
const COLOURS: Array[Color] = [Color("e8a33c"), Color("e05a3a"), Color("5fb0c0")]
const VISIT: Array[float] = [2.6, 3.6, 2.4]       ## seconds stopped beside it
const JOSH: Array[float] = [0.32, 0.55, 0.15]     ## josh it gives, over the visit
const REACH := 36.0                              ## how close the rickshaw must stop
const KEEP := 1500.0
const PER_KM: Array[float] = [0.7, 2.2, 2.4, 2.4, 1.5, 0.6, 0.0]   ## invented stalls per km, by road class
const SHARE: Array[float] = [0.47, 0.35, 0.18]
const INVENTED: Array = [
	["श्री गणेश अमृततुल्य", "जय मल्हार अमृततुल्य", "आबांचा चहा", "कटिंग कट्टा", "मोरया अमृततुल्य", "सद्गुरू टी हाऊस", "प्रेमाचा चहा", "बाप्पा अमृततुल्य", "दादांचा चहा", "रानडे अमृततुल्य"],
	["जय भवानी वडापाव", "आण्णांचा वडापाव", "श्री समर्थ वडेवाले", "मोरया वडापाव", "गरमागरम वडापाव", "लोकमान्य वडापाव", "शिवनेरी वडापाव", "बटाटेवडा सेंटर"],
	["सार्वजनिक मुतारी", "महापालिका स्वच्छतागृह", "सुलभ सुविधा", "मुतारी (फक्त पुरुष)"],
]


class Stall:
	var kind := 0
	var pos := Vector2.ZERO
	var out := Vector2.DOWN          ## from the stall towards the road
	var name := ""
	var real := false
	var look := 0
	var used_until := -1.0


var city: City
var player: Player
var streets: Streets
var view := Rect2()
var clock := 0.0
var list: Array[Stall] = []
var visiting: Stall = null
var progress := 0.0              ## 0 … 1 through the visit

var _known := {}                 # key -> Stall, or null where nothing could go
var _anchor := {}                # key -> where it is, to forget it once far behind
var _scan_wait := 0.0
var _space: PhysicsDirectSpaceState2D


func setup(c: City, p: Player, s: Streets) -> void:
	city = c
	player = p
	streets = s
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func clear() -> void:
	list.clear()
	_known.clear()
	_anchor.clear()
	visiting = null
	progress = 0.0
	_scan_wait = 0.0


## Called by main.gd every physics tick while riding. Returns what happened:
## "" nothing, "start" a visit began, "done" it finished, "left" you drove off halfway.
func tick(delta: float) -> String:
	clock += delta
	_scan_wait -= delta
	if _scan_wait <= 0.0:
		_scan_wait = 0.6
		_scan()
	var p := player.position
	var slow := absf(player.speed) < 12.0
	if visiting:
		if p.distance_to(visiting.pos) > REACH + 14.0 or absf(player.speed) > 30.0:
			visiting = null
			return "left"
		if slow:
			progress += delta / VISIT[visiting.kind]
		if progress >= 1.0:
			visiting.used_until = clock + 150.0
			return "done"
		return ""
	if not slow or player.level == 1:
		return ""                           # (a stall under a flyover is no use to you up on it)
	for s in list:
		if s.used_until < clock and p.distance_squared_to(s.pos) < REACH * REACH:
			visiting = s
			progress = 0.0
			return "start"
	return ""


## The visit is over; forget it (main.gd has already used it).
func finish() -> void:
	visiting = null
	progress = 0.0


## The nearest stall ahead within `reach` along the way you face, for the test driver.
func ahead(reach: float) -> Stall:
	var best: Stall = null
	var best_d := reach
	var d := player.agent.dir
	for s in list:
		if s.used_until >= clock:
			continue
		var rel := s.pos - player.position
		var f := rel.dot(d)
		# beside the road you are on, not up a side street
		if f > 0.0 and f < best_d and absf(rel.cross(d)) < 60.0 and absf(s.out.dot(d)) < 0.4:
			best = s
			best_d = f
	return best


# --- where they are --------------------------------------------------------------------------

func _scan() -> void:
	if _space == null:
		_space = get_world_2d().direct_space_state
	var p := player.position
	# forget the far ones
	for k: Variant in _anchor.keys():
		if (_anchor[k] as Vector2).distance_squared_to(p) > KEEP * KEEP * 1.4 and _known.get(k) != visiting:
			var s: Stall = _known.get(k)
			if s:
				list.erase(s)
			_known.erase(k)
			_anchor.erase(k)
	for i in city.stops.size():
		var r: Array = city.stops[i]
		var at := Vector2(r[2], r[3])
		var key := "r%d" % i
		if not _known.has(key) and at.distance_squared_to(p) < KEEP * KEEP and _ready_at(at):
			_place_real(key, r)
	var seen := {}
	for y in range(-3, 4):
		for x in range(-3, 4):
			for e in city.edges_near(p + Vector2(x, y) * City.CELL):
				if not seen.has(e):
					seen[e] = true
					if not city.deck.has(e):
						_place_invented(e)


## Has the square of the city under p loaded, buildings and all?
func _ready_at(at: Vector2) -> bool:
	return streets.square_at(at) != null


func _place_real(key: String, r: Array) -> void:
	var at := Vector2(r[2], r[3])
	_anchor[key] = at
	_known[key] = null
	city.nearest(at, true)
	if city.near_edge < 0 or city.near_dist > 260.0:
		return
	var e := city.near_edge
	city.locate(e * 2, city.near_along)
	var n := Vector2(-city.at_dir.y, city.at_dir.x)
	var side := 1.0 if (at - city.at_point).dot(n) >= 0.0 else -1.0
	var s := _make(int(r[0]), city.at_point, city.at_dir, n * side, e)
	if s:
		s.name = str(r[1]) if str(r[1]) != "" else NAMES[s.kind]
		s.real = true
		_known[key] = s
		list.append(s)


## The invented stalls of one road piece, worked out the same way every time.
func _place_invented(e: int) -> void:
	var cls := city.e_class[e]
	var length := city.e_length[e]
	if city.e_traffic[e] == 0 or cls >= PER_KM.size() or length < 600.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(e * 7919 + 17)
	var want := length / 10000.0 * PER_KM[cls]
	var count := int(want) + (1 if rng.randf() < fmod(want, 1.0) else 0)
	for k in count:
		var along := (k + 0.25 + rng.randf() * 0.5) / count * length
		var r := rng.randf()
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var pick := rng.randi()
		var key := "e%d_%d" % [e, k]
		if _known.has(key) or along < 260.0 or along > length - 260.0:
			continue
		city.locate(e * 2, along)
		if city.at_point.distance_squared_to(player.position) > KEEP * KEEP or not _ready_at(city.at_point):
			continue
		_anchor[key] = city.at_point
		_known[key] = null
		var kind := 0 if r < SHARE[0] else (1 if r < SHARE[0] + SHARE[1] else 2)
		var n := Vector2(-city.at_dir.y, city.at_dir.x)
		var s := _make(kind, city.at_point, city.at_dir, n * side, e)
		if s:
			var names: Array = INVENTED[kind]
			s.name = names[pick % names.size()]
			s.look = pick % 4
			_known[key] = s
			list.append(s)


## A stall beside road piece e, on the side `n` points to, or null if a building is in the way.
## Three rays from the kerb to the back of the stall: anything they hit is a wall.
func _make(kind: int, centre: Vector2, dir: Vector2, n: Vector2, e: int) -> Stall:
	var kerb := city.e_width[e] * 0.5
	var back := kerb + clampf(city.e_foot[e] * 0.5, 4.0, 14.0) + 9.0
	var at := centre + n * back
	for k in [-1.0, 0.0, 1.0]:
		var q := PhysicsRayQueryParameters2D.create(centre + n * (kerb - 1.0) + dir * k * 12.0, at + n * 11.0 + dir * k * 12.0, Streets.SOLID_LAYER)
		if not _space.intersect_ray(q).is_empty():
			return null
	var s := Stall.new()
	s.kind = kind
	s.pos = at
	s.out = -n
	return s


# --- drawing ---------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var r := view.grow(40.0)
	for s in list:
		if not r.has_point(s.pos):
			continue
		var t := Art.stall(s.kind, s.look)
		var size := t.get_size() / Art.SS
		var turn := atan2(-s.out.x, s.out.y)          # the texture's front (+y) towards the road
		draw_set_transform(s.pos + Vector2(2.4, 3.0), turn)
		draw_texture_rect(t, Rect2(-size * 0.5, size), false, Color(0.07, 0.05, 0.14, 0.42))
		draw_set_transform(s.pos, turn)
		draw_texture_rect(t, Rect2(-size * 0.5, size), false, Color(1, 1, 1, 0.6) if s.used_until >= clock else Color.WHITE)
		if s.kind == Kind.VADA:
			draw_texture_rect(Art.umbrella(s.look), Rect2(Vector2(-14, -16), Vector2(19, 19)), false)
	draw_set_transform(Vector2.ZERO)
	if visiting:
		# the driver, out of the rickshaw, at the counter
		var at := visiting.pos + visiting.out * 14.0
		var step := int(clock * 3.0) % 2
		var me := Art.person("#b8a46a", "", "#1f1715", step if visiting.kind != Kind.LOO else 2)
		var face := (-visiting.out).angle()
		draw_set_transform(at + Vector2(1.6, 2.0), face)
		draw_texture_rect(me, Rect2(-6, -6, 12, 12), false, Color(0.07, 0.05, 0.14, 0.4))
		draw_set_transform(at, face)
		draw_texture_rect(me, Rect2(-6, -6, 12, 12), false)
		draw_set_transform(Vector2.ZERO)

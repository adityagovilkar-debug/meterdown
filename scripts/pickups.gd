class_name Pickups
extends Node2D
## Things lying in the road that are worth driving over. On a ride they turn up along the way ahead,
## every few hundred metres; on a free ride, on the roads round about. main.gd decides what each does.

enum Kind { LEMON, HORN, CNG, JUGAAD, NAP, PAN, CRACKERS, DHOL, BEACON, GRASS }

const NAMES: Array[String] = ["निंबू-मिरची", "प्रेशर हॉर्न", "सीएनजी फुल्ल", "जुगाड", "दुपारी १ ते ४", "पान मसाला",
	"फटाक्यांची माळ", "ढोल-ताशा", "लाल दिवा", "गवताची पेंढी"]
const ABOUT: Array[String] = ["Lemon and chillies: knocks do no harm", "Pressure horn: everyone moves over", "Full tank of CNG: bursts cost no josh",
	"Wire and tape: the rickshaw patched up", "1 to 4 pm: the whole city naps", "Pan masala: X to spit, and they move",
	"Fire-crackers: Z drops a lit string behind you", "Dhol-tasha: traffic parts, people dance", "Red beacon: everyone ahead pulls over",
	"Grass: every cow near enough follows you"]
const LASTS: Array[float] = [20.0, 15.0, 12.0, 0.0, 12.0, 0.0, 0.0, 14.0, 12.0, 25.0]       ## seconds; 0 is all at once
const WEIGHT: Array[float] = [1.0, 1.0, 1.0, 0.8, 0.6, 1.5, 0.9, 0.7, 0.7, 0.8]
const RINGS: Array[Color] = [Color("9ad84a"), Color("e8eef4"), Color("4fd07a"), Color("e8a33c"), Color("f4e6b0"), Color("e0443a"),
	Color("ff8a2a"), Color("f0c040"), Color("ff3a3a"), Color("7cc850")]
const SPITS := 5                      ## mouthfuls in a pouch
const REACH := 17.0
const MOST := 8

signal picked(kind: int)

var city: City
var player: Player
var view := Rect2()
var route := PackedVector2Array()     ## the way ahead, from main.gd; empty on a free ride
var items: Array = []                 ## [where, kind, age]
var _driven := 0.0                    # distance since the last one was put down
var _gap := 2500.0
var _last := Vector2.INF
var _wait := 0.0


func setup(c: City, p: Player) -> void:
	city = c
	player = p
	z_index = 4
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func clear() -> void:
	items.clear()
	_driven = 0.0
	_gap = randf_range(1800.0, 3200.0)      # the first comes soon
	_last = Vector2.INF


func _physics_process(delta: float) -> void:
	if not player.active:
		return
	var p := player.position
	if _last != Vector2.INF:
		_driven += minf(p.distance_to(_last), 60.0)
	_last = p
	for i in range(items.size() - 1, -1, -1):
		var it: Array = items[i]
		it[2] += delta
		var at: Vector2 = it[0]
		if at.distance_squared_to(p) < REACH * REACH and player.level == 0:
			items.remove_at(i)
			Game.play("pickup", 1.0, -4.0)
			picked.emit(it[1])
		elif at.distance_squared_to(p) > 2200.0 * 2200.0:
			items.remove_at(i)
	_wait -= delta
	if _wait > 0.0 or items.size() >= MOST:
		return
	_wait = 0.5
	if route.size() > 1:
		if _driven >= _gap:
			if _put_on_route(randf_range(750.0, 1050.0)):
				_driven = 0.0
				_gap = randf_range(3500.0, 6500.0)
	elif _driven >= _gap * 0.6:
		if _put_nearby():
			_driven = 0.0
			_gap = randf_range(3000.0, 5500.0)


func _kind() -> int:
	var total := 0.0
	for w in WEIGHT:
		total += w
	var r := randf() * total
	for k in WEIGHT.size():
		r -= WEIGHT[k]
		if r < 0.0:
			# no repairs needed on a rickshaw in good shape
			if k == Kind.JUGAAD and player.condition > 0.8:
				return Kind.LEMON
			return k
	return Kind.LEMON


## Put one down `ahead` pixels further along the route, on your side of the road.
func _put_on_route(ahead: float) -> bool:
	var walked := 0.0
	for i in range(1, route.size()):
		var a := route[i - 1]
		var b := route[i]
		var d := a.distance_to(b)
		if walked + d >= ahead:
			var at := a.lerp(b, (ahead - walked) / maxf(d, 0.1))
			var dir := (b - a).normalized()
			return _put(at, dir)
		walked += d
	return false


func _put_nearby() -> bool:
	var dir := player.agent.dir.rotated(randf_range(-1.2, 1.2))
	var at := player.position + dir * randf_range(700.0, 1100.0)
	city.nearest(at, true)
	if city.near_edge < 0:
		return false
	city.locate(city.near_edge * 2, city.near_along)
	return _put(city.at_point, city.at_dir)


## at is on the centre line of a road; dir is the way you would be going.
func _put(at: Vector2, dir: Vector2) -> bool:
	if city.deck_at(at, 0.0) and city.deck_h > 0.08:
		return false                        # nothing lies about on a flyover, or under one
	city.nearest(at, true)
	if city.near_edge < 0:
		return false
	var e := city.near_edge
	var half := city.e_width[e] * 0.5 - 8.0
	var n := Vector2(-dir.y, dir.x)
	# traffic keeps left, so on a two-way road it goes on the left half
	var off := randf_range(-0.8, 0.8) * half if city.e_oneway[e] == 1 else randf_range(-0.85, -0.1) * half
	items.append([at + n * off, _kind(), 0.0])
	return true


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var r := view.grow(30.0)
	var now := Time.get_ticks_msec() * 0.001
	for it: Array in items:
		var at: Vector2 = it[0]
		if not r.has_point(at):
			continue
		var k: int = it[1]
		var pulse := 0.5 + 0.5 * sin(now * 4.0 + at.x * 0.01)
		var lift := sin(now * 3.0 + at.y * 0.01) * 1.4
		draw_circle(at + Vector2(2.0, 3.0), 9.5, Color(0.07, 0.05, 0.14, 0.35))
		draw_circle(at, 13.0 + pulse * 3.0, Color(RINGS[k], 0.13 + pulse * 0.10))
		draw_circle(at + Vector2(0, lift), 9.5, Color("17161c"))
		draw_arc(at + Vector2(0, lift), 9.5, 0.0, TAU, 24, RINGS[k], 1.6)
		draw_texture_rect(Art.power(k), Rect2(at + Vector2(-7, -7 + lift), Vector2(14, 14)), false)

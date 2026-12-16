class_name Crowd
extends Node2D
## People on foot and street dogs. They walk the footpaths and cross wherever the mood takes them:
## a hand held out, a pause in the middle of the road, a change of mind. They see you coming and
## jump, so nobody is ever hurt. Making them jump costs josh; on the footpath, a fine too if a traffic mama sees it.

signal said(agent: Agent, text: String)
signal jumped(agent: Agent)
signal dog_grab(dog: Agent, side: float)     ## a dog running alongside has a mouthful of somebody's clothes
signal dog_chase(dog: Agent)                 ## and one has started after the rickshaw

enum Mode { WALK, STAND, CROSS, WAIT, RUN, LEAP, DANCE, CHASE }

const DOG_RUN := 122.0           ## px/s (44 km/h): a street dog flat out
const DOG_NOTICE := 75.0         ## px: a rickshaw this close, going past at more than DOG_SPEED, and a dog may go for it
const DOG_SPEED := 65.0
const DOG_LONG := 7.0            ## s it keeps it up at most
const DOG_GAP := 25.0            ## s: and after one has given up, the next one waits at least this long

const KEEP := 900.0
const KURTAS: Array[String] = ["#e8e2d2", "#c7d3dc", "#b5473f", "#4c6b9a", "#6a8f5a", "#d9a441", "#3c4250", "#8c6a4a", "#d8d0e0"]
const SARIS: Array = [["#b5305a", "#e8b33a"], ["#2f7f6a", "#f0d27a"], ["#d9762b", "#7a2f6a"], ["#4a4fa0", "#e58fa8"], ["#c23b34", "#2f6f4a"], ["#e8d27a", "#b5473f"], ["#6a3a8a", "#e0c060"]]
const HAIR: Array[String] = ["#1f1715", "#1f1715", "#2b211e", "#6f6a66", "#e8e4d8"]
const SHIRTS: Array[String] = ["#dfe6ee", "#9db8d2", "#c9d0d8", "#4a5a78", "#e8e4da", "#7a93a8", "#2f3a52"]
const PACKS: Array[String] = ["#26282e", "#2f4a78", "#6a2f3a", "#3c4a3a"]
const ROBES: Array = [["#7a2f3f", ""], ["#e8dcc6", ""], ["#d98a3a", "#f0d27a"], ["#8fb0a8", ""], ["#f2f0ea", "#c9a0b8"]]
## How many people are about, compared with the old city, in the order of City.Zone.
const BUSY: Array[float] = [0.10, 1.0, 1.0, 0.45, 0.65, 0.45, 0.60, 0.50, 1.0, 0.30, 0.45]


class Walker:
	extends Agent
	var mode := Mode.WALK
	var edge := 0
	var along := 0.0
	var side := 1.0            ## which footpath: 1 right of the road's direction, -1 left
	var across := 0.0          ## sideways distance from the centre line
	var pace := 13.0
	var timer := 0.0
	var until_cross := 5.0
	var step := 0.0
	var bold := 0.5
	var rush := Vector2.ZERO
	var looks: Array = []      ## four poses
	var fined := false
	var who := ""              ## what a rickshaw driver would call them: Kaka, Tai, Aaji...
	var dance_at := 0.0        ## dancing: where across the road, a step or two off the kerb
	var danced := -1           ## the dhol it last danced to (Crowd.dance_round)
	var chased := false        ## a dog: has made up its mind about this rickshaw (once)
	var chase_side := 1.0      ## which side of it the dog runs along: 1 right, -1 left
	var bark := 0.0
	var carry := ""            ## the colour of the dupatta it ran off with
	var carry_t := 0.0


var city: City
var player: Player
var traffic: Traffic
var amount := 120
var walkers: Array[Walker] = []
var view := Rect2()
var zone := City.Zone.PETH     ## where the player is, kept up to date by main.gd
var area := ""
var drowse := 1.0              ## 1 normally; less while the city naps (pickups.gd)
var dance_round := 0           ## counts dhol-tashas going past (tricks.gd): each gets its own dance
var dog_odds := 0.25           ## the share of dogs that go after a rickshaw passing close (tests: 1)
var _dog_wait := 0.0
var dog_share := 0.06          ## the share of walkers that are street dogs (tests: more)
var hanging := Vector2.ZERO    ## main.gd: x 1 if somebody hangs off the left side, y 1 the right
var live := false              ## main.gd: only while a ride is on

var _chat_wait := 2.0
var _tick := 0


func setup(c: City, p: Player, t: Traffic) -> void:
	city = c
	player = p
	traffic = t
	z_index = 5
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func clear() -> void:
	walkers.clear()


func populate(center: Vector2) -> void:
	for i in amount * 6:
		if walkers.size() >= amount * BUSY[zone]:
			break
		_try_spawn(center, 60.0, KEEP * 0.9, true)


func _physics_process(delta: float) -> void:
	_tick += 1
	var seen := view.grow(60.0)
	for i in range(walkers.size() - 1, -1, -1):
		var w := walkers[i]
		if seen.has_point(w.pos):
			_walk(w, delta if w.mode == Mode.LEAP else delta * drowse)
		elif (i + _tick) % 3 == 0:
			_walk(w, delta * 3.0 * (1.0 if w.mode == Mode.LEAP else drowse))       # nobody is looking
		else:
			continue
		if w.pos.distance_to(player.position) > KEEP:
			walkers.remove_at(i)
	for k in 5:
		if walkers.size() < amount * BUSY[zone]:
			_try_spawn(player.position, 0.0, KEEP * 0.95, false)
	_chat_wait -= delta
	if _chat_wait <= 0.0:
		_chat_wait = randf_range(1.6, 4.2)
		_small_talk()
	traffic.extra.assign(walkers)
	queue_redraw()


func _draw() -> void:
	var r := view.grow(30.0)
	for w in walkers:
		if not r.has_point(w.pos):
			continue
		var pose := 0
		var a := w.dir.angle()
		match w.mode:
			Mode.DANCE:
				pose = [0, 3, 1, 3][int(w.step) % 4]
				a += sin(w.step * 1.7) * 0.7
			Mode.LEAP:
				pose = 3
			Mode.WAIT:
				pose = 2
			Mode.STAND:
				pose = 0
			_:
				pose = int(w.step) % 2
		var t: ImageTexture = w.looks[pose]
		var s := t.get_size() / Art.SS
		draw_set_transform(w.pos + Vector2(1.8, 2.2) * (2.2 if w.mode == Mode.LEAP else 1.0), a)
		draw_texture_rect(t, Rect2(-s * 0.5, s), false, Color(0.07, 0.05, 0.14, 0.4))
		draw_set_transform(w.pos, a)
		draw_texture_rect(t, Rect2(-s * 0.5, s), false)
		if w.carry != "":
			# the dupatta, from its mouth back over its shoulder, flapping
			var col := Color(w.carry)
			var flap := sin(w.step * 2.2) * 2.4
			var pts := PackedVector2Array([Vector2(5.4, -0.6), Vector2(1.0, -2.2 + flap * 0.4), Vector2(-5.0, -3.0 + flap), Vector2(-11.0, -1.4 + flap * 1.4),
				Vector2(-11.4, 1.6 + flap * 1.4), Vector2(-5.0, 0.4 + flap), Vector2(1.0, 0.4 + flap * 0.4), Vector2(5.4, 0.6)])
			draw_colored_polygon(pts, col)
		if w.mode == Mode.CHASE and fmod(w.bark, 0.7) > 0.45:
			draw_set_transform(w.pos, 0.0)
			for k in 2:
				var aa := a + (k - 0.5) * 0.9
				draw_arc(Vector2.from_angle(a) * 7.0, 3.0 + k * 2.0, aa - 0.5, aa + 0.5, 6, Color(1, 1, 1, 0.7), 0.8)


## What the driver calls a passenger, from the look of them.
static func call_them(lady: bool, old: bool, office: bool, robe: bool) -> String:
	if robe:
		return "Backpacker"
	if old:
		return "Aaji" if lady else "Ajoba"
	if office:
		return ["IT Tai", "Techie Dada"][0 if lady else 1] if randf() < 0.5 else ["Madam", "Saheb"][0 if lady else 1]
	return (["Tai", "Kaku", "Mavshi", "Vahini"] if lady else ["Kaka", "Dada", "Bhau", "Mama", "Pintya"]).pick_random()


## Somebody takes up a rickshaw driver's offer: off the footpath and into the rickshaw.
func take(w: Walker) -> void:
	walkers.erase(w)
	traffic.extra.erase(w)


## Somebody near enough to overhear says something.
func _small_talk() -> void:
	if not player.active:
		return
	var near: Array[Walker] = []
	for w in walkers:
		var d := w.pos.distance_squared_to(player.position)
		if d > 1800.0 and d < 90000.0 and w.mode != Mode.LEAP and view.grow(-46.0).has_point(w.pos):
			near.append(w)
	if near.is_empty():
		return
	var w: Walker = near.pick_random()
	if w.kind == Agent.Kind.DOG:
		said.emit(w, Banter.pick("dog"))
		return
	if w.mode == Mode.WALK and randf() < 0.6:
		w.mode = Mode.STAND
		w.timer = randf_range(2.0, 4.0)
	said.emit(w, Banter.chat(zone, area))


## Whoever is nearest passes a remark.
func remark(what: String) -> void:
	var best: Walker = null
	var best_d := 60000.0
	for w in walkers:
		var d := w.pos.distance_squared_to(player.position)
		if w.kind == Agent.Kind.PERSON and d < best_d and view.grow(-40.0).has_point(w.pos):
			best = w
			best_d = d
	if best:
		said.emit(best, Banter.pick(what))


## Dhol-tasha going past: everyone near enough stops whatever they were doing and dances, a step or two
## out into the road, for a few seconds after it has gone. Returns how many started just now.
func dance(at: Vector2, reach: float, hold: float) -> int:
	var n := 0
	var shout: Walker = null
	for w in walkers:
		if w.kind != Agent.Kind.PERSON or w.mode == Mode.LEAP or w.pos.distance_squared_to(at) > reach * reach:
			continue
		if w.mode == Mode.DANCE:
			w.timer = maxf(w.timer, hold)
			continue
		if w.danced == dance_round:
			continue
		var half := city.e_width[w.edge >> 1] * 0.5
		w.danced = dance_round
		w.mode = Mode.DANCE
		w.timer = hold + randf_range(0.0, 1.5)
		# off the footpath and into the road, a little; anybody already crossing dances where they are
		w.dance_at = signf(w.across) * maxf(half - randf_range(2.0, 14.0), 0.0) if absf(w.across) >= half else w.across
		n += 1
		if shout == null or randf() < 0.3:
			shout = w
	if shout != null and randf() < 0.6:
		said.emit(shout, Banter.pick("dance"))
	return n


## Fire-crackers going off: anybody that close jumps clear, and one of them may say so. True if one did.
func scare(at: Vector2, reach: float, talk := true) -> bool:
	var spoke := false
	for w in walkers:
		if w.mode == Mode.LEAP or w.pos.distance_squared_to(at) > reach * reach:
			continue
		var away := (w.pos - at).normalized() if w.pos != at else Vector2.from_angle(randf() * TAU)
		w.rush = away * randf_range(70.0, 110.0)
		w.dir = away
		w.mode = Mode.LEAP
		w.timer = 0.55
		if talk and not spoke and w.kind == Agent.Kind.PERSON and randf() < 0.4:
			spoke = true
			said.emit(w, Banter.pick("crackers"))
	return spoke


## A puddle going up at `at`: whoever is on the footpath that close gets it, jumps, and says so.
## Returns how many.
func splash(at: Vector2, reach: float) -> int:
	var n := 0
	var spoke := false
	for w in walkers:
		if w.kind != Agent.Kind.PERSON or w.mode == Mode.LEAP or w.pos.distance_squared_to(at) > reach * reach:
			continue
		var away := (w.pos - at).normalized() if w.pos != at else Vector2.from_angle(randf() * TAU)
		w.rush = away * randf_range(45.0, 75.0)
		w.dir = -away
		w.mode = Mode.LEAP
		w.timer = 0.5
		n += 1
		if not spoke:
			spoke = true
			said.emit(w, Banter.pick("splashed"))
	return n


## Answer the horn, now and then.
func hear_horn() -> void:
	for w in walkers:
		var rel := w.pos - player.position
		if w.kind == Agent.Kind.PERSON and rel.length_squared() < 22000.0 and rel.dot(player.agent.dir) > -20.0 and randf() < 0.16:
			said.emit(w, Banter.pick("horn"))
			return


## A dog that has decided this rickshaw must go: it runs alongside, barking, and has a go at whatever
## hangs off the side.
func _chase(w: Walker, delta: float) -> void:
	w.timer -= delta
	w.bark += delta
	w.carry_t -= delta
	var t := player.drawn_at()
	var spot := t * Vector2(-4.0, w.chase_side * 13.5)
	var to := spot - w.pos
	var d := to.length()
	var before := w.pos
	w.pos = w.pos.move_toward(spot, DOG_RUN * delta)
	w.vel = (w.pos - before) / maxf(delta, 0.001)
	if w.vel.length_squared() > 16.0:
		w.dir = Vector2.from_angle(lerp_angle(w.dir.angle(), w.vel.angle(), minf(1.0, delta * 10.0)))
	w.step += w.vel.length() * delta / 4.0
	if fmod(w.bark, 0.7) < delta:
		Game.play("bark", randf_range(0.9, 1.25), -6.0 - w.pos.distance_to(player.position) / 30.0)
	var hangs := hanging.x if w.chase_side < 0.0 else hanging.y
	if d < 16.0 and hangs > 0.0 and w.carry == "":
		dog_grab.emit(w, w.chase_side)
		_run_off(w)
		return
	if w.timer <= 0.0 or d > 230.0 or player.lift > 10.0:
		_settle(w)


## Off it goes with what it got, tail up.
func _run_off(w: Walker) -> void:
	var away := (w.pos - player.position).normalized()
	w.rush = away * 70.0 - player.agent.dir * 20.0
	w.dir = w.rush.normalized()
	w.mode = Mode.LEAP
	w.timer = 1.2


func _dogs_notice(w: Walker) -> void:
	if w.chased or not live or player.lift > 10.0 or w.mode == Mode.LEAP:
		return
	if _dog_wait > Time.get_ticks_msec() * 0.001 and dog_odds < 1.0:
		return
	var rel := w.pos - player.position
	if rel.length_squared() > DOG_NOTICE * DOG_NOTICE or player.agent.vel.length() < DOG_SPEED:
		return
	w.chased = true
	if randf() >= dog_odds:
		return
	w.mode = Mode.CHASE
	w.timer = DOG_LONG
	w.bark = 0.0
	_dog_wait = Time.get_ticks_msec() * 0.001 + (DOG_LONG + DOG_GAP) / maxf(Engine.time_scale, 0.01)
	w.chase_side = 1.0 if rel.dot(player.agent.dir.orthogonal() * -1.0) >= 0.0 else -1.0
	dog_chase.emit(w)

# --- one walker ------------------------------------------------------------------------------

func _lane(w: Walker) -> float:
	var e := w.edge >> 1
	return w.side * (city.e_width[e] * 0.5 + maxf(3.5, city.e_foot[e] * 0.5))


func _walk(w: Walker, delta: float) -> void:
	if w.mode == Mode.CHASE:
		_chase(w, delta)
		return
	if w.kind == Agent.Kind.DOG:
		_dogs_notice(w)
		if w.mode == Mode.CHASE:
			return
		if w.carry != "":
			w.carry_t -= delta
			if w.carry_t <= 0.0:
				w.carry = ""
	w.timer -= delta
	if w.mode == Mode.LEAP:
		w.pos += w.rush * delta
		w.rush *= exp(-3.5 * delta)
		w.vel = w.rush
		if w.timer <= 0.0:
			_settle(w)
		return
	_watch_out(w)
	if w.mode == Mode.LEAP:
		return
	var before := w.pos
	var e := w.edge >> 1
	var lane := _lane(w)
	match w.mode:
		Mode.DANCE:
			w.across = move_toward(w.across, w.dance_at, 9.0 * delta)
			w.step += delta * 5.5
			if w.timer <= 0.0:
				w.mode = Mode.CROSS if absf(w.across) < city.e_width[e] * 0.5 else Mode.WALK
				w.timer = 0.5
		Mode.WALK:
			w.along += w.pace * delta
			w.across = move_toward(w.across, lane, 9.0 * delta)
			w.until_cross -= delta * (2.4 if _in_your_path(w) else 1.0)
			if w.until_cross <= 0.0:
				w.until_cross = randf_range(5.0, 20.0)
				if randf() < 0.2 and w.kind == Agent.Kind.PERSON:
					w.mode = Mode.STAND
					w.timer = randf_range(1.5, 5.0)
				elif city.e_class[e] <= 5:
					w.mode = Mode.CROSS
					w.side = -w.side
		Mode.STAND:
			if w.timer <= 0.0:
				w.mode = Mode.WALK
		Mode.CROSS, Mode.RUN:
			var fast := w.pace * (2.6 if w.mode == Mode.RUN else 1.35)
			w.across = move_toward(w.across, lane, fast * delta)
			w.along += w.pace * 0.25 * delta
			if absf(w.across - lane) < 0.5:
				w.mode = Mode.WALK
				w.until_cross = randf_range(5.0, 20.0)
			elif w.timer <= 0.0 and absf(w.across) < city.e_width[e] * 0.5 - 4.0:
				w.timer = 0.3
				_hesitate(w)
		Mode.WAIT:
			if w.timer <= 0.0:
				w.mode = Mode.RUN if randf() < 0.45 else Mode.CROSS
				w.timer = randf_range(0.4, 1.0)
				if randf() < 0.22:
					w.side = -w.side             # second thoughts: back the way they came
	# end of the road piece: carry on round the corner
	if w.along > city.e_length[e] - 2.0:
		if w.mode == Mode.WALK or w.mode == Mode.STAND:
			_turn_corner(w)
		else:
			w.along = city.e_length[e] - 2.0
	city.locate(w.edge, w.along)
	var goal := city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * w.across
	w.pos = w.pos.move_toward(goal, maxf(w.pace * 3.2, 60.0) * delta)
	w.vel = (w.pos - before) / maxf(delta, 0.001)
	if w.vel.length_squared() > 16.0 and w.mode != Mode.DANCE:
		w.dir = Vector2.from_angle(lerp_angle(w.dir.angle(), w.vel.angle(), minf(1.0, delta * 9.0)))
		w.step += w.vel.length() * delta / 5.5


## A little way ahead of the player: the moment everyone decides to cross.
func _in_your_path(w: Walker) -> bool:
	var rel := w.pos - player.position
	var f := rel.dot(player.agent.dir)
	return f > 120.0 and f < 430.0 and absf(rel.cross(player.agent.dir)) < 130.0


## Anything bearing down on them in the next second?
func _hesitate(w: Walker) -> void:
	for v in traffic.vehicles:
		var rel := w.pos - v.position
		if rel.length_squared() < 16000.0 and v.speed > 20.0 and v.lift < 10.0:
			var f := rel.dot(v.agent.dir)
			if f > 0.0 and f < v.agent.half_len + v.speed * 0.9 and absf(rel.cross(v.agent.dir)) < v.agent.half_wid + 10.0:
				w.mode = Mode.WAIT
				w.timer = randf_range(0.4, 1.1)
				w.dir = -v.agent.dir
				return
	if player.lift > 10.0:
		return
	var rel := w.pos - player.position
	var pv := player.agent.vel
	var sp := pv.length()
	if sp > 50.0 and rel.length() < 60.0 + sp:
		var f := rel.dot(pv / sp)
		if f > 0.0 and absf(rel.cross(pv / sp)) < 26.0 and randf() < 0.72:
			w.mode = Mode.WAIT if randf() < 0.7 else Mode.RUN
			w.timer = randf_range(0.5, 1.2)
			w.dir = -pv / sp


## Jump clear of the rickshaw at the last moment.
func _watch_out(w: Walker) -> void:
	if player.lift > 10.0:
		return                              # it is up on the flyover
	var pv := player.agent.vel
	var sp := pv.length()
	if sp < 42.0:
		# at walking pace just do not stand inside each other
		var away := w.pos - player.position
		if away.length_squared() < 170.0:
			w.pos += away.normalized() * 0.7
		return
	var rel := w.pos - player.position
	var fwd := pv / sp
	var f := rel.dot(fwd)
	if f < -14.0 or f > 14.0 + sp * 0.30:
		return
	var off := rel.cross(fwd)            # positive: they are to the left
	if absf(off) > player.agent.half_wid + 3.5:
		return
	var left := Vector2(fwd.y, -fwd.x)
	w.rush = left * (1.0 if off >= 0.0 else -1.0) * (70.0 + sp * 0.42) + fwd * sp * 0.15
	w.dir = w.rush.normalized()
	w.mode = Mode.LEAP
	w.timer = 0.55
	if w.kind == Agent.Kind.PERSON:
		said.emit(w, Banter.pick("road" if player.surface == City.Surface.ROAD else "footpath"))
	jumped.emit(w)


## After a leap, pick up the nearest footpath.
func _settle(w: Walker) -> void:
	city.nearest(w.pos)
	if city.near_edge < 0:
		w.pos = Vector2(-1e6, 0)        # off the map: recycled
		return
	w.edge = city.near_edge * 2
	w.along = city.near_along
	city.locate(w.edge, w.along)
	w.across = (w.pos - city.at_point).dot(Vector2(-city.at_dir.y, city.at_dir.x))
	w.side = signf(w.across) if w.across != 0.0 else 1.0
	w.mode = Mode.RUN if absf(w.across) < city.e_width[city.near_edge] * 0.5 else Mode.STAND
	w.timer = randf_range(1.0, 2.5)
	w.until_cross = randf_range(8.0, 20.0)


func _turn_corner(w: Walker) -> void:
	var e := w.edge >> 1
	var node := city.e_a[e] if w.edge & 1 else city.e_b[e]
	var options := city.roads_at(node)
	var de := options[randi() % options.size()]
	if city.deck.has(de >> 1):
		de = w.edge ^ 1                      # nobody walks up a flyover: back the way they came
	city.locate(w.edge, w.along)
	var here := w.pos
	w.edge = de
	w.along = 2.0
	city.locate(de, 2.0)
	var off := (here - city.at_point).dot(Vector2(-city.at_dir.y, city.at_dir.x))
	if off != 0.0:
		w.side = signf(off)
	w.across = _lane(w)


func _try_spawn(center: Vector2, min_d: float, max_d: float, anywhere: bool) -> void:
	var p := center + Vector2.from_angle(randf() * TAU) * sqrt(randf_range(min_d * min_d, max_d * max_d))
	var list := city.edges_near(p)
	if list.is_empty():
		return
	var e := list[randi() % list.size()]
	if city.e_length[e] < 50.0 or (city.e_class[e] > 3 and randf() < 0.65) or city.deck.has(e):
		return
	var w := Walker.new()
	w.edge = e * 2 + randi() % 2
	w.side = [-1.0, 1.0].pick_random()
	w.along = randf() * (city.e_length[e] - 4.0)
	w.across = _lane(w)
	var zebra: Array = city.e_zebra.get(e, [])
	if not zebra.is_empty() and randf() < 0.4:
		w.along = clampf(float(zebra.pick_random()) if w.edge & 1 == 0 else city.e_length[e] - float(zebra.pick_random()), 0.0, city.e_length[e] - 4.0)
	city.locate(w.edge, w.along)
	w.pos = city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * w.across
	w.dir = city.at_dir
	var d := w.pos.distance_to(center)
	if d < min_d or d > max_d or (not anywhere and view.grow(16.0).has_point(w.pos)):
		return
	if randf() < dog_share:
		w.kind = Agent.Kind.DOG
		w.half_len = 5.0
		w.half_wid = 2.2
		w.pace = randf_range(20.0, 34.0)
		var t := Art.dog(randi() % 3)
		w.looks = [t, t, t, t]
	else:
		w.kind = Agent.Kind.PERSON
		w.half_len = 2.6
		w.half_wid = 4.0
		w.pace = randf_range(10.0, 17.0)
		_dress(w)
	w.bold = randf()
	w.until_cross = randf_range(0.5, 14.0)
	walkers.append(w)


## Clothes for the neighbourhood: lanyards and backpacks round the offices, white caps in the villages,
## flowing things in Koregaon Park.
func _dress(w: Walker) -> void:
	var hair: String = HAIR.pick_random()
	var cloth: String = KURTAS.pick_random()
	var second := ""
	var pack := ""
	var sari := 0.45
	match zone:
		City.Zone.OFFICE, City.Zone.TOWERS:
			sari = 0.12
			if randf() < 0.75:
				cloth = SHIRTS.pick_random()
				pack = PACKS.pick_random() if randf() < 0.7 else ""
		City.Zone.VILLAGE:
			if randf() < 0.45:
				cloth = "#f2efe6"
				hair = "#fbf8ee"          # a Gandhi cap
				sari = 0.0
		City.Zone.PETH:
			if randf() < 0.14:
				cloth = "#f2efe6"
				hair = "#1d1b20"          # a black Pune cap
				sari = 0.0
		City.Zone.CANTONMENT, City.Zone.FLATS:
			if randf() < 0.3:
				pack = PACKS.pick_random()
				sari = 0.0
		City.Zone.BUNGALOW:
			if area == "Koregaon Park" and randf() < 0.45:
				var robe: Array = ROBES.pick_random()
				cloth = robe[0]
				second = robe[1]
				sari = 0.0
	var lady := false
	if randf() < sari:
		var pair: Array = SARIS.pick_random()
		cloth = pair[0]
		second = pair[1]
		pack = ""
		lady = true
	w.who = call_them(lady, hair in ["#6f6a66", "#e8e4d8"], pack != "", second != "" and not lady)
	for k in 4:
		w.looks.append(Art.person(cloth, second, hair, k, pack))

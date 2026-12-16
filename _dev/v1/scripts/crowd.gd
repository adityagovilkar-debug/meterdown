class_name Crowd
extends Node2D
## People on foot and street dogs. They walk the footpaths and cross wherever the mood takes them:
## a hand held out, a pause in the middle of the road, a change of mind. They see you coming and
## jump, so nobody is ever hurt. Making them jump costs josh; doing it on the footpath, a fine.

signal said(agent: Agent, text: String)
signal jumped(agent: Agent)

enum Mode { WALK, STAND, CROSS, WAIT, RUN, LEAP }

const KEEP := 900.0
const KURTAS: Array[String] = ["#e8e2d2", "#c7d3dc", "#b5473f", "#4c6b9a", "#6a8f5a", "#d9a441", "#3c4250", "#8c6a4a", "#d8d0e0"]
const SARIS: Array = [["#b5305a", "#e8b33a"], ["#2f7f6a", "#f0d27a"], ["#d9762b", "#7a2f6a"], ["#4a4fa0", "#e58fa8"], ["#c23b34", "#2f6f4a"], ["#e8d27a", "#b5473f"], ["#6a3a8a", "#e0c060"]]
const HAIR: Array[String] = ["#1f1715", "#1f1715", "#2b211e", "#6f6a66", "#e8e4d8"]
const YELPS: Array[String] = ["अहो, बघून!", "आई गं!", "अरे!", "दिसत नाही का?", "फूटपाथ आहे हा!", "एवढी घाई होती तर काल निघायचं!", "रिक्षा आहे की विमान?", "ब्रेक आहे का त्याला?"]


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


var city: City
var player: Player
var traffic: Traffic
var amount := 120
var walkers: Array[Walker] = []
var view := Rect2()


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
		if walkers.size() >= amount:
			break
		_try_spawn(center, 60.0, KEEP * 0.9, true)


func _physics_process(delta: float) -> void:
	for i in range(walkers.size() - 1, -1, -1):
		var w := walkers[i]
		_walk(w, delta)
		if w.pos.distance_to(player.position) > KEEP:
			walkers.remove_at(i)
	for k in 5:
		if walkers.size() < amount:
			_try_spawn(player.position, 0.0, KEEP * 0.95, false)
	traffic.extra.assign(walkers)
	queue_redraw()


func _draw() -> void:
	var r := view.grow(30.0)
	for w in walkers:
		if not r.has_point(w.pos):
			continue
		var pose := 0
		match w.mode:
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
		var a := w.dir.angle()
		draw_set_transform(w.pos + Vector2(1.8, 2.2) * (2.2 if w.mode == Mode.LEAP else 1.0), a)
		draw_texture_rect(t, Rect2(-s * 0.5, s), false, Color(0.07, 0.05, 0.14, 0.4))
		draw_set_transform(w.pos, a)
		draw_texture_rect(t, Rect2(-s * 0.5, s), false)


# --- one walker ------------------------------------------------------------------------------

func _lane(w: Walker) -> float:
	var e := w.edge >> 1
	return w.side * (city.e_width[e] * 0.5 + maxf(3.5, city.e_foot[e] * 0.5))


func _walk(w: Walker, delta: float) -> void:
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
	if w.vel.length_squared() > 16.0:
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
		if rel.length_squared() < 16000.0 and v.speed > 20.0:
			var f := rel.dot(v.agent.dir)
			if f > 0.0 and f < v.agent.half_len + v.speed * 0.9 and absf(rel.cross(v.agent.dir)) < v.agent.half_wid + 10.0:
				w.mode = Mode.WAIT
				w.timer = randf_range(0.4, 1.1)
				w.dir = -v.agent.dir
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
		said.emit(w, YELPS.pick_random())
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
	var options := city.all_edges[node]
	var de := options[randi() % options.size()]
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
	if city.e_length[e] < 50.0 or (city.e_class[e] > 3 and randf() < 0.65):
		return
	var w := Walker.new()
	w.edge = e * 2 + randi() % 2
	w.side = [-1.0, 1.0].pick_random()
	w.along = randf() * (city.e_length[e] - 4.0)
	w.across = _lane(w)
	var zebra: Array = city.e_zebra[e]
	if not zebra.is_empty() and randf() < 0.4:
		w.along = clampf(float(zebra.pick_random()) if w.edge & 1 == 0 else city.e_length[e] - float(zebra.pick_random()), 0.0, city.e_length[e] - 4.0)
	city.locate(w.edge, w.along)
	w.pos = city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * w.across
	w.dir = city.at_dir
	var d := w.pos.distance_to(center)
	if d < min_d or d > max_d or (not anywhere and view.grow(16.0).has_point(w.pos)):
		return
	if randf() < 0.06:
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
		var sari := randf() < 0.45
		var pair: Array = SARIS.pick_random() if sari else [KURTAS.pick_random(), ""]
		var hair: String = HAIR.pick_random()
		for k in 4:
			w.looks.append(Art.person(pair[0], pair[1], hair, k))
	w.bold = randf()
	w.until_cross = randf_range(0.5, 14.0)
	walkers.append(w)

extends Node
## Game flow for Teen Chaki: the stand (title) → a run or a free ride → results.
## The world is drawn small (540 pixels high) in its own viewport and enlarged with crisp pixels.
##
## Test switches (after `--` on the Godot command line):
##   --run N          start run N (1–6) straight away; 0 is a free ride
##   --at X,Y[,DEG]   put the rickshaw here, in world pixels
##   --geo LAT,LON[,DEG]   the same, by latitude and longitude
##   --hold ACTION    keep an input action pressed (e.g. accelerate); may be repeated
##   --tap ACTION@S   press an action briefly at S seconds (e.g. pause@4); may be repeated
##   --save PATH      keep best times in this file; without it, test runs save nothing
##   --body X         start each run with the rickshaw at X condition (0 to 1)
##   --josh X         start each run with X josh (0 to 1)
##   --auto           let the test driver follow the route
##   --fast N         run the game clock N times as fast
##   --traffic N      how many vehicles
##   --after SECONDS  when to take the shot / print the report (default 2)
##   --shot PATH      save a screenshot to PATH, then quit (needs a window, not --headless)
##   --film DIR,N     save a numbered screenshot every N seconds
##   --report         print where things stand, then quit
##   --trace          print position and speed every half second
##   --map            open the city map
##   --title          stay on the title screen

const VIEW_H := 540.0
const FINE := 3.0                        ## seconds added for chasing people off the footpath
const MEDAL := [1.15, 1.45, 1.9]         ## gold, silver, bronze, as a share of the route's own time
const TITLE_SPOT := Vector2(18.5163, 73.8562)

enum State { TITLE, COUNT, PLAYING, PAUSED, DONE }

var state := State.TITLE
var city := City.new()
var run_index := -1                      ## -1 is a free ride
var run_time := 0.0
var count_left := 0.0
var goals := [0.0, 0.0, 0.0]
var near := 0
var bumps := 0
var fines := 0
var top_speed := 0.0
var near_chain := 0
var chain_left := 0.0

var _cam := Vector2.ZERO
var _look := Vector2.ZERO
var _shake := 0.0
var _heat := 0.0
var _route_wait := 0.0
var _route := PackedVector2Array()
var _last_skid := [Vector2.INF, Vector2.INF]
var _horn_was := false
var _view := Vector2(960, 540)
var _unit := 1.0                         # screen units per world pixel
var _rows: Array = []
var _test := {}
var _test_clock := 0.0
var _slow_frames := 0
var _frames := 0
var _stuck_for := 0.0

@onready var _port: SubViewport = $World
@onready var _streets: Streets = $World/Streets
@onready var _marks: StreetMarks = $World/Marks
@onready var _traffic: Traffic = $World/Traffic
@onready var _crowd: Crowd = $World/Crowd
@onready var _player: Player = $World/Player
@onready var _screen: ColorRect = $Screen
@onready var _hud: Hud = $HUD


func _ready() -> void:
	_test = _parse_test_args()
	if _test.has("seed"):
		seed(_test.seed)
	Game.setup(self)
	city.load_data()
	_streets.setup(city)
	_player.setup(city, _streets)
	_traffic.setup(city, _player)
	_crowd.setup(city, _player, _traffic)
	_marks.setup(city, _traffic)
	_hud.city = city
	_hud.map_tex = load("res://data/minimap.png")
	_hud.to_screen = _to_screen
	_hud.action.connect(_on_hud_action)
	_player.crashed.connect(_on_crash)
	_player.jolted.connect(func(s: float) -> void: _shake = maxf(_shake, s * 5.0))
	_player.toppled_scooters.connect(_on_toppled)
	_traffic.near_miss.connect(_on_near_miss)
	_traffic.said.connect(_hud.say)
	_crowd.said.connect(_hud.say)
	_crowd.jumped.connect(_on_jumped)
	if _test.has("traffic"):
		_traffic.amount = _test.traffic
	(_screen.material as ShaderMaterial).set_shader_parameter("world", _port.get_texture())
	get_viewport().size_changed.connect(_fit)
	_fit()
	_measure_runs()
	if _test.has("report"):
		print("[teen chaki] ready after %d ms" % Time.get_ticks_msec())
	if _test.has("run"):
		_start(_test.run - 1)
		count_left = 0.01
	else:
		_show_title()
	for a: String in _test.get("hold", []):
		Input.action_press(a)
	if _test.has("fast"):
		Engine.time_scale = _test.fast
		Engine.max_physics_steps_per_frame = 32


## Route length and time for each run, for the list and the medals.
func _measure_runs() -> void:
	for r: Array in city.runs:
		city.set_goal(int(r[7]), r[8])
		city.locate(int(r[5]) * 2, r[6])
		var path := city.route_from(city.at_point, city.at_dir)
		city.nearest(city.at_point, true)
		_rows.append({"name": r[0], "mr": r[1], "from": r[2], "to": r[3], "km": City.path_length(path) / 10000.0,
			"par": _path_seconds(path), "best": "", "path": path})


## Seconds the route takes at each road's usual speed, with a little for every bend.
func _path_seconds(path: PackedVector2Array) -> float:
	var t := 0.0
	for i in range(1, path.size()):
		var mid := (path[i - 1] + path[i]) * 0.5
		city.nearest(mid, true)
		var v := City.CLASS_SPEED[city.e_class[city.near_edge]] if city.near_edge >= 0 else 90.0
		t += path[i - 1].distance_to(path[i]) / v
		if i + 1 < path.size():
			var turn := absf((path[i] - path[i - 1]).angle_to(path[i + 1] - path[i]))
			if turn > 0.8:
				t += 1.4
	return t


# --- flow ------------------------------------------------------------------------------------

func _show_title() -> void:
	get_tree().paused = false
	state = State.TITLE
	run_index = -1
	_player.active = false
	_marks.show_goal = false
	_marks.route.clear()
	_hud.goal = Vector2.INF
	_hud.big_map = false
	_hud.clear_notes()
	for i in _rows.size():
		_rows[i].best = Hud.clock(Game.best(i)) if Game.best(i) > 0.0 else ""
	var stand := _stand()
	_place_at(stand.origin, stand.get_rotation())
	_hud.show_title(_rows)


func _start(i: int) -> void:
	get_tree().paused = false
	run_index = i
	run_time = 0.0
	near = 0
	bumps = 0
	fines = 0
	top_speed = 0.0
	near_chain = 0
	_stuck_for = 0.0
	_marks.marks.clear()
	_hud.clear_notes()
	_hud.big_map = _test.has("map")
	var stand := _stand()
	var spot := stand.origin
	var angle := stand.get_rotation()
	if i >= 0:
		var r: Array = city.runs[i]
		city.set_goal(int(r[7]), r[8])
		_marks.set_goal(int(r[7]), r[8])
		_hud.goal = _marks.goal_point
		for k in 3:
			goals[k] = _rows[i].par * MEDAL[k]
		_route = _rows[i].path
		city.locate(int(r[5]) * 2, r[6])
		spot = city.at_point
		angle = (_route[mini(1, _route.size() - 1)] - _route[0]).angle()
	else:
		city.goal_edge = -1
		_route = PackedVector2Array()
		_marks.show_goal = false
		_hud.goal = Vector2.INF
	if _test.has("at"):
		spot = _test.at
		angle = _test.get("angle", 0.0)
	_place_at(spot, angle)
	if _test.has("body"):
		_player.condition = _test.body
	if _test.has("josh"):
		_player.josh = _test.josh
	_player.active = false
	state = State.COUNT
	count_left = 3.2
	_route_wait = 0.0
	_hud.show_play()
	if i >= 0:
		_hud.toast("%s → %s" % [city.runs[i][2], city.runs[i][3]])
	else:
		_hud.toast("Free ride")


## Where the rickshaw waits on the title screen and starts a free ride: the kerb outside Dagdusheth.
func _stand() -> Transform2D:
	city.nearest(_geo(TITLE_SPOT), true)
	var e := city.near_edge
	city.locate(e * 2, city.near_along)
	var n := Vector2(-city.at_dir.y, city.at_dir.x)
	return Transform2D(city.at_dir.angle(), city.at_point - n * (city.e_width[e] * 0.5 - 13.0))


func _place_at(p: Vector2, angle: float) -> void:
	_player.place(p, Vector2.from_angle(angle))
	_cam = p
	_look = Vector2.ZERO
	_shake = 0.0
	_update_camera(0.0)
	_streets.stream(_view_rect(), true)
	_traffic.clear()
	_crowd.clear()
	_traffic.populate(p)
	_crowd.populate(p)


func _set_paused(on: bool) -> void:
	if on:
		state = State.PAUSED
		get_tree().paused = true
		Game.engine(1.0, -60.0)
		Game.horn(false)
		_hud.show_pause()
	else:
		state = State.PLAYING
		get_tree().paused = false
		_hud.show_play()


func _finish(ok: bool) -> void:
	state = State.DONE
	_player.active = false
	var medal := -1
	var prev := 0.0
	if ok:
		for k in 3:
			if run_time <= goals[k]:
				medal = k
				break
		Game.play("bell", 1.0, -3.0)
		# Test runs (command-line switches) never touch the real save file.
		prev = Game.best(run_index) if not _test.is_empty() and not _test.has("save") else Game.record(run_index, run_time)
	var heads := ["एकदम भारी!", "लई भारी!", "चालतंय की!"]
	_hud.show_results({
		"ok": ok, "head": (heads[medal] if medal >= 0 else "पोहोचलो एकदाचे!") if ok else "रिक्षा बंद पडली",
		"sub": "%s, in one piece" % city.runs[run_index][3] if ok else "The rickshaw has given up. A tow to the garage, then.",
		"time": run_time, "medal": medal, "prev": prev, "goals": goals, "near": near, "bumps": bumps, "fines": fines,
		"top": roundi(top_speed * 0.36), "more": run_index < city.runs.size() - 1,
	})


func _on_hud_action(what: String, arg: int) -> void:
	match what:
		"start":
			_start(arg)
		"free":
			_start(-1)
		"resume":
			_set_paused(false)
		"restart":
			_start(run_index)
		"next":
			_start(run_index + 1)
		"title":
			_show_title()
		"quit":
			get_tree().quit()


# --- events on the road ----------------------------------------------------------------------

func _on_crash(force: float, other: Node) -> void:
	if other is Vehicle:
		_traffic.hit_by_player(other, force)
	if force < 24.0:
		return
	_shake = maxf(_shake, clampf(force / 16.0, 1.0, 11.0))
	Game.play("crash" if force > 85.0 else "bump", randf_range(0.88, 1.1), clampf(-14.0 + force / 14.0, -14.0, 0.0))
	if state != State.PLAYING:
		return
	bumps += 1
	near_chain = 0
	_player.josh = maxf(0.0, _player.josh - 0.04 - force * 0.0006)
	_player.condition = maxf(0.0, _player.condition - maxf(0.0, force - 55.0) * 0.0006)
	if _player.condition <= 0.0:
		if run_index >= 0:
			_finish(false)
		else:
			_player.condition = 1.0
			_hud.toast("Patched up at the roadside")


func _on_near_miss(v: Vehicle, gap: float) -> void:
	if state != State.PLAYING:
		return
	near += 1
	near_chain = near_chain + 1 if chain_left > 0.0 else 1
	chain_left = 3.0
	var close := gap < 3.0
	_player.josh = minf(1.0, _player.josh + (0.075 if close else 0.05) + 0.012 * mini(near_chain, 6))
	Game.play("whoosh", randf_range(0.95, 1.2), -7.0)
	var text := "Just missed!" if close else "Near miss"
	if near_chain > 1:
		text += " ×%d" % near_chain
	_hud.pop((v.position + _player.position) * 0.5, text, Hud.YELLOW if near_chain < 4 else Hud.RED)


func _on_jumped(a: Agent) -> void:
	if state != State.PLAYING or a.kind != Agent.Kind.PERSON:
		return
	near_chain = 0
	if _player.surface == City.Surface.ROAD:
		_player.josh = maxf(0.0, _player.josh - 0.05)
		_hud.pop(a.pos, "माफ करा!", Hud.CREAM)
		return
	# on the footpath it is your fault
	_player.josh = maxf(0.0, _player.josh - 0.10)
	fines += 1
	if run_index >= 0:
		run_time += FINE
		_hud.pop(a.pos, "Footpath! Fine +%d s" % int(FINE), Hud.RED)
	else:
		_hud.pop(a.pos, "Fine!", Hud.RED)
	Game.play("whistle", randf_range(0.96, 1.05), -10.0)


func _on_toppled(n: int) -> void:
	_player.josh = maxf(0.0, _player.josh - 0.03 * n)
	if state == State.PLAYING:
		_hud.pop(_player.position, "Oops", Hud.CREAM)


# --- camera ----------------------------------------------------------------------------------

func _fit() -> void:
	var logical := get_viewport().get_visible_rect().size
	var real := Vector2(get_window().size)
	if real.y < 10.0 or logical.y < 10.0:
		return
	_view = Vector2(ceilf(VIEW_H * logical.x / logical.y), VIEW_H)
	_unit = logical.y / VIEW_H
	_port.size = Vector2i(_view) + Vector2i(2, 2)
	var m := _screen.material as ShaderMaterial
	m.set_shader_parameter("world_size", Vector2(_port.size))
	m.set_shader_parameter("view_size", _view)
	m.set_shader_parameter("zoom", real.y / VIEW_H)


func _view_rect() -> Rect2:
	return Rect2(_cam - _view * 0.5, _view)


func _to_screen(p: Vector2) -> Vector2:
	return (p - _cam + _view * 0.5) * _unit


func _update_camera(delta: float) -> void:
	var v := _player.agent.vel
	var want := Vector2(clampf(v.x * 0.78, -175.0, 175.0), clampf(v.y * 0.66, -125.0, 125.0))
	if state == State.TITLE:
		want = Vector2(-_view.x * 0.17, 0.0)       # keep the rickshaw clear of the menu
	_look = _look.lerp(want, 1.0 - exp(-2.6 * delta)) if delta > 0.0 else want
	_cam = _player.position + _look
	if _shake > 0.05:
		_cam += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
		_shake *= exp(-9.0 * delta)
	_cam = _cam.clamp(_view * 0.5 + Vector2(30, 30), city.size - _view * 0.5 - Vector2(30, 30))
	var corner := _cam - _view * 0.5
	var whole := corner.floor()
	_port.canvas_transform = Transform2D(0.0, -whole)
	var m := _screen.material as ShaderMaterial
	m.set_shader_parameter("shift", corner - whole)
	m.set_shader_parameter("heat", _heat)
	_streets.set_camera(_cam, _player.position)
	var r := _view_rect()
	_marks.view = r
	_traffic.view = r
	_crowd.view = r


# --- per frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if state == State.PAUSED:
		return
	_frames += 1
	if delta > 0.0205 * Engine.time_scale:
		_slow_frames += 1
	_heat = lerpf(_heat, 1.0 if _player.boosting else 0.0, 1.0 - exp(-6.0 * delta))
	_update_camera(delta)
	_streets.stream(_view_rect())
	_engine_sound()
	if state == State.PLAYING or state == State.COUNT:
		_route_wait -= delta
		if _route_wait <= 0.0 and city.goal_edge >= 0:
			_route_wait = 0.35
			_route = city.route_from(_player.position, _player.agent.dir)
			_marks.route = _route
			_hud.route = _route
			_hud.left_m = City.path_length(_route) / 10.0
		elif city.goal_edge < 0:
			_marks.route = PackedVector2Array()
			_hud.route = PackedVector2Array()
		_hud.free_ride = run_index < 0
		_hud.run_time = run_time
		_hud.goals = goals
		_hud.kmh = _player.speed * 0.36
		_hud.josh = _player.josh
		_hud.condition = _player.condition
		_hud.boosting = _player.boosting
		_hud.me = _player.position
		_hud.my_angle = _player.rotation
		_hud.fares = {"near": near, "bumps": bumps, "fines": fines}
		if city.near_edge >= 0 and _player.surface != City.Surface.DIRT:
			city.nearest(_player.position)
			var n := city.road_name(city.near_edge)
			if n[0] != "" or n[1] != "":
				_hud.street = n


func _engine_sound() -> void:
	if state == State.TITLE or state == State.DONE:
		Game.engine(0.8, -26.0)
		Game.horn(false)
		return
	var v := absf(_player.speed) / Player.TOP
	var gas := Input.get_action_strength("accelerate") if _player.active else 0.0
	Game.engine(0.75 + v * 1.25 + gas * 0.15 + (0.25 if _player.boosting else 0.0), -15.0 + gas * 3.5 + v * 2.0)
	Game.horn(_player.honking)
	if _player.honking and not _horn_was:
		_traffic.hear_horn()
	_horn_was = _player.honking
	_marks.horn_from = _player.agent if _player.honking else null


func _physics_process(delta: float) -> void:
	chain_left -= delta
	if state == State.COUNT:
		var before := ceili(count_left - 0.2)
		count_left -= delta
		var now := ceili(count_left - 0.2)
		if now != before and now > 0:
			Game.play("tick", 1.0, -6.0)
		_hud.count = str(now) if now > 0 and now <= 3 else ""
		if count_left <= 0.2:
			state = State.PLAYING
			_player.active = true
			_hud.count = ""
			Game.play("go", 1.0, -6.0)
			_hud.toast("चला, निघा!")
	elif state == State.PLAYING:
		run_time += delta
		top_speed = maxf(top_speed, _player.speed)
		_skid_marks()
		if run_index >= 0:
			var rel := _player.position - _marks.goal_point
			if absf(rel.dot(_marks.goal_dir)) < 20.0 and absf(rel.cross(_marks.goal_dir)) < _marks.goal_half + 14.0:
				_finish(true)
		# nobody may leave the map
		var p := _player.position
		var inside := p.clamp(Vector2(90, 90), city.size - Vector2(90, 90))
		if p != inside:
			_player.linear_velocity += (inside - p) * 4.0
	if _test.has("auto"):
		_auto_drive(delta)
	if not _test.is_empty():
		_run_test(delta)


func _skid_marks() -> void:
	var d := _player.agent.dir
	var n := Vector2(-d.y, d.x)
	var slip := absf(_player.linear_velocity.dot(n))
	for k in 2:
		var at := _player.position - d * 8.0 + n * (6.0 if k else -6.0)
		if slip > 38.0 and _player.surface != City.Surface.DIRT:
			if _last_skid[k] != Vector2.INF:
				_marks.skid(_last_skid[k], at)
			_last_skid[k] = at
		else:
			_last_skid[k] = Vector2.INF


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("music"):
		Game.set_music(not Game.music_on())
	elif event.is_action_pressed("fullscreen"):
		var w := get_window()
		w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
	elif event.is_action_pressed("pause"):
		if _hud.big_map:
			_hud.big_map = false
		elif state == State.PLAYING or state == State.PAUSED:
			_set_paused(state == State.PLAYING)
	elif event.is_action_pressed("restart") and (state == State.PLAYING or state == State.DONE):
		_start(run_index)
	elif event.is_action_pressed("map") and state == State.PLAYING:
		_hud.big_map = not _hud.big_map


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == State.PLAYING and _test.is_empty():
		_set_paused(true)


func _exit_tree() -> void:
	Game.shutdown()


# --- tests -----------------------------------------------------------------------------------

func _geo(ll: Vector2) -> Vector2:
	# the same projection as _dev/build_city.py
	var kx := 111320.0 * cos(deg_to_rad(18.516)) * 10.0
	return Vector2((ll.y - 73.83) * kx, (18.54 - ll.x) * 1106500.0)


## A stand-in driver: follows the route, dodging with the same eyes the traffic uses.
func _auto_drive(delta: float) -> void:
	_player.auto = true
	if state != State.PLAYING or _route.size() < 2:
		_player.auto_gas = 0.0
		return
	var ahead := 34.0 + maxf(0.0, _player.speed) * 0.42
	# the point that far along the route
	var pts := _route
	var target := pts[pts.size() - 1]
	var walked := -pts[0].distance_to(_player.position) * 0.3
	var bend := 0.0
	for i in range(1, pts.size()):
		var d := pts[i - 1].distance_to(pts[i])
		if i + 1 < pts.size() and walked < 130.0:
			bend = maxf(bend, absf((pts[i] - pts[i - 1]).angle_to(pts[i + 1] - pts[i])) * clampf(1.4 - walked / 130.0, 0.3, 1.0))
		if walked + d >= ahead and target == pts[pts.size() - 1]:
			target = pts[i - 1].lerp(pts[i], clampf((ahead - walked) / maxf(d, 0.1), 0.0, 1.0))
		walked += d
		if walked > 260.0:
			break
	_traffic.look(_player.agent, 130.0, 0.9)
	var best := 2
	var best_score := -INF
	var fwd := _player.agent.dir
	var n := Vector2(-fwd.y, fwd.x)
	var side := (target - _player.position).dot(n)
	for k in 5:
		var s: float = minf(_traffic._free[k], 120.0) + clampf(_traffic._lead[k], -100.0, 150.0) * 0.3
		s -= absf(Traffic.SHIFTS[k] - clampf(side, -22.0, 22.0)) * 0.8
		if s > best_score:
			best_score = s
			best = k
	var aim := target + n * Traffic.SHIFTS[best] * 0.8
	var turn := angle_difference(_player.rotation, (aim - _player.position).angle())
	_player.auto_turn = clampf(turn * 2.6, -1.0, 1.0)
	_player.auto_josh = Input.is_action_pressed("josh")
	var pace := clampf(45.0 + (_traffic._free[best] - 4.0) * 1.5 + maxf(0.0, _traffic._lead[best]) * 0.4, 0.0, 205.0)
	pace = minf(pace, lerpf(190.0, 62.0, clampf(bend / 1.1, 0.0, 1.0)))
	_player.auto_gas = 1.0 if _player.speed < pace else (-0.7 if _player.speed > pace + 25.0 else 0.0)
	_player.auto_josh = _player.josh > 0.5 and bend < 0.2 and _traffic._free[best] > 100.0
	# wedged against something: back out
	_stuck_for = _stuck_for + delta if absf(_player.speed) < 9.0 else maxf(0.0, _stuck_for - delta * 2.0)
	if _stuck_for > 1.6:
		_player.auto_gas = -1.0
		_player.auto_turn = -signf(turn)
		if _stuck_for > 3.0:
			_stuck_for = 0.0


func _run_test(delta: float) -> void:
	_test_clock += delta
	if _test.has("trace") and fmod(_test_clock, 0.5) < delta:
		print("[trace] t=%.1f pos=(%d, %d) v=%d km/h edge=%s surface=%s left=%d m josh=%.2f body=%.2f" % [_test_clock, _player.position.x, _player.position.y,
			_player.speed * 0.36, city.road_name(city.near_edge)[0], City.Surface.keys()[_player.surface], _hud.left_m, _player.josh, _player.condition])
	for tap: Array in _test.get("tap", []):
		if tap[1] >= 0.0 and _test_clock >= tap[1]:
			for down: bool in [true, false]:
				var e := InputEventAction.new()
				e.action = tap[0]
				e.pressed = down
				Input.parse_input_event(e)
			print("[teen chaki] tapped %s, state was %s" % [tap[0], State.keys()[state]])
			tap[1] = -1.0
	if _test.has("film") and fmod(_test_clock, _test.film[1]) < delta:
		_test.film[2] += 1
		get_viewport().get_texture().get_image().save_png("%s%03d.png" % [_test.film[0], _test.film[2]])
	if _test_clock >= _test.get("after", 2.0) or (state == State.DONE and _test_clock > _test.get("done", INF)):
		_finish_test()
	elif state == State.DONE and not _test.has("done"):
		_test.done = _test_clock + 1.0


func _finish_test() -> void:
	if _test.has("report"):
		var still := 0
		var jammed := 0
		var pace := 0.0
		var kinds := {}
		for v in _traffic.vehicles:
			if v.speed < 4.0:
				still += 1
			if v.stuck > 5.0:
				jammed += 1
			pace += v.speed
			var k: String = Agent.Kind.keys()[v.agent.kind]
			kinds[k] = kinds.get(k, 0) + 1
		print("[teen chaki] run=%d state=%s t=%.1f par=%.1f pos=(%d, %d) near=%d bumps=%d fines=%d body=%.2f top=%d km/h left=%d m" % [run_index + 1,
			State.keys()[state], run_time, goals[0], _player.position.x, _player.position.y, near, bumps, fines, _player.condition, top_speed * 0.36, _hud.left_m])
		print("[teen chaki] vehicles=%d standing=%d jammed=%d pace=%d km/h people=%d %s" % [_traffic.vehicles.size(), still, jammed, pace * 0.36 / maxf(1.0, _traffic.vehicles.size()), _crowd.walkers.size(), kinds])
		print("[teen chaki] frames=%d slow=%d physics=%.2f ms script=%.2f ms fps=%d draws=%d" % [_frames, _slow_frames,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	if _test.has("shot"):
		var img := get_viewport().get_texture().get_image()
		img.save_png(_test.shot)
		print("[teen chaki] screenshot saved: ", _test.shot)
	_test.clear()
	get_tree().quit()


func _parse_test_args() -> Dictionary:
	var t := {}
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		var nxt: String = args[i + 1] if i + 1 < args.size() else ""
		match args[i]:
			"--run":
				t.run = int(nxt)
			"--at", "--geo":
				var p := nxt.split_floats(",")
				if p.size() >= 2:
					t.at = _geo(Vector2(p[0], p[1])) if args[i] == "--geo" else Vector2(p[0], p[1])
				if p.size() > 2:
					t.angle = deg_to_rad(p[2])
			"--hold":
				if not t.has("hold"):
					t.hold = []
				t.hold.append(nxt)
			"--tap":
				var q := nxt.split("@")
				if not t.has("tap"):
					t.tap = []
				t.tap.append([q[0], float(q[1])])
			"--after":
				t.after = float(nxt)
			"--fast":
				t.fast = float(nxt)
			"--traffic":
				t.traffic = int(nxt)
			"--seed":
				t.seed = int(nxt)
			"--save":
				t.save = nxt
				Game.save_path = nxt
			"--body":
				t.body = float(nxt)
			"--josh":
				t.josh = float(nxt)
			"--film":
				var q := nxt.rsplit(",", true, 1)
				t.film = [q[0], float(q[1]), 0]
			"--shot":
				t.shot = nxt
			"--auto", "--report", "--trace", "--map", "--title":
				t[args[i].trim_prefix("--")] = true
	return t

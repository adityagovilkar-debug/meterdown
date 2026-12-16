class_name Rules
extends Node2D
## Phase D: the rules of Pune's roads, and the people who see that you keep them.
##
##   The traffic mama   stands by his bike at some signals and at some big chowks. Jump a red light, go the wrong
##                      way down a one-way, or come by with the fake VIP beacon on where he can see you, and he is
##                      after you, whistling. Now and then one was round the corner anyway. Flat out he is a little
##                      quicker than you and slower than a burst, and in the narrow lanes he is slow. Get far enough
##                      ahead, or out of sight for long enough, and he gives up. Let him come alongside and he pulls
##                      you over and writes the fine. Kick him, spit on him or knock him off and it goes up.
##   One-ways           white arrows on the road say which way it goes; a red disc where you are not to come in.
##   No-horn zones      round the real hospitals and schools on the map. Honk inside one and it is a fine.
##   No parking         yellow-and-black kerbs. Stand in one too long (waiting for somebody, at a stall) and the
##                      towing van comes. Drive off before it hooks on, or it drags the rickshaw away, passengers
##                      and all, and getting it back costs money.
##   Puddles            in the rain, and for a while after it. Hit one fast and whoever is on the footpath gets it.
##                      Some hide a pothole.
## App cabs, stray dogs and the city buses are in traffic.gd, crowd.gd and seats.gd.

signal did(what: String, at: Vector2, n: float)

enum Mama { NONE, MOUNTING, CHASE, WRITING, GAVE_UP, LEAVING }
enum Tow { NONE, COMING, HOOKING, DRAGGING, LEAVING }

const NOTICE := 380.0            ## px: how far a mama at his post sees what you do (38 m)
const POST_ODDS := 0.4           ## share of traffic signals with a mama at them
const CHOWK_GAP := 11000.0       ## px driven between mamas at big chowks along the way (about 1.1 km)
const POSTS_MOST := 8
const MAMA_TOP := 228.0          ## px/s (82 km/h) on the main roads: a little quicker than you, slower than a burst
const MAMA_LANE := 125.0         ## px/s (45 km/h) in the lanes of the peths and other narrow streets
const MAMA_PULL := 200.0         ## px/s² he picks up speed with
const CATCH_REACH := 36.0        ## px: this close alongside …
const CATCH_TIME := 0.7          ## … for this long, and he has you
const LOSE := 950.0              ## px behind: he gives up (95 m)
const LOSE_SIGHT := 5.0          ## or out of sight this long, and further behind than SIGHT_FAR
const SIGHT_FAR := 520.0
const CHASE_MAX := 55.0          ## s: and nobody chases anybody longer than this
const HOLD := 3.6                ## s he keeps you while he writes
const FINES := {"red": 100, "wrong": 150, "beacon": 200, "kick": 100, "spit": 50, "hit": 100, "footpath": 50}
const CHARGES := {"red": "jumping the signal", "wrong": "wrong way down a one-way", "beacon": "a fake VIP beacon", "kick": "kicking a policeman",
	"footpath": "driving on the footpath",
	"spit": "spitting on a policeman", "hit": "knocking a policeman off his bike"}
const ROAMING := {"red": 0.3, "wrong": 0.4, "beacon": 0.5}    ## the chance one is round the corner when none was watching
## (the footpath is not in it: a short cut over the footpath is a fine only when a mama at his post, or one already
## after you, sees it)
const ROAM_GAP := 45.0           ## s: never two of those close together
const WRONG_AFTER := 140.0       ## px down a one-way the wrong way before it counts (14 m)
const ZONE_R := 320.0            ## px round a hospital or school that is a no-horn zone (32 m)
const HORN_FINE := 50
const NO_PARK_GAP := 8000.0      ## px driven between no-parking stretches along the way (about 800 m)
const NO_PARK_HALF := 240.0      ## px each side of the middle: about 48 m of kerb
const STALL_NO_PARK := 0.3       ## share of stalls with no parking right outside
const TOW_WAIT := 5.0            ## s stopped in a no-parking stretch before somebody calls the van
const TOW_HOOK := 2.4            ## s from the van stopping in front of you to the hook going on
const TOW_DRAG := 5.0            ## s it drags the rickshaw at least,
const TOW_AWAY := 300.0          ## and px (30 m) it takes it at least, unless it has been 12 s about it
const TOW_FINE := 200
const TOW_TOP := 130.0
const PUDDLE_SPEED := 90.0       ## px/s (32 km/h): through a puddle faster than this and it splashes
const SPLASH_REACH := 52.0
const PUDDLES_MOST := 14
const HOLE_ODDS := 0.35          ## puddles with a pothole under them
const HOSPITAL: Array[String] = ["hospital", "रुग्णालय", "इस्पितळ"]
const SCHOOL: Array[String] = ["school", "vidyalaya", "prashala", "shala", "vidya mandir", "विद्यालय", "शाळा", "प्रशाला", "विद्या मंदिर"]
const KHAKI := "#c4a464"
const CAP := "#f1efe8"


class Post:
	var at := Vector2.ZERO           ## where he stands
	var along := Vector2.RIGHT       ## along the kerb
	var out := Vector2.UP            ## from the road out to him
	var sig := -1                    ## the signal he watches, or -1 at a chowk
	var gone := false                ## off after somebody
	var saw := 0.0                   ## seconds left of the "!" over him


var city: City
var player: Player
var traffic: Traffic
var crowd: Crowd
var seats: Seats
var streets: Streets
var stalls: Stalls
var view := Rect2()
var live := false                ## main.gd: only while a ride is on
var beacon := false              ## main.gd keeps these in step: the fake VIP beacon is on,
var wet := 0.0                   ## how hard it is raining,
var route := PackedVector2Array()    ## and the way ahead (empty on a free ride)
var post_odds := POST_ODDS           ## tests: 1 puts a mama at every signal
var test_puddles := false            ## tests: puddles about, rain or no rain

var posts: Array[Post] = []
var mama: Vehicle = null
var mama_state := Mama.NONE
var charges: Array[String] = []  ## what he has you for
var fine_due := 0                ## and what it comes to, if he catches you
var catch_t := 0.0
var wrong_now := false           ## going the wrong way down a one-way just now
var in_zone: Array = []          ## the no-horn zone you are in: [where, name, Marathi], or []
var zones := {}                  ## Vector2i -> [where, name, Marathi]
var no_park: Array = []          ## [from, to, out]: kerb lines
var parked := 0.0                ## seconds stood in a no-parking stretch
var tow: Vehicle = null
var tow_state := Tow.NONE
var tow_t := 0.0
var puddles: Array = []          ## [where, half length, half width, angle, pothole, age, shown 0 … 1, id]
# what happened on this ride, for the paper and the report
var chases := 0
var escapes := 0
var caught := 0
var fines_paid := 0              ## the mama's fines, the no-horn fines and the towing, all of it
var last_charges: Array[String] = []
var escape_street := ""
var wrong_m := 0.0               ## metres driven the wrong way down one-ways
var wrong_street := ""
var horn_fines := 0
var horn_place := ""
var towed := 0
var towed_aboard := 0
var tow_dodged := 0
var splashed := 0
var splash_street := ""

var _clock := 0.0
var _tick := 0.0
var _zone_tick := 0.0
var _trail := PackedVector3Array()   # where the rickshaw has been, every 12 px: x, y and its height
var _trail_base := 0
var _last := Vector2.INF
var _m_i := 0                    # how far along the trail the mama has got (counting from the very first point)
var _t_i := 0                    # and the towing van
var _mama_t := 0.0
var _chase_t := 0.0
var _unseen := 0.0
var _top := MAMA_TOP
var _road_t := 0.0
var _halts := 0
var _whistle := 0.0
var _roam_wait := 0.0
var _sig_seen := {}
var _stall_seen := {}
var _not_zone := {}
var _driven := 0.0
var _park_driven := 0.0
var _wrong_px := 0.0
var _wrong_edges := {}
var _beacon_t := 0.0
var _beacon_seen := false
var _beacon_rolled := false
var _horn_wait := 0.0
var _rain_left := 0.0
var _puddle_wait := 0.0
var _puddle_id := 0
var _in_puddle := {}
var _arrows: Array = []          # [where, angle, size]: painted on one-ways
var _no_entry: Array = []        # [where, facing]
var _marks_at := Vector2.INF
var _drops: Array = []           # spray: [where, velocity, age, height]
var _tow_from := Vector2.ZERO    # where the rickshaw was when the hook went on
var _tow_wait := 0.0
var _parked_at := Vector2.ZERO   # where the rickshaw stood when somebody phoned for the van
var _make_way := 0.0             # the mama's whistle and the van's horn: traffic moves over, now and then
var _cruise_aim := Vector2.INF
var _low: Node2D
var _mid: Node2D
var _high: Node2D


func setup(c: City, p: Player, t: Traffic, w: Crowd, s: Seats, st: Streets, sl: Stalls) -> void:
	city = c
	player = p
	traffic = t
	crowd = w
	seats = s
	streets = st
	stalls = sl
	_low = Node2D.new()
	_mid = Node2D.new()
	_high = Node2D.new()
	var zs: Array[int] = [3, 6, 9]
	for k in 3:
		var layer: Node2D = [_low, _mid, _high][k]
		layer.z_as_relative = false
		layer.z_index = zs[k]
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		layer.draw.connect(_paint.bind(layer, k))
		add_child(layer)


func clear() -> void:
	if player and player.towed_by != null:
		player.tow(null)
	for v: Vehicle in [mama, tow]:
		if v != null and is_instance_valid(v):
			traffic.remove_steered(v)
	mama = null
	mama_state = Mama.NONE
	tow = null
	tow_state = Tow.NONE
	posts.clear()
	charges.clear()
	fine_due = 0
	catch_t = 0.0
	wrong_now = false
	in_zone = []
	zones.clear()
	no_park.clear()
	parked = 0.0
	puddles.clear()
	_in_puddle.clear()
	_drops.clear()
	chases = 0
	escapes = 0
	caught = 0
	fines_paid = 0
	last_charges.clear()
	escape_street = ""
	wrong_m = 0.0
	wrong_street = ""
	horn_fines = 0
	horn_place = ""
	towed = 0
	towed_aboard = 0
	tow_dodged = 0
	splashed = 0
	splash_street = ""
	_trail.clear()
	_trail_base = 0
	_last = Vector2.INF
	_roam_wait = 20.0                # a ride starts without one on your tail
	_sig_seen.clear()
	_stall_seen.clear()
	_not_zone.clear()
	_driven = CHOWK_GAP * 0.6
	_park_driven = NO_PARK_GAP * 0.5
	_wrong_px = 0.0
	_wrong_edges.clear()
	_beacon_t = 0.0
	_beacon_seen = false
	_beacon_rolled = false
	_horn_wait = 0.0
	_rain_left = 0.0
	_marks_at = Vector2.INF


func _physics_process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	_trail_step()
	_horn_wait -= delta
	_roam_wait -= delta
	if mama != null and not is_instance_valid(mama):
		mama = null
		mama_state = Mama.NONE
	if tow != null and not is_instance_valid(tow):
		tow = null
		tow_state = Tow.NONE
		if player.towed_by != null:
			player.tow(null)
	if not live:
		# the ride is over: nobody is after you any more
		if mama_state in [Mama.MOUNTING, Mama.CHASE]:
			_set_mama(Mama.LEAVING)
			_cruise_aim = Vector2.INF
		if tow_state in [Tow.COMING, Tow.HOOKING]:
			_tow_off(false)
	if live:
		_tick -= delta
		if _tick <= 0.0:
			_tick = 0.25
			_look_about()
		_watch_wrong_way(delta)
		_watch_beacon(delta)
		_watch_parking(delta)
	_puddles(delta)
	if mama != null:
		_ride_mama(delta)
	if tow != null:
		_drive_tow(delta)
	for p in posts:
		p.saw = maxf(0.0, p.saw - delta)
	for d: Array in _drops:
		d[2] += delta
		d[0] += d[1] * delta
		d[1] *= exp(-2.5 * delta)
	_drops = _drops.filter(func(d: Array) -> bool: return d[2] < 0.55)
	if view.size.x > 0.0 and (_marks_at == Vector2.INF or _marks_at.distance_squared_to(view.get_center()) > 160.0 * 160.0):
		_refresh_marks()
	_low.queue_redraw()
	_mid.queue_redraw()
	_high.queue_redraw()


# --- where you have been, for whoever comes after you ----------------------------------------

func _trail_step() -> void:
	var p := player.position
	if _last != Vector2.INF and p.distance_squared_to(_last) < 144.0:
		return
	if _last != Vector2.INF and p.distance_squared_to(_last) > 250000.0:
		# put down somewhere else: the old trail leads nowhere near here
		_trail_base += _trail.size()
		_trail.clear()
	_trail.append(Vector3(p.x, p.y, player.lift))
	_last = p
	if _trail.size() > 700:
		_trail = _trail.slice(100)
		_trail_base += 100


## Not far enough driven yet for anyone to come after you along the way you came (parked since the start, or
## just put down somewhere): make up the road behind, as if the rickshaw had come along it, so they can.
func _seed_trail(back: float) -> void:
	if player.level != 0:
		return
	city.nearest(player.position, true, 0)
	var e := city.near_edge
	if e < 0 or city.deck.has(e):
		return
	var de := e * 2
	var s := city.near_along
	city.locate(de, s)
	if city.at_dir.dot(player.agent.dir) < 0.0:
		if city.e_oneway[e] == 1:
			return                        # nobody comes up a one-way the wrong way to tow you
		de += 1
		s = city.e_length[e] - s
	# walk back along the road, corner by corner, collecting points from the rickshaw backwards
	var pts := PackedVector2Array()
	var left := back
	for hop in 8:
		while s > 0.0 and left > 0.0:
			city.locate(de, s)
			pts.append(city.at_point + Vector2(city.at_dir.y, -city.at_dir.x) * city.e_width[de >> 1] * 0.22)
			s -= 12.0
			left -= 12.0
		if left <= 0.0:
			break
		var node := city.e_b[de >> 1] if de & 1 else city.e_a[de >> 1]
		var into := -1
		for out in city.roads_at(node):
			var oe := out >> 1
			if oe == de >> 1 or city.e_traffic[oe] == 0 or city.deck.has(oe):
				continue
			if city.e_oneway[oe] == 1 and out & 1 == 0:
				continue                  # its traffic runs away from here: nobody comes in along it
			into = out ^ 1
			break
		if into < 0:
			break
		de = into
		s = city.e_length[de >> 1]
	if pts.size() < 20:
		return
	pts.reverse()
	var made := PackedVector3Array()
	for p in pts:
		made.append(Vector3(p.x, p.y, 0.0))
	_trail = made + _trail
	_trail_base -= made.size()


## Following the trail from absolute point i: the point `ahead` further on, its height there, and the new i.
func _follow(v: Vehicle, i: int, ahead: int) -> Array:
	var n := _trail.size()
	if n == 0:
		return [player.position, player.lift, i]
	var k := clampi(i - _trail_base, 0, n - 1)
	for step in 40:
		if k + 1 >= n:
			break
		var here := Vector2(_trail[k].x, _trail[k].y)
		var nxt := Vector2(_trail[k + 1].x, _trail[k + 1].y)
		if v.position.distance_squared_to(here) < 900.0 or v.position.distance_squared_to(nxt) <= v.position.distance_squared_to(here):
			k += 1
		else:
			break
	var t := _trail[mini(k + ahead, n - 1)]
	return [Vector2(t.x, t.y), _trail[k].z, k + _trail_base]


## A point on the trail out of sight, `back` points behind the rickshaw: [where, which way, height, absolute index], or [].
func _behind(backs: Array[int]) -> Array:
	if _trail.size() < 90:
		_seed_trail(1100.0)
	var n := _trail.size()
	for back in backs:
		if n <= back + 4:
			continue
		var t := _trail[n - 1 - back]
		var t2 := _trail[n - 1 - back + 3]
		var at := Vector2(t.x, t.y)
		if view.grow(30.0).has_point(at):
			continue
		var dir := Vector2(t2.x, t2.y) - at
		if dir.length_squared() < 1.0:
			continue
		return [at, dir.normalized(), t.z, _trail_base + n - 1 - back]
	return []


# --- what is about: mamas at their posts, zones, no-parking kerbs ---------------------------

func _look_about() -> void:
	var me := player.position
	# mamas at the signals near you: some have one, some do not, decided once a ride
	for i in city.signals.size():
		if _sig_seen.has(i):
			continue
		var s: Array = city.signals[i]
		if Vector2(s[0], s[1]).distance_squared_to(me) > 1700.0 * 1700.0:
			continue
		_sig_seen[i] = true
		if randf() < post_odds and posts.size() < POSTS_MOST:
			_post_at_signal(i)
	# and every kilometre or so, one at a big chowk up ahead
	_driven += minf(player.linear_velocity.length() * 0.25, 120.0)
	if _driven >= CHOWK_GAP and posts.size() < POSTS_MOST and player.level == 0:
		if _post_ahead():
			_driven = randf_range(-2000.0, 2000.0)
	# no-parking kerbs: up ahead now and then, and outside some of the stalls
	_park_driven += minf(player.linear_velocity.length() * 0.25, 120.0)
	if _park_driven >= NO_PARK_GAP and no_park.size() < 6:
		if _no_park_ahead():
			_park_driven = randf_range(-2500.0, 2500.0)
	if stalls:
		for s in stalls.list:
			var id := s.get_instance_id()
			if _stall_seen.has(id):
				continue
			_stall_seen[id] = true
			if randf() < STALL_NO_PARK:
				var along := Vector2(-s.out.y, s.out.x)
				var kerb: Vector2 = s.pos + s.out * 6.0
				no_park.append([kerb - along * NO_PARK_HALF * 0.6, kerb + along * NO_PARK_HALF * 0.6, s.out])
	# forget what is far behind
	posts = posts.filter(func(p: Post) -> bool: return p.at.distance_squared_to(me) < 2200.0 * 2200.0)
	no_park = no_park.filter(func(np: Array) -> bool: return (np[0] as Vector2).distance_squared_to(me) < 2200.0 * 2200.0)
	_zone_tick -= 0.25
	if _zone_tick <= 0.0:
		_zone_tick = 1.0
		_find_zones()
	in_zone = []
	for k: Vector2i in zones:
		var z: Array = zones[k]
		if (z[0] as Vector2).distance_squared_to(me) < ZONE_R * ZONE_R and player.level == 0:
			in_zone = z
			break


## A mama at signal i: at the kerb by the first of its lights.
func _post_at_signal(i: int) -> void:
	var s: Array = city.signals[i]
	var a: Array = s[2][randi() % s[2].size()]
	var head := Vector2(a[4], a[5])
	city.nearest(head, true)
	if city.near_edge < 0 or city.deck.has(city.near_edge):
		return
	var e := city.near_edge
	city.locate(e * 2, city.near_along)
	var n := Vector2(-city.at_dir.y, city.at_dir.x)
	var out := n if (head - city.at_point).dot(n) >= 0.0 else -n
	var p := Post.new()
	p.at = city.at_point + out * (city.e_width[e] * 0.5 + 9.0)
	p.out = out
	p.along = city.at_dir
	p.sig = i
	posts.append(p)


## A mama at a big chowk up the road (or just at the roadside, checking papers, if there is no chowk).
func _post_ahead() -> bool:
	var pts := route
	var at := Vector2.ZERO
	var dir := Vector2.ZERO
	if pts.size() > 1:
		var walked := 0.0
		var best := Vector2.INF
		var best_dir := Vector2.ZERO
		for i in range(1, pts.size()):
			var d := pts[i - 1].distance_to(pts[i])
			walked += d
			if walked < 700.0:
				continue
			if walked > 1300.0:
				break
			city.nearest(pts[i], true)
			var e := city.near_edge
			if e < 0 or city.e_class[e] > 3 or city.deck.has(e):
				continue
			var node := city.e_a[e] if city.near_along < 40.0 else (city.e_b[e] if city.near_along > city.e_length[e] - 40.0 else -1)
			if node >= 0 and city.roads_at(node).size() >= 4:
				best = pts[i]
				best_dir = (pts[i] - pts[i - 1]).normalized()
				break
			if best == Vector2.INF and walked > 900.0:
				best = pts[i]
				best_dir = (pts[i] - pts[i - 1]).normalized()
		if best == Vector2.INF:
			return false
		at = best
		dir = best_dir
	else:
		dir = player.agent.dir
		at = player.position + dir * randf_range(800.0, 1100.0)
	city.nearest(at, true)
	if city.near_edge < 0 or city.deck.has(city.near_edge) or city.highway.has(city.near_edge):
		return false
	var e := city.near_edge
	city.locate(e * 2, city.near_along)
	var d := city.at_dir if city.at_dir.dot(dir) >= 0.0 else -city.at_dir
	var left := Vector2(d.y, -d.x)
	var p := Post.new()
	p.at = city.at_point + left * (city.e_width[e] * 0.5 + 9.0)
	if view.grow(40.0).has_point(p.at):
		return false
	p.out = left
	p.along = d
	posts.append(p)
	return true


## Yellow and black on the kerb, some way up the road on your side.
func _no_park_ahead() -> bool:
	var at := Vector2.ZERO
	var dir := player.agent.dir
	if route.size() > 1:
		var walked := 0.0
		for i in range(1, route.size()):
			walked += route[i - 1].distance_to(route[i])
			if walked > 900.0:
				at = route[i]
				dir = (route[i] - route[i - 1]).normalized()
				break
		if at == Vector2.ZERO:
			return false
	else:
		at = player.position + dir * 900.0
	if city.zone_at(at) in [City.Zone.WILD, City.Zone.VILLAGE]:
		return false
	city.nearest(at, true)
	var e := city.near_edge
	if e < 0 or city.deck.has(e) or city.highway.has(e) or city.e_length[e] < 200.0:
		return false
	var s := clampf(city.near_along, 60.0, city.e_length[e] - 60.0)
	city.locate(e * 2, s)
	var d := city.at_dir if city.at_dir.dot(dir) >= 0.0 else -city.at_dir
	var left := Vector2(d.y, -d.x)
	var kerb := city.at_point + left * (city.e_width[e] * 0.5 - 1.0)
	var half := minf(NO_PARK_HALF, minf(s, city.e_length[e] - s) - 10.0)
	no_park.append([kerb - d * half, kerb + d * half, left])
	return true


## No-horn zones: the hospitals and schools the map knows about near here.
func _find_zones() -> void:
	var me := player.position
	for k: Vector2i in zones.keys():
		if (zones[k][0] as Vector2).distance_squared_to(me) > 2500.0 * 2500.0:
			zones.erase(k)
	for sq: Streets.Square in streets.squares():
		for n: Array in sq.names:
			var kind: int = n[1]
			if kind != 2 and kind != 3:
				continue
			var at: Vector2 = n[0]
			var key := Vector2i(at)
			if zones.has(key) or _not_zone.has(key):
				continue
			var low := (n[2] as String).to_lower() + " " + str(n[3])
			var hit := false
			for w: String in (HOSPITAL if kind == 2 else SCHOOL):
				if w in low:
					hit = true
					break
			if hit:
				zones[key] = [at, n[2], n[3]]
			else:
				_not_zone[key] = true


# --- what you do -----------------------------------------------------------------------------

## Tests: a mama after you for `what`, from round the corner behind, or (if the trail is too short for that)
## just behind you where you can see him.
func test_chase(what: String) -> bool:
	if mama_state != Mama.NONE:
		return true
	if _from_behind(what):
		return true
	var d := player.agent.dir
	mama = traffic.add_steered(Agent.Kind.MAMA, player.position - d * 260.0, d, 120.0, player.lift)
	_m_i = _trail_base + maxi(0, _trail.size() - 22)
	_start(what, Mama.CHASE)
	return true


## Tests: a no-parking stretch right where the rickshaw is.
func no_parking_here() -> void:
	# over to the left kerb first, where anybody would stop
	city.nearest(player.position, true, 0)
	var e := city.near_edge
	var d := player.agent.dir
	if e >= 0:
		city.locate(e * 2, city.near_along)
		d = city.at_dir if city.at_dir.dot(d) >= 0.0 else -city.at_dir
		var kerb := city.at_point + Vector2(d.y, -d.x) * (city.e_width[e] * 0.5 - player.agent.half_wid - 2.0)
		player.place(kerb, d)
		_last = Vector2.INF
	var left := Vector2(d.y, -d.x)
	var at := player.position + left * (player.agent.half_wid + 1.0)
	no_park.append([at - d * NO_PARK_HALF * 0.5, at + d * NO_PARK_HALF * 0.5, left])


## The nearest no-horn zone's middle, or INF.
func nearest_zone() -> Vector2:
	var best := Vector2.INF
	for z: Array in zones.values():
		if best == Vector2.INF or (z[0] as Vector2).distance_squared_to(player.position) < best.distance_squared_to(player.position):
			best = z[0]
	return best


## Something the mama would not like. Whether anybody sees it is another matter.
func offence(what: String, at: Vector2) -> void:
	if not live:
		return
	if player.towed_by != null and what in ["red", "wrong"]:
		return                            # the towing van took you through it, not you
	var bad := what in ["kick", "spit", "hit"]
	match mama_state:
		Mama.MOUNTING, Mama.CHASE, Mama.WRITING:
			if bad or not what in charges:
				charges.append(what)
				fine_due += FINES[what]
				did.emit("charge", at, float(FINES[what]))
			return
		Mama.GAVE_UP, Mama.LEAVING:
			if is_instance_valid(mama) and (bad or mama.position.distance_to(at) < NOTICE):
				# he had only just let you go
				_start(what, Mama.CHASE)
			return
	var p := _watching(at)
	if p != null:
		_from_post(p, what)
		return
	if _roam_wait <= 0.0 and randf() < ROAMING.get(what, 0.0) and _from_behind(what):
		return
	did.emit("unseen_" + what, at, 0.0)


## A mama at his post near enough to have seen something at `at`.
func _watching(at: Vector2) -> Post:
	var best: Post = null
	var best_d := NOTICE * NOTICE
	for p in posts:
		if p.gone:
			continue
		var d := p.at.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = p
	return best


func _from_post(p: Post, what: String) -> void:
	p.gone = true
	p.saw = 1.4
	var face := p.along if p.along.dot(player.position - p.at) >= 0.0 else -p.along
	mama = traffic.add_steered(Agent.Kind.MAMA, p.at - p.out * 5.0, face, 0.0)
	# the nearest point of your trail to where he starts
	var best := INF
	_m_i = _trail_base + _trail.size() - 1
	for k in range(maxi(0, _trail.size() - 120), _trail.size()):
		var d := p.at.distance_squared_to(Vector2(_trail[k].x, _trail[k].y))
		if d < best:
			best = d
			_m_i = _trail_base + k
	_start(what, Mama.MOUNTING)


## One round the corner, behind you, out of sight.
func _from_behind(what: String) -> bool:
	if player.level != 0:
		return false
	var b := _behind([55, 65, 45, 75])
	if b.is_empty():
		return false
	mama = traffic.add_steered(Agent.Kind.MAMA, b[0], b[1], 140.0, b[2])
	_m_i = b[3]
	_roam_wait = ROAM_GAP
	_start(what, Mama.CHASE)
	return true


func _start(what: String, state: Mama) -> void:
	if mama_state == Mama.NONE or mama_state == Mama.LEAVING or mama_state == Mama.GAVE_UP:
		if mama_state == Mama.NONE:
			charges = [what]
			fine_due = FINES[what]
		elif not what in charges:
			charges.append(what)
			fine_due += FINES[what]
		chases += 1
	_chase_t = 0.0
	_unseen = 0.0
	_halts = 0
	catch_t = 0.0
	_whistle = 0.0
	_set_mama(state)
	Game.play("whistle", 1.0, -2.0)
	did.emit("seen", mama.position, float(fine_due))


## For the HUD: how much of the writing is left (1 … 0), and of the hook going on.
func writing_left() -> float:
	return clampf(1.0 - _mama_t / HOLD, 0.0, 1.0) if mama_state == Mama.WRITING else 0.0


func hook_left() -> float:
	return clampf(1.0 - tow_t / TOW_HOOK, 0.0, 1.0) if tow_state == Tow.HOOKING else 0.0


func _set_mama(s: Mama) -> void:
	mama_state = s
	_mama_t = 0.0


## You kicked him, spat on him or ran into him.
func mama_hit(how: String) -> void:
	if mama == null or not is_instance_valid(mama):
		return
	if how == "hit" and mama.toppled <= 0.0:
		mama.knock(130.0)
	offence(how, mama.position)


## The fake beacon: a mama who sees it wants a word; and if it stays on, one hears about it.
func _watch_beacon(delta: float) -> void:
	if not beacon:
		_beacon_t = 0.0
		_beacon_seen = false
		_beacon_rolled = false
		return
	_beacon_t += delta
	if _beacon_seen:
		return
	var p := _watching(player.position)
	if p != null:
		_beacon_seen = true
		offence("beacon", player.position)
	elif mama_state == Mama.CHASE or mama_state == Mama.WRITING:
		_beacon_seen = true
		offence("beacon", player.position)
	elif _beacon_t > 6.0 and not _beacon_rolled:
		_beacon_rolled = true
		offence("beacon", player.position)


## Down a one-way the wrong way: once it has been far enough to mean it, it counts (once a street).
func _watch_wrong_way(delta: float) -> void:
	var moved := player.linear_velocity.length() * delta
	wrong_now = false
	if player.level != 0 or player.speed < 40.0 or player.towed_by != null:
		_wrong_px = maxf(0.0, _wrong_px - moved)
		return
	city.nearest(player.position, true, 0)
	var e := city.near_edge
	if e < 0 or city.e_oneway[e] == 0 or city.near_dist > 0.0:
		_wrong_px = maxf(0.0, _wrong_px - moved * 0.5)
		return
	city.locate(e * 2, city.near_along)
	if city.at_dir.dot(player.agent.dir) > -0.5:
		_wrong_px = maxf(0.0, _wrong_px - moved * 0.5)
		return
	wrong_now = true
	_wrong_px += moved
	wrong_m += moved / 10.0
	if _wrong_px >= WRONG_AFTER and _clock - _wrong_edges.get(e, -99.0) > 20.0:
		_wrong_edges[e] = _clock
		var n := city.road_name(e)
		if n[0] != "" and wrong_m > 10.0:
			wrong_street = n[0]
		offence("wrong", player.position)


## Honked (main.gd): inside a no-horn zone that is a fine.
func honked() -> void:
	if not live or in_zone.is_empty() or _horn_wait > 0.0:
		return
	_horn_wait = 3.0
	horn_fines += 1
	horn_place = in_zone[1]
	fines_paid += HORN_FINE
	did.emit("horn_fine", in_zone[0], float(HORN_FINE))


# --- the mama on his bike --------------------------------------------------------------------

func _ride_mama(delta: float) -> void:
	var v := mama
	_mama_t += delta
	if v.toppled > 0.0 or v.knocked > 0.0:
		v.knocked -= delta
		v.toppled -= delta
		if v.knocked <= 0.0 and v.toppled <= 0.0:
			v.stand_up()
		catch_t = 0.0
		return
	var d := v.position.distance_to(player.position)
	match mama_state:
		Mama.MOUNTING:
			_steer(v, player.position, 0.0, delta, MAMA_PULL)
			if _mama_t > 0.7:
				_set_mama(Mama.CHASE)
		Mama.CHASE:
			_chase(v, d, delta)
		Mama.WRITING:
			v.speed = 0.0
			v.linear_velocity = v.linear_velocity.move_toward(Vector2.ZERO, 400.0 * delta)
			v.angular_velocity = 0.0
			player.held = maxf(player.held, 0.2)
			if _mama_t >= HOLD:
				_fine()
		Mama.GAVE_UP:
			_steer(v, v.position + v.agent.dir * 40.0, 0.0, delta, MAMA_PULL)
			if _mama_t > 1.6:
				_set_mama(Mama.LEAVING)
				_cruise_aim = Vector2.INF
		Mama.LEAVING:
			_cruise(v, 150.0, delta)
			if _mama_t > 14.0 or (_mama_t > 2.0 and not view.grow(80.0).has_point(v.position) and d > 500.0):
				traffic.remove_steered(v)
				mama = null
				mama_state = Mama.NONE


func _chase(v: Vehicle, d: float, delta: float) -> void:
	_chase_t += delta
	# the hand signal: he stops to think about it, the first time. After that he knows it means nothing.
	if v.halt > 0.0:
		if _halts == 0:
			v.halt -= delta
			_steer(v, v.position + v.agent.dir * 30.0, 0.0, delta, MAMA_PULL)
			if v.halt <= 0.0:
				_halts = 1
			return
		v.halt = 0.0
	var seen := view.grow(40.0).has_point(v.position)
	_unseen = 0.0 if seen else _unseen + delta
	if d > LOSE or (_unseen > LOSE_SIGHT and d > SIGHT_FAR) or _chase_t > CHASE_MAX:
		escapes += 1
		escape_street = _street(player.position)
		_set_mama(Mama.GAVE_UP)
		catch_t = 0.0
		did.emit("escaped", player.position, float(fine_due))
		return
	# a narrow lane slows him right down
	_road_t -= delta
	if _road_t <= 0.0:
		_road_t = 0.25
		city.nearest(v.position, false, v.level)
		var e := city.near_edge
		_top = (MAMA_LANE if e < 0 or city.e_class[e] >= 5 else MAMA_TOP) * (1.0 - 0.15 * wet) * traffic.drowse
	# close: alongside you, on the driver's right. Further off: the way you went.
	var aim := Vector2.ZERO
	var lift := player.lift
	if d < 170.0 and absf(player.lift - v.lift) < 18.0:
		var pd := player.agent.dir
		aim = player.position + Vector2(-pd.y, pd.x) * (player.agent.half_wid + v.agent.half_wid + 5.0) + pd * 4.0
	else:
		var f := _follow(v, _m_i, 4)
		aim = f[0]
		lift = f[1]
		_m_i = f[2]
	v.set_lift(lift)
	# round whatever is in his way, as everybody does, and the whistle moves some of it
	_clear(v, 170.0, 0.7)
	var want := _top
	if d > 70.0:
		var la := _lane(v, aim, _top, 25.0)
		aim = la[0]
		want = la[1]
	else:
		want = minf(want, player.linear_velocity.length() + (d - 24.0) * 2.4)
	_steer(v, aim, maxf(want, 0.0), delta, MAMA_PULL)
	if d < CATCH_REACH and absf(player.lift - v.lift) < 18.0:
		catch_t += delta
		if catch_t >= CATCH_TIME:
			_caught()
			return
	else:
		catch_t = maxf(0.0, catch_t - delta * 0.5)
	_whistle -= delta
	if _whistle <= 0.0:
		_whistle = randf_range(1.6, 2.6)
		Game.play("whistle", randf_range(0.95, 1.06), -6.0 - d / 70.0)


func _caught() -> void:
	caught += 1
	catch_t = 0.0
	_set_mama(Mama.WRITING)
	player.held = HOLD + 0.3
	did.emit("caught", mama.position, float(fine_due))


func _fine() -> void:
	fines_paid += fine_due
	last_charges = charges.duplicate()
	did.emit("fined", player.position, float(fine_due))
	fine_due = 0
	charges.clear()
	_set_mama(Mama.LEAVING)
	_cruise_aim = Vector2.INF


## Whistle or horn: whoever is ahead moves over, now and then.
func _clear(v: Vehicle, reach: float, odds: float) -> void:
	_make_way -= get_physics_process_delta_time()
	if _make_way <= 0.0:
		_make_way = 1.0
		traffic._clear_way(v.agent, reach, odds)


## The clearest of the five paths ahead of v towards aim: [the point to steer for, the speed it allows].
func _lane(v: Vehicle, aim: Vector2, top: float, spare: float) -> Array:
	traffic.look(v.agent, 30.0 + v.speed * 0.8, 0.75)
	var best := 2
	var best_score := -INF
	for k in 5:
		var s: float = minf(traffic._free[k], 120.0) - absf(Traffic.SHIFTS[k]) * 0.6
		if s > best_score:
			best_score = s
			best = k
	var n := Vector2(-v.agent.dir.y, v.agent.dir.x)
	return [aim + n * Traffic.SHIFTS[best] * 0.8, minf(top, Traffic._pace_for(traffic._free[best], traffic._lead[best], top) + spare)]


## Turn towards aim and go at `want`, picking up speed at `pull`.
func _steer(v: Vehicle, aim: Vector2, want: float, delta: float, pull: float) -> void:
	var turn := angle_difference(v.rotation, (aim - v.position).angle())
	var most := clampf(v.speed / maxf(v.agent.half_len * 1.25, 12.0), 0.6, 4.4)
	v.angular_velocity = clampf(turn * 7.0, -most, most)
	if absf(turn) > 0.9:
		want = minf(want, 70.0)
	v.speed = move_toward(v.speed, want, (pull if want > v.speed else 360.0) * delta)
	var fwd := Vector2.from_angle(v.rotation)
	var slide := v.linear_velocity - fwd * v.linear_velocity.dot(fwd)
	v.linear_velocity = fwd * v.speed + slide * maxf(0.0, 1.0 - 7.0 * delta)


## On along whatever road it is on, keeping left, at `top`.
func _cruise(v: Vehicle, top: float, delta: float) -> void:
	_road_t -= delta
	if _road_t <= 0.0 or _cruise_aim == Vector2.INF or v.position.distance_squared_to(_cruise_aim) < 900.0:
		_road_t = 0.3
		_cruise_aim = _road_ahead(v, 70.0)
	traffic.look(v.agent, 30.0 + v.speed * 0.8, 0.85)
	_steer(v, _cruise_aim, minf(top, Traffic._pace_for(traffic._free[2], traffic._lead[2], top)), delta, 120.0)


## A point `ahead` px up the road v is on, in the way it faces, on the left-hand side.
func _road_ahead(v: Vehicle, ahead: float) -> Vector2:
	city.nearest(v.position, true, v.level)
	var e := city.near_edge
	if e < 0:
		return v.position + v.agent.dir * ahead
	var de := e * 2
	var s := city.near_along
	city.locate(de, s)
	if city.at_dir.dot(v.agent.dir) < 0.0:
		de += 1
		s = city.e_length[e] - s
	city.locate(de, minf(s + ahead, city.e_length[e]))
	var d := city.at_dir
	return city.at_point + Vector2(d.y, -d.x) * city.e_width[e] * 0.22


# --- no parking, and the towing van ----------------------------------------------------------

func _in_no_park() -> bool:
	for np: Array in no_park:
		var q := Geometry2D.get_closest_point_to_segment(player.position, np[0], np[1])
		if q.distance_squared_to(player.position) < 30.0 * 30.0:
			return true
	return false


func _watch_parking(delta: float) -> void:
	_tow_wait -= delta
	if tow_state != Tow.NONE or player.level != 0 or seats.pushing:
		parked = 0.0
		return
	if absf(player.speed) > 14.0 or not _in_no_park():
		parked = maxf(0.0, parked - delta * 3.0)
		return
	parked += delta
	if parked >= TOW_WAIT and _tow_wait <= 0.0:
		call_tow()


## Somebody has phoned the towing people. They come up from behind.
func call_tow() -> bool:
	var b := _behind([34, 42, 50, 60, 26])
	if b.is_empty() or b[2] > 1.0:
		_tow_wait = 2.0
		return false
	tow = traffic.add_steered(Agent.Kind.TOW, b[0], b[1], 90.0)
	_t_i = b[3]
	_parked_at = player.position
	tow_state = Tow.COMING
	tow_t = 0.0
	parked = 0.0
	did.emit("tow_coming", player.position, 0.0)
	return true


func _drive_tow(delta: float) -> void:
	var v := tow
	tow_t += delta
	if v.knocked > 0.0:
		v.knocked -= delta
		if v.knocked <= 0.0:
			v.stand_up()
		return
	var pd := player.agent.dir
	var stop := player.position + pd * (player.agent.half_len + v.agent.half_len + 7.0)
	match tow_state:
		Tow.COMING:
			var rel := v.position - player.position
			var d := rel.length()
			if player.position.distance_to(_parked_at) > 120.0 and absf(player.speed) > 25.0:
				_tow_off(d < 450.0)           # drove off: a getaway if it was close by then
				return
			if d > 900.0 or tow_t > 30.0:
				_tow_off(false)
				return
			var aim := Vector2.ZERO
			if d > 230.0:
				var f := _follow(v, _t_i, 4)
				aim = f[0]
				_t_i = f[2]
			elif rel.dot(pd) < player.agent.half_len + v.agent.half_len + 4.0:
				# behind you, or alongside: out to your right first, then past, a little ahead of where it is
				var side_gap := player.agent.half_wid + v.agent.half_wid + 7.0
				aim = player.position + Vector2(-pd.y, pd.x) * side_gap + pd * (rel.dot(pd) + 55.0)
			else:
				aim = stop
			var to_stop := v.position.distance_to(stop)
			var want := clampf(to_stop * 1.3, 0.0, TOW_TOP) if d < 230.0 else TOW_TOP
			if d < 230.0 and rel.dot(pd) < player.agent.half_len + v.agent.half_len + 4.0:
				want = minf(want, 55.0)       # edging past
			_clear(v, 200.0, 0.85)
			if d > 230.0:
				var la := _lane(v, aim, TOW_TOP, 20.0)
				aim = la[0]
				want = la[1]
			if fmod(tow_t, 2.2) < delta:
				Game.other_horn("horn_bus", d, 0.85)
			_steer(v, aim, want, delta, 110.0)
			if to_stop < 14.0 and v.speed < 18.0 and rel.dot(pd) > 0.0:
				tow_state = Tow.HOOKING
				tow_t = 0.0
				_tow_from = player.position
				did.emit("tow_hook", v.position, 0.0)
		Tow.HOOKING:
			v.speed = 0.0
			v.linear_velocity = v.linear_velocity.move_toward(Vector2.ZERO, 300.0 * delta)
			v.angular_velocity = clampf(angle_difference(v.rotation, player.rotation) * 3.0, -1.0, 1.0)
			if player.position.distance_to(_tow_from) > 30.0 or absf(player.speed) > 30.0:
				_tow_off(true)
				return
			if tow_t >= TOW_HOOK:
				tow_state = Tow.DRAGGING
				tow_t = 0.0
				towed += 1
				towed_aboard = seats.aboard()
				player.tow(v)
				_cruise_aim = Vector2.INF
				did.emit("towed_up", v.position, float(towed_aboard))
		Tow.DRAGGING:
			_clear(v, 200.0, 0.85)
			_cruise(v, 75.0, delta)
			if tow_t >= TOW_DRAG and (player.position.distance_to(_tow_from) > TOW_AWAY or tow_t > 12.0):
				finish_tow()
		Tow.LEAVING:
			_cruise(v, TOW_TOP, delta)
			if tow_t > 14.0 or (tow_t > 2.0 and not view.grow(80.0).has_point(v.position) and v.position.distance_to(player.position) > 500.0):
				traffic.remove_steered(v)
				tow = null
				tow_state = Tow.NONE


## Drove off before it hooked on, or the van could not get to you: it goes.
## Let the rickshaw go, and that is the fine. Also when the ride ends while it is being dragged.
func finish_tow() -> void:
	if tow_state != Tow.DRAGGING:
		return
	player.tow(null)
	fines_paid += TOW_FINE
	did.emit("towed", player.position, float(TOW_FINE))
	tow_state = Tow.LEAVING
	tow_t = 0.0
	_cruise_aim = Vector2.INF


func _tow_off(dodged: bool) -> void:
	if dodged and tow_state in [Tow.COMING, Tow.HOOKING]:
		tow_dodged += 1
		did.emit("tow_dodged", player.position, 0.0)
	tow_state = Tow.LEAVING
	tow_t = 0.0
	_cruise_aim = Vector2.INF
	_tow_wait = 12.0


# --- puddles ---------------------------------------------------------------------------------

func _puddles(delta: float) -> void:
	if wet > 0.35 or test_puddles:
		_rain_left = 100.0
	else:
		_rain_left = maxf(0.0, _rain_left - delta)
	var wanted := live and _rain_left > 0.0
	_puddle_wait -= delta
	if wanted and _puddle_wait <= 0.0 and puddles.size() < PUDDLES_MOST and player.level == 0:
		_puddle_wait = 0.45
		_new_puddle()
	var me := player.position
	for i in range(puddles.size() - 1, -1, -1):
		var p: Array = puddles[i]
		p[5] += delta
		p[6] = minf(1.0, p[6] + delta / 3.0) if wanted or _rain_left > 0.0 else p[6] - delta / 15.0
		if p[6] <= 0.0 or (p[0] as Vector2).distance_squared_to(me) > 1500.0 * 1500.0:
			_in_puddle.erase(p[7])
			puddles.remove_at(i)
	if live and player.level == 0:
		_through_puddles()


## A new puddle on a road up ahead, mostly near the kerbs, where the water collects.
func _new_puddle() -> void:
	var at := player.position + player.agent.dir * randf_range(250.0, 800.0) + player.agent.dir.orthogonal() * randf_range(-220.0, 220.0)
	var way := Vector2.ZERO
	if route.size() > 1 and randf() < 0.5:
		# right in the way you are going: on the route, somewhere in the next few hundred metres
		var want := randf_range(300.0, 900.0)
		var walked := 0.0
		for i in range(1, route.size()):
			walked += route[i - 1].distance_to(route[i])
			if walked >= want:
				at = route[i]
				way = (route[i] - route[i - 1]).normalized()
				break
	city.nearest(at, true)
	var e := city.near_edge
	if e < 0 or city.deck.has(e):
		return
	var half := city.e_width[e] * 0.5
	var s := clampf(city.near_along, 10.0, city.e_length[e] - 10.0)
	city.locate(e * 2, s)
	var across := randf_range(-0.85, 0.85) * half if randf() < 0.3 else (1.0 if randf() < 0.5 else -1.0) * half * randf_range(0.5, 0.88)
	if way != Vector2.ZERO:
		# in the left-hand lane, where you will be driving
		across = half * randf_range(0.2, 0.55) * (-1.0 if city.at_dir.dot(way) >= 0.0 else 1.0)
	var where := city.at_point + Vector2(-city.at_dir.y, city.at_dir.x) * across
	if where.distance_to(player.position) < 140.0:
		return
	for q: Array in puddles:
		if (q[0] as Vector2).distance_squared_to(where) < 50.0 * 50.0:
			return
	_puddle_id += 1
	puddles.append([where, randf_range(10.0, 20.0), randf_range(6.0, 11.0), city.at_dir.angle() + randf_range(-0.2, 0.2), randf() < HOLE_ODDS, 0.0, 0.0, _puddle_id])


func _through_puddles() -> void:
	var me := player.position
	var v := absf(player.speed)
	for p: Array in puddles:
		if p[6] < 0.5:
			continue
		var rel := (me - (p[0] as Vector2)).rotated(-float(p[3]))
		var rx: float = p[1] + 5.0
		var ry: float = p[2] + 4.0
		var inside := (rel.x / rx) * (rel.x / rx) + (rel.y / ry) * (rel.y / ry) < 1.0
		if inside and not _in_puddle.has(p[7]):
			_in_puddle[p[7]] = true
			if v > PUDDLE_SPEED:
				_splash(p[0], v)
			if p[4] and v > 40.0:
				player._jolt(0.4 + v / 400.0, 0.84)       # a pothole under the water
		elif not inside:
			_in_puddle.erase(p[7])


func _splash(at: Vector2, v: float) -> void:
	var d := player.agent.dir
	var n := Vector2(-d.y, d.x)
	for k in 22:
		var side := 1.0 if k % 2 else -1.0
		_drops.append([at + n * side * 6.0, n * side * randf_range(60.0, 140.0) + d * randf_range(-10.0, 60.0) + Vector2.from_angle(randf() * TAU) * 15.0, randf_range(0.0, 0.15), randf()])
	Game.play("splash", randf_range(0.9, 1.15), -4.0)
	var hit := crowd.splash(at, SPLASH_REACH + v * 0.12)
	if hit > 0:
		splashed += hit
		splash_street = _street(at)
	did.emit("splash", at, float(hit))


# --- one-way marks ---------------------------------------------------------------------------

func _refresh_marks() -> void:
	_marks_at = view.get_center()
	_arrows.clear()
	_no_entry.clear()
	var r := view.grow(260.0)
	var seen := {}
	for cy in range(floori(r.position.y / City.CELL), floori(r.end.y / City.CELL) + 1):
		for cx in range(floori(r.position.x / City.CELL), floori(r.end.x / City.CELL) + 1):
			for e in city.edges_near(Vector2((cx + 0.5) * City.CELL, (cy + 0.5) * City.CELL)):
				if seen.has(e) or city.e_oneway[e] == 0 or city.deck.has(e) or city.e_traffic[e] == 0 or city.e_length[e] < 50.0:
					continue
				seen[e] = true
				var length := city.e_length[e]
				var size := clampf(city.e_width[e] * 0.28, 5.0, 9.0)
				var s := 30.0
				while s < length - 20.0:
					city.locate(e * 2, s)
					if r.has_point(city.at_point):
						_arrows.append([city.at_point, city.at_dir.angle(), size])
					s += 150.0
				# where somebody going the wrong way would come in: a red disc at the kerb
				city.locate(e * 2 + 1, 10.0)
				var d := city.at_dir
				var at := city.at_point + Vector2(d.y, -d.x) * (city.e_width[e] * 0.5 + 4.0)
				if r.has_point(at):
					_no_entry.append([at, d])


# --- drawing ---------------------------------------------------------------------------------

func _paint(c: Node2D, layer: int) -> void:
	if player == null:
		return
	var r := view.grow(60.0)
	var now := Time.get_ticks_msec() * 0.001
	match layer:
		0:
			for a: Array in _arrows:
				if r.has_point(a[0]):
					_paint_arrow(c, a[0], a[1], a[2])
			for np: Array in no_park:
				_paint_kerb(c, np, r)
			for z: Array in zones.values():
				var at: Vector2 = z[0]
				if r.grow(ZONE_R).has_point(at):
					c.draw_circle(at, ZONE_R, Color(0.45, 0.65, 1.0, 0.05))
					var dash := 28
					for k in dash:
						if k % 2 == 0:
							c.draw_arc(at, ZONE_R, k * TAU / dash, (k + 1) * TAU / dash, 4, Color(0.75, 0.85, 1.0, 0.35), 1.6)
			for p: Array in puddles:
				if r.has_point(p[0]):
					_paint_puddle(c, p, now)
		1:
			for p in posts:
				if not p.gone and r.has_point(p.at):
					_paint_post(c, p, now)
			if mama != null and is_instance_valid(mama) and mama_state == Mama.WRITING:
				# the fine book, out on the handlebars
				var t := Transform2D(mama.rotation, mama.position)
				c.draw_set_transform_matrix(t * Transform2D(0.3, Vector2(4.0, -7.0)))
				c.draw_rect(Rect2(-3.0, -2.2, 6.0, 4.4), Color("f4f1e6"))
				c.draw_rect(Rect2(-3.0, -2.2, 6.0, 4.4), Color("5a5048"), false, 0.5)
				for k in 3:
					c.draw_line(Vector2(-2.2, -1.2 + k * 1.2), Vector2(2.0, -1.2 + k * 1.2), Color("3a4a8a"), 0.4)
				c.draw_line(Vector2(1.0 + sin(now * 18.0), 1.0), Vector2(3.6, 3.6), Color("1a1a1a"), 0.6)
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
		2:
			for ne: Array in _no_entry:
				if r.has_point(ne[0]):
					_paint_no_entry(c, ne[0])
			if tow != null and is_instance_valid(tow):
				_paint_crane(c, now)
			for d: Array in _drops:
				var u: float = d[2] / 0.55
				var lift := sin(u * PI) * (6.0 + float(d[3]) * 6.0)
				c.draw_circle(d[0] + Vector2(0.0, -lift), 1.3 - u * 0.6, Color(0.78, 0.86, 0.96, 0.85 * (1.0 - u)))


## A white arrow painted on a one-way, pointing the way it goes.
func _paint_arrow(c: Node2D, at: Vector2, angle: float, size: float) -> void:
	c.draw_set_transform(at, angle, Vector2.ONE * size / 8.0)
	var col := Color(0.96, 0.96, 0.92, 0.55)
	c.draw_rect(Rect2(-9.0, -1.3, 10.0, 2.6), col)
	c.draw_colored_polygon(PackedVector2Array([Vector2(1.0, -4.2), Vector2(8.0, 0.0), Vector2(1.0, 4.2)]), col)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## A red disc with a white bar on a pole: no entry this way.
func _paint_no_entry(c: Node2D, at: Vector2) -> void:
	c.draw_line(at + Vector2(1.5, 2.0), at + Vector2(3.5, 8.0), Color(0.07, 0.05, 0.14, 0.35), 1.2)
	c.draw_circle(at + Vector2(1.6, 2.2), 4.6, Color(0.07, 0.05, 0.14, 0.3))
	c.draw_circle(at, 4.6, Color("f4f1ea"))
	c.draw_circle(at, 3.9, Color("d0281e"))
	c.draw_rect(Rect2(at - Vector2(2.6, 0.75), Vector2(5.2, 1.5)), Color("f4f1ea"))


## Yellow and black paint along a stretch of kerb.
func _paint_kerb(c: Node2D, np: Array, r: Rect2) -> void:
	var a: Vector2 = np[0]
	var b: Vector2 = np[1]
	if not r.grow(NO_PARK_HALF).has_point((a + b) * 0.5):
		return
	var out: Vector2 = np[2]
	var len := a.distance_to(b)
	var dir := (b - a) / maxf(len, 1.0)
	var k := 0
	var s := 0.0
	while s < len:
		var p0 := a + dir * s
		var p1 := a + dir * minf(s + 6.0, len)
		c.draw_line(p0 + out * 1.2, p1 + out * 1.2, Color("f2c21e") if k % 2 == 0 else Color("1c1b1e"), 2.4)
		s += 6.0
		k += 1


func _paint_puddle(c: Node2D, p: Array, now: float) -> void:
	var a: float = p[6]
	c.draw_set_transform(p[0], p[3], Vector2(p[1], p[2]))
	c.draw_circle(Vector2.ZERO, 1.0, Color(0.16, 0.20, 0.28, 0.55 * a))
	c.draw_circle(Vector2(-0.15, -0.1), 0.78, Color(0.30, 0.38, 0.50, 0.45 * a))
	c.draw_arc(Vector2(-0.2, -0.25), 0.55, -2.6, -1.4, 8, Color(0.85, 0.90, 1.0, 0.35 * a), 0.08)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
	if wet > 0.3:
		# rain landing in it
		for k in 2:
			var u := fmod(now * 1.3 + k * 0.5 + float(p[7]) * 0.37, 1.0)
			var spot: Vector2 = (p[0] as Vector2) + Vector2(cos(p[7] * 1.7 + k * 2.0), sin(p[7] * 2.3 + k)) * (p[2] as float) * 0.5
			c.draw_arc(spot, 1.0 + u * 4.0, 0.0, TAU, 12, Color(0.85, 0.92, 1.0, 0.4 * (1.0 - u) * a), 0.6)


## A mama at his post: his bike on its stand, and him beside it, watching.
func _paint_post(c: Node2D, p: Post, now: float) -> void:
	var bike := Art.mama(0)
	var s := bike.get_size() / Art.SS
	var bike_at := p.at + p.along * 9.0 + p.out * 2.0
	c.draw_set_transform(bike_at + Vector2(2.0, 2.6), p.along.angle(), Vector2.ONE)
	c.draw_texture_rect(Art.parked("#e8e8e4"), Rect2(-s * 0.5, s), false, Color(0.07, 0.05, 0.14, 0.4))
	c.draw_set_transform(bike_at, p.along.angle(), Vector2.ONE)
	c.draw_texture_rect(Art.parked("#e8e8e4"), Rect2(-s * 0.5, s), false)
	var man := Art.person(KHAKI, "", CAP, 2 if p.saw > 0.0 else 0)
	var ms := man.get_size() / Art.SS
	var face := (-p.out).angle() + sin(now * 0.7 + p.at.x) * 0.5
	c.draw_set_transform(p.at + Vector2(1.6, 2.0), face, Vector2.ONE)
	c.draw_texture_rect(man, Rect2(-ms * 0.5, ms), false, Color(0.07, 0.05, 0.14, 0.4))
	c.draw_set_transform(p.at, face, Vector2.ONE)
	c.draw_texture_rect(man, Rect2(-ms * 0.5, ms), false)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## The towing van's crane: down over the rickshaw while it hooks on, and the bar while it drags.
func _paint_crane(c: Node2D, now: float) -> void:
	var v := tow
	var t := Transform2D(v.rotation, v.position)
	var back := t * Vector2(-v.agent.half_len + 2.0, 0.0)
	if tow_state == Tow.HOOKING or tow_state == Tow.DRAGGING:
		var u := clampf(tow_t / TOW_HOOK, 0.0, 1.0) if tow_state == Tow.HOOKING else 1.0
		var hook := back.lerp(player.drawn_at() * Vector2(player.agent.half_len - 1.0, 0.0), u)
		c.draw_line(back, hook, Color("2a2a2e"), 2.6)
		c.draw_line(back, hook, Color("f2b61e"), 1.6)
		c.draw_circle(hook, 1.6, Color("3a3a3e"))
	# the amber light on its cab, going round
	var lamp := t * Vector2(v.agent.half_len - 9.0, 0.0)
	var on := fmod(now * 3.0, 1.0) < 0.5
	c.draw_circle(lamp, 7.0 if on else 4.5, Color(1.0, 0.7, 0.1, 0.18 if on else 0.08))
	c.draw_circle(lamp, 1.7, Color("ffb21e") if on else Color("a06a10"))


func _street(p: Vector2) -> String:
	city.nearest(p, false, 0)
	if city.near_edge >= 0:
		var n := city.road_name(city.near_edge)
		if n[0] != "":
			return n[0]
	var a := city.area_at(p)
	return a[0] if a[0] != "" else "the road"

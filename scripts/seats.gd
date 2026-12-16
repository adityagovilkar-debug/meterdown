class_name Seats
extends Node2D
## Who is in the rickshaw, and who has just left it the hard way. A rickshaw is built for three; this one
## takes six: three on the back bench, one on the edge of the driver's seat, and one hanging off each side.
## People wave for a ride at the kerb: stop beside them, or shout where you are going, and they pile in.
## Each pays at their stop. Crash, swerve hard or take a speed breaker flat out and some of them come out:
## they fly, land, sit up, and run back after you along the road you drove. main.gd decides what it costs.
## Some of them are characters (Quirks): an Aaji, college boys, a sleepy kaka, a groom, a tourist with a
## camera. Some bring luggage (Luggage): onions, chickens, a sofa.

signal said(agent: Agent, text: String, who: int)
signal got_in(r: Rider)
signal hurled(r: Rider, guess_m: float)        ## just left the rickshaw; guess_m: how far they will go
signal landed(r: Rider, metres: float)         ## first touch of the road after a flight
signal got_out(r: Rider, paid: int)            ## at their stop, or in a huff (paid 0)
signal lost(r: Rider)                          ## gave up running after you
signal rival_took(r: Rider)                    ## a rickshaw from another stand got there first
signal noted(at: Vector2, text: String, good: bool)   ## a passenger's quirk at work: "+4k views", "Aaji −₹5"

enum State { WAITING, BOARDING, SEATED, FLYING, DAZED, RUNNING, GONE }

const MOST := 6
## Where each seat is, in the rickshaw's own frame (x forwards, y to the right): the back bench, left,
## middle and right; the edge of the driver's seat; hanging off the left side and off the right.
const SPOT: Array[Vector2] = [Vector2(-5.0, -4.6), Vector2(-5.0, 0.0), Vector2(-5.0, 4.6), Vector2(4.5, 4.4), Vector2(-3.5, -10.8), Vector2(-3.5, 10.8)]
const FILL_ORDER: Array[int] = [1, 0, 2, 3, 4, 5]
## How hard a crash each seat takes before its passenger goes (the force from Player.crashed).
const HOLD: Array[float] = [100.0, 120.0, 100.0, 70.0, 48.0, 48.0]
## How hard a turn, as a share of what the tyres can hold, before they go over the side.
const SWAY: Array[float] = [1.3, 1.7, 1.3, 1.0, 0.72, 0.72]
## How big a bump (Player.jolted) before they are bounced out.
const BUMP: Array[float] = [0.9, 1.0, 0.9, 0.62, 0.42, 0.42]
## Brakes stamped on at speed: the chance a second of going on forwards, seat by seat. The back bench holds on;
## the one beside the driver and the two hanging off do not always.
const LURCH: Array[float] = [0.0, 0.0, 0.0, 0.25, 0.6, 0.6]
const LURCH_SPEED := 120.0        ## px/s (43 km/h): slower than this, a hard stop throws nobody
const LURCH_STOP := 130.0         ## px/s²: and it has to be at least this hard a stop
## Each passenger's colour: on their seat, their stop and the seat strip on screen.
const PINS: Array[Color] = [Color("ff6b8b"), Color("5ec8ff"), Color("b6e35a"), Color("c49bff"), Color("ffb347"), Color("4fe0c0")]
const SKIN := Color("a9734f")
const RUN := 66.0                 ## px/s they run after you at (24 km/h: they are in a hurry)
const STROLL := 26.0
const BOARD_SPEED := 42.0         ## px/s: slower than this (15 km/h) and people climb in
const DROP_SPEED := 95.0          ## px/s: slow to this (34 km/h) at their stop and they get off
const GRAVITY := 560.0
const WAVE_REACH := 80.0          ## stop this close to somebody waving and they come over
const SHOUT_REACH := 190.0        ## shout, and people this close come running
const GIVE_UP := 2600.0           ## px: fall this far behind and they stop running after you
const NEAR_STOP := 110.0          ## px from their stop that counts as there
const RIVAL_ODDS := 0.55          ## a waiting fare that a rival rickshaw goes for
const HAGGLE := 2.5               ## seconds a rival spends arguing the fare: stop beside them by then and it is yours
## The share of rivals that are app cabs, by neighbourhood (City.Zone order); the rest are rickshaws from another stand.
const CAB_ODDS: Array[float] = [0.3, 0.15, 0.35, 0.6, 0.6, 0.6, 0.6, 0.1, 0.15, 0.4, 0.4]
const LADIES: Array[String] = ["Tai", "Kaku", "Mavshi", "Vahini", "Aaji", "IT Tai", "Madam"]
## Who is next to whom, [to the left, to the right], by seat: where a sleeping kaka rolls to. -1: over the side.
const NEXT_TO: Array = [[4, 1], [0, 2], [1, 5], [-1, 5], [-1, 0], [2, -1]]
const AAJI_WALK := 30.0           ## px/s: Aaji does not run (11 km/h)
const SLEEP_HOLD := 50.0          ## a sleeping kaka is dead weight: this much more crash to shift him
const WAKE_REACH := 260.0         ## px: a horn this close wakes a kaka asleep in the road
const GROOM_PACE := 95.0          ## px/s (34 km/h): the pace the muhurat allows for, plus GROOM_SPARE
const GROOM_SPARE := 25.0
const HOP := 0.6                  ## seconds in the air over a speed breaker
## Up on two wheels: whoever is on the high side goes over it this often, a second, by seat
const HIGH_SIDE: Array[float] = [0.3, 0.15, 0.3, 0.45, 0.8, 0.8]


class Rider:
	extends Agent
	var state := State.WAITING
	var seat := -1
	var main := false                ## hired the whole ride
	var who := "Kaka"
	var looks: Array = []            ## four poses (Art.person)
	var pin := Color("ffc12b")
	var to := Vector2.INF            ## their stop; INF: wherever the ride ends
	var to_name := ""
	var fare := 0
	var temper := 0.0                ## 0 calm … 1 gets out without paying
	var flights := 0
	var h := 0.0                     ## height in the air
	var vz := 0.0
	var spin := 0.0
	var angle := 0.0
	var timer := 0.0
	var age := 0.0
	var launch := Vector2.ZERO
	var landed := false
	var leaving := false             ## jumped out at their stop: no running back
	var back := PackedVector2Array() ## the way they flew; they run back along it
	var trail_i := 0                 ## then along the road the rickshaw took (Seats._trail)
	var step := 0.0
	var told := false
	var rival: Vehicle = null
	var beat := false                ## got this fare from under a rival's nose
	var beat_cab := false            ## and the rival was an app cab
	var haggle := -1.0               ## a rival has pulled up and they are arguing the fare: seconds left
	var base := 0.0                  ## the height of what they stand on: the road, or a flyover deck
	var de := -1                     ## waiting: the road (directed edge) they wait beside,
	var along := 0.0                 ## and how far along it
	var fade := 1.0
	var spot := Vector2.ZERO         ## waiting: where they stand
	var quirk := 0                   ## Quirks.Kind: who they are, beyond where they are going
	var bag := 0                     ## Quirks.Bag
	var pal: Rider = null            ## college boys come in pairs
	var second := false              ## the second of a pair (no tag of his own)
	var cut := 0                     ## Aaji: rupees knocked off for your driving
	var asked := 0                   ## Aaji: the fare before she bargained
	var hype := 0.0                  ## college boys: 0 … 1, the thrills tip
	var views := 0.0                 ## tourist: the video so far
	var asleep := false              ## sleepy kaka
	var missed := false              ## and slept past his stop
	var nap := 0.0                   ## seconds until he drops off again
	var due := 0.0                   ## groom: seconds to the muhurat
	var late := false
	var bag_in := 0                  ## onions or chickens still in the sack or crate
	var bag_loose := 0               ## and out on the road
	var bag_lost := 0                ## squashed, run off; for a sofa, the knocks it has taken
	var spilled := false
	var greeted := false             ## the quirk has been set up (first time in)
	var extra := 0                   ## what of the last payment was a tip, shagun or blessing
	var note := ""                   ## and what it was for
	var slow := 0.0                  ## seconds the rickshaw has crawled (for the boys and the groom)
	var bored := 0.0                 ## tourist: seconds since anything happened
	var wild_wait := 0.0             ## Aaji: a pile-up counts once
	var pop_wait := 0.0
	var talk_wait := 0.0
	var roll_wait := 0.0
	var fast := 0.0                  ## Aaji: seconds the rickshaw has been going flat out


var city: City
var player: Player
var traffic: Traffic
var crowd: Crowd
var view := Rect2()
var people: Array[Rider] = []
var live := false                    ## main.gd: only while a ride is on
var shouting := false
var on_ride := false
var dest_name := ""                  ## where the rickshaw is going, for the shouting
var ahead := PackedVector2Array()    ## the way ahead, from main.gd (empty on a free ride)
var left := 0.0                      ## px of the ride still to go
var flaggers := true                 ## tests can turn the waving people off
var luggage: Luggage
var zone := 0                        ## the neighbourhood (City.Zone) and its name: who waves you down
var area := ""
var force_kind: Array = []           ## tests: new passengers are these sorts in turn (Quirks.Kind),
var force_bag: Array = []            ## and carry these (Quirks.Bag)
var _cast_i := 0
var hop := 0.0                       ## seconds left of everyone in the air over a speed breaker (tricks.gd)
var pushing := false                 ## out of CNG: everybody out and pushing (tricks.gd)
var _push_talk := 0.0

var _route := PackedVector2Array()   # the whole ride, from the start
var _route_at := PackedFloat32Array()
var _trail := PackedVector3Array()   # where the rickshaw has been, every 10 px: x, y and its height
var _trail_base := 0                 # the number of the first point still kept
var _vel: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _lat := 0.0
var _lat_slow := 0.0
var _driven := 0.0
var _gap := 1500.0
var _last := Vector2.INF
var _shout_wait := 0.0
var _call_wait := 0.0
var testing := false               ## main.gd's test runs: say when a rival sets off
var rival_odds := RIVAL_ODDS
var cab_odds := -1.0                ## tests: the share of rivals that are app cabs (-1: by neighbourhood)
var _quiet_until := 0.0             # a whole rickshaw-load screaming at once is a wall of words: one or two will do
var _clock := 0.0
var _swerve_wait := 0.0
var _low := Node2D.new()
var _high := Node2D.new()


func setup(c: City, p: Player, t: Traffic, w: Crowd, l: Luggage) -> void:
	city = c
	player = p
	traffic = t
	crowd = w
	luggage = l
	luggage.swept.connect(_on_swept)
	luggage.spilled.connect(_on_spilled)
	luggage.gathered.connect(_on_gathered)
	luggage.sofa_off.connect(_on_sofa_off)
	for k in 2:
		var layer: Node2D = [_low, _high][k]
		layer.z_as_relative = false
		layer.z_index = 8 if k == 0 else Streets.FLYOVER_Z + 2
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		layer.draw.connect(_paint.bind(layer, k == 1))
		add_child(layer)


## A new ride. route: the whole of it from the start (empty on a free ride); hired: somebody has
## hired the rickshaw for it, and sits in the middle of the back bench.
func start(route: PackedVector2Array, hired: bool, dest: String) -> void:
	clear()
	_trail = PackedVector3Array()
	_trail_base = 0
	_route = route
	_route_at = PackedFloat32Array()
	var run := 0.0
	for i in route.size():
		if i > 0:
			run += route[i].distance_to(route[i - 1])
		_route_at.append(run)
	on_ride = not route.is_empty()
	dest_name = dest
	_driven = 0.0
	_gap = randf_range(900.0, 1600.0)        # the first one soon
	_last = Vector2.INF
	_lat = 0.0
	_lat_slow = 0.0
	if hired:
		var r := _person()
		r.main = true
		r.to_name = dest
		r.pin = PINS[0]
		r.seat = 1
		r.state = State.SEATED
		people.append(r)
	player.load = aboard()


## Tests: n more passengers already aboard, each with somewhere to go.
func fill(n: int) -> void:
	for k in n:
		if free_seats() <= 0:
			return
		var r := _person()
		_cast(r)
		r.pin = _next_pin()
		_destination(r, player.position)
		_sit(r)
		people.append(r)
		_greet(r)


func clear() -> void:
	for r in people:
		r.pal = null                  # two college boys hold on to each other: let go, or neither is freed
	people.clear()
	luggage.clear()


# --- counting --------------------------------------------------------------------------------

func aboard() -> int:
	var n := 0
	for r in people:
		if r.state == State.SEATED:
			n += 1
	return n


## Seats nobody has a claim on: somebody running back after a fall still has theirs.
func free_seats() -> int:
	var n := 0
	for r in people:
		if r.state in [State.BOARDING, State.SEATED, State.FLYING, State.DAZED, State.RUNNING]:
			n += 1
	return MOST - n


func main_rider() -> Rider:
	for r in people:
		if r.main:
			return r
	return null


func main_aboard() -> bool:
	var r := main_rider()
	return r == null or r.state == State.SEATED


func seated() -> Array[Rider]:
	var out: Array[Rider] = []
	for r in people:
		if r.state == State.SEATED:
			out.append(r)
	return out


## Somebody is on their way back to the rickshaw, or climbing in: the driver should wait.
func someone_coming() -> bool:
	for r in people:
		if r.state in [State.BOARDING, State.RUNNING] or (r.state in [State.FLYING, State.DAZED] and not r.leaving):
			return true
	return false


## Somebody waving for a ride within reach of p.
func waver_near(p: Vector2, reach: float) -> bool:
	for r in people:
		if r.state == State.WAITING and r.pos.distance_to(p) < reach:
			return true
	return false


## Whoever is hanging off this side (1 right, -1 left), or null.
func hanger(side: float) -> Rider:
	for r in people:
		if r.state == State.SEATED and r.seat == (5 if side > 0.0 else 4):
			return r
	return null


## At the end of the ride, everyone still aboard pays: in full if they were going all the way,
## most of it if the ride ended before their stop. Returns [rupees, how many paid].
func settle() -> Array:
	var total := 0
	var n := 0
	for r in seated():
		if r.main:
			continue
		var share := 1.0 if r.to == Vector2.INF else 0.7
		var paid := _fare_now(r, share)
		total += paid
		n += 1
		got_out.emit(r, paid)
	return [total, n]


## What they hand over: the fare (less for flights, and for whatever luggage was lost), plus whatever their
## quirk adds. r.extra and r.note say what of it was a tip, and why.
func _fare_now(r: Rider, share: float) -> int:
	r.extra = 0
	r.note = ""
	if r.temper >= 1.0:
		return 0
	var base := r.fare * share * maxf(0.4, 1.0 - 0.15 * r.flights)
	var extra := 0
	var notes := PackedStringArray()
	match r.quirk:
		Quirks.Kind.AAJI:
			base = maxf(5.0, base - r.cut)
			if r.cut == 0 and r.flights == 0:
				extra = 10
				notes.append("Aaji's blessing +₹10")
			elif r.cut > 0:
				notes.append("Aaji docked ₹%d for your driving" % r.cut)
		Quirks.Kind.BOYS:
			extra = Quirks.boys_tip(r)
			if extra > 0:
				notes.append("Thrills tip +₹%d" % extra)
		Quirks.Kind.SLEEPER:
			if r.missed:
				base *= 0.5
				notes.append("Slept past his stop: half fare")
		Quirks.Kind.GROOM:
			if not r.late:
				extra = r.fare + 51
				notes.append("In time for the muhurat! Double, and ₹51 shagun")
			else:
				notes.append("Late for his own wedding")
		Quirks.Kind.TOURIST:
			extra = Quirks.tourist_tip(r)
			notes.append("%s views: +₹%d" % [Quirks.views_text(r.views), extra])
	var gone := r.bag_lost + r.bag_loose
	match r.bag:
		Quirks.Bag.ONIONS:
			if gone > 0:
				base -= 2.0 * gone
				notes.append("%d onions lost: −₹%d" % [gone, 2 * gone])
		Quirks.Bag.CHICKENS:
			if gone > 0:
				base -= 5.0 * gone
				notes.append("%d chickens lost: −₹%d" % [gone, 5 * gone])
			elif r.spilled:
				extra += 10
				notes.append("Every chicken back: +₹10")
		Quirks.Bag.SOFA:
			if r.bag_lost > 0:
				base -= 5.0 * r.bag_lost
				notes.append("Sofa knocked %d times: −₹%d" % [r.bag_lost, 5 * r.bag_lost])
	r.extra = extra
	r.note = "  ".join(notes)
	return int(snappedf(maxf(0.0, base), 5.0)) + extra


# --- every tick ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	_track(delta)
	var space := get_world_2d().direct_space_state
	for i in range(people.size() - 1, -1, -1):
		var r := people[i]
		r.age += delta
		match r.state:
			State.WAITING:
				_wait(r, delta)
			State.BOARDING:
				_board(r, delta)
			State.SEATED:
				_ride(r)
			State.FLYING:
				_fly(r, delta, space)
			State.DAZED:
				_daze(r, delta)
			State.RUNNING:
				_run(r, delta)
			State.GONE:
				r.fade -= delta * 0.6
				r.pos += r.dir * STROLL * delta
				r.step += delta * 6.0
				if r.fade <= 0.0:
					r.pal = null
					people.remove_at(i)
	hop = maxf(0.0, hop - delta)
	if live:
		if pushing:
			_push(delta)
		else:
			_hurls(delta)
		_quirks(delta)
		_new_flaggers()
		_shout(delta)
	# traffic slows for anybody sitting dazed in the road or running back down it
	for r in people:
		if (r.state == State.DAZED or r.state == State.RUNNING) and r.base < 2.5:
			traffic.extra.append(r)
	player.load = aboard()
	_low.queue_redraw()
	_high.queue_redraw()


func _track(delta: float) -> void:
	var p := player.position
	if _trail.is_empty() or Vector2(_trail[-1].x, _trail[-1].y).distance_to(p) >= 10.0:
		_trail.append(Vector3(p.x, p.y, player.lift))
		if _trail.size() > 900:
			_trail = _trail.slice(300)
			_trail_base += 300
	_vel.push_front(player.linear_velocity)
	_vel.pop_back()
	# how hard the rickshaw is being thrown about: the pull of the turn, and how suddenly it changed
	_lat = lerpf(_lat, player.angular_velocity * player.speed, 1.0 - exp(-14.0 * delta))
	_lat_slow = lerpf(_lat_slow, _lat, 1.0 - exp(-2.5 * delta))


## The rickshaw's speed a moment ago: after a crash, people carry on at the speed it was doing.
func _fastest() -> Vector2:
	var best := Vector2.ZERO
	for v in _vel:
		if v.length_squared() > best.length_squared():
			best = v
	return best


func _hurls(delta: float) -> void:
	if absf(player.speed) < 60.0:
		return
	var g := absf(_lat) / Player.GRIP_TURN + absf(_lat - _lat_slow) / (Player.GRIP_TURN * 2.8)
	# stamped on the brakes: the ones not really inside carry on forwards
	if -player.long_acc > LURCH_STOP and absf(player.speed) > LURCH_SPEED and not player.out_of_gas:
		for r in seated():
			if LURCH[r.seat] > 0.0 and randf() < LURCH[r.seat] * delta:
				_throw(r, _fastest(), 60.0 - player.long_acc * 0.3, 0.0)
	if g > 0.95 and _clock >= _swerve_wait:
		_swerve_wait = _clock + 1.6
		event("swerve")
	for r in seated():
		if r.quirk == Quirks.Kind.SLEEPER and r.seat < 4:
			# dead weight: he does not go over the side, he rolls onto whoever is next to him
			if r.asleep and g > 0.85 and _clock >= r.roll_wait:
				r.roll_wait = _clock + 1.3
				_roll(r, -signf(_lat))
			continue
		var s := SPOT[r.seat]
		# turning right throws people out to the left, and the other way round
		var outside := s.y * _lat < 0.0
		var need := SWAY[r.seat] + (0.0 if outside or s.y == 0.0 else 0.45)
		if g > need and randf() < (g - need) * 5.0 * delta:
			_throw(r, _fastest(), 70.0 + g * 60.0, -signf(_lat))
		elif player.on_two and not outside and randf() < HIGH_SIDE[r.seat] * delta:
			# up on two wheels: the high side goes up with it, and over
			_throw(r, _fastest(), 90.0, signf(s.y) if s.y != 0.0 else signf(_lat), true)
			event("tilt_fly")


## A handbrake U-turn: somebody always goes. Hangers first, then whoever is on the outside of the spin.
func fling_one() -> Rider:
	var best: Rider = null
	var best_score := -1.0
	for r in seated():
		if r.quirk == Quirks.Kind.SLEEPER and r.seat < 4:
			continue
		var score := (2.0 if r.seat >= 4 else 1.0) + randf()
		if SPOT[r.seat].y * player.angular_velocity < 0.0:
			score += 0.6
		if score > best_score:
			best_score = score
			best = r
	if best != null:
		var side := signf(SPOT[best.seat].y) if SPOT[best.seat].y != 0.0 else -signf(player.angular_velocity)
		_throw(best, _fastest() * 0.8 + Vector2.from_angle(player.rotation + PI * 0.5 * side) * 60.0, 90.0, side)
	return best


## A street dog running alongside has got hold of the dupatta (or the shirt-tail) of whoever hangs off
## that side (1 right, -1 left): off they come. Returns them, or null if nobody was there after all.
func dog_grab(side: float) -> Rider:
	var r := hanger(side)
	if r == null and side > 0.0:
		r = _in_seat(3)
	if r == null:
		return null
	var out := Vector2.from_angle(player.rotation + PI * 0.5 * side)
	_throw(r, _fastest() * 0.45 + out * 30.0, 50.0, side)
	return r


static func is_lady(r: Rider) -> bool:
	return r.who in LADIES


## Out of CNG, everybody out to push except Aaji and anyone asleep. Returns how many are pushing.
func pushers() -> int:
	var n := 0
	for r in seated():
		if _pushes(r):
			n += 1
	return n


func _pushes(r: Rider) -> bool:
	return not (r.quirk == Quirks.Kind.AAJI or (r.quirk == Quirks.Kind.SLEEPER and r.asleep))


func _push(delta: float) -> void:
	_push_talk -= delta
	for r in seated():
		if _pushes(r):
			r.step += absf(player.speed) * delta / 5.0
	if _push_talk <= 0.0 and absf(player.speed) > 5.0:
		_push_talk = randf_range(4.0, 7.0)
		var who := seated().filter(_pushes)
		if not who.is_empty():
			said.emit(who.pick_random(), Banter.pick("push"), 2)
		elif not seated().is_empty() and randf() < 0.5:
			said.emit(seated().pick_random(), Banter.pick("push_alone"), 2)


## A crash of this force (main.gd, from Player.crashed).
func knock(force: float) -> void:
	if not live or pushing:
		return
	if force > 50.0:
		event("crash")
	var v := _fastest()
	for r in seated():
		var hold := HOLD[r.seat] + (SLEEP_HOLD if r.quirk == Quirks.Kind.SLEEPER and r.seat < 4 else 0.0)
		if randf() < clampf((force - hold) / 80.0, 0.0, 0.92):
			_throw(r, v, force, 0.0)
		elif r.quirk == Quirks.Kind.SLEEPER and r.asleep and force > 45.0:
			_wake(r)
	luggage.knocked(force)


## A pothole or speed breaker taken too fast (main.gd, from Player.jolted).
func bounce(strength: float) -> void:
	if not live or pushing:
		return
	if strength > 0.7:
		event("bump")                  # a speed breaker flat out; potholes are just Pune
	for r in seated():
		if r.quirk == Quirks.Kind.SLEEPER and r.seat < 4:
			if r.asleep and strength > 0.6:
				_wake(r)
			continue
		if randf() < clampf((strength - BUMP[r.seat]) * 1.6, 0.0, 0.85):
			_throw(r, player.linear_velocity, 60.0 + strength * 80.0, 0.0, true)


## Out they go. side: 1 to the right, -1 to the left, 0 their own side of the rickshaw.
func _throw(r: Rider, vel: Vector2, force: float, side: float, up := false) -> void:
	var t := player.drawn_at()
	var s := SPOT[r.seat]
	r.pos = t * s
	if side == 0.0:
		side = signf(s.y) if s.y != 0.0 else (1.0 if randf() < 0.5 else -1.0)
	var out := t.basis_xform(Vector2(0.0, side)).normalized()
	r.vel = vel * randf_range(0.82, 1.0) + out * randf_range(35.0, 85.0) * (0.4 if up else 1.0) + Vector2.from_angle(randf() * TAU) * 12.0
	r.vz = clampf(80.0 + force * 0.75, 110.0, 250.0) * (1.25 if up else 1.0)
	r.h = 3.0
	r.spin = randf_range(7.0, 13.0) * (1.0 if randf() < 0.5 else -1.0)
	r.angle = player.rotation
	r.launch = r.pos
	r.back = PackedVector2Array([r.pos])
	r.trail_i = _trail_base + _trail.size() - 1
	r.base = player.lift
	r.landed = false
	r.seat = -1
	r.state = State.FLYING
	r.age = 0.0
	r.flights += 1
	if not r.main:
		# college boys and tourists love it; a groom only minds being late; Aaji minds very much
		r.temper = minf(1.0, r.temper + [0.22, 0.34, 0.0, 0.22, 0.08, 0.0][r.quirk])
	r.told = false
	hurled.emit(r, r.vel.length() * (2.0 * r.vz / GRAVITY) / 10.0)
	if _clock >= _quiet_until:
		_quiet_until = _clock + 0.6
		var what: String = ["fly", "fly", "boys_fly", "snore", "groom_fly", "tourist_fly"][r.quirk]
		said.emit(r, Banter.pick(what), 2)
	if r.bag == Quirks.Bag.ONIONS or r.bag == Quirks.Bag.CHICKENS:
		luggage.burst(r)
	Game.play("wail", randf_range(0.85, 1.25), -4.0)


func _fly(r: Rider, delta: float, space: PhysicsDirectSpaceState2D) -> void:
	r.vz -= GRAVITY * delta
	r.h = maxf(0.0, r.h + r.vz * delta)
	r.angle += r.spin * delta
	var step := r.vel * delta
	if step.length_squared() > 0.0001:
		# walls, and up on a flyover its parapets: they stop you dead
		var q := PhysicsRayQueryParameters2D.create(r.pos, r.pos + step, Streets.DECK_LAYER if r.base > 2.5 else Streets.SOLID_LAYER)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			r.pos += step
		else:
			var n: Vector2 = hit.normal
			r.pos = (hit.position as Vector2) + n * 2.5
			if r.vel.length() > 40.0:
				Game.play("land", 1.35, -7.0)
			r.vel = r.vel.bounce(n) * 0.25
			r.spin *= -0.6
	if r.back.is_empty() or r.pos.distance_squared_to(r.back[-1]) > 36.0:
		r.back.append(r.pos)
	r.dir = Vector2.from_angle(r.angle)
	if r.h > 0.0:
		return
	if not r.landed:
		r.landed = true
		Game.play("land", randf_range(0.85, 1.1), -3.0)
		var m := r.launch.distance_to(r.pos) / 10.0
		landed.emit(r, m)
		event("fly", m)
		if r.quirk == Quirks.Kind.TOURIST:
			r.views += 1500.0 * m           # the best shot of the trip
		elif r.quirk == Quirks.Kind.BOYS:
			r.hype = minf(1.0, r.hype + 0.15)
	if r.vz < -90.0:
		r.vz = -r.vz * 0.3          # a bounce
		r.vel *= 0.55
		r.spin *= 0.5
	else:
		r.vz = 0.0
		r.vel = r.vel.move_toward(Vector2.ZERO, 700.0 * delta)
		r.spin = move_toward(r.spin, 0.0, 30.0 * delta)
		if r.vel.length() < 4.0:
			r.state = State.DAZED
			r.timer = randf_range(0.9, 1.5)
			if randf() < 0.5 and _clock >= _quiet_until:
				_quiet_until = _clock + 0.8
				said.emit(r, Banter.pick("land"), 2)


func _daze(r: Rider, delta: float) -> void:
	r.timer -= delta
	if r.timer > 0.0:
		return
	if r.leaving:
		# got out at their stop the hard way: they pay, less, and go
		var paid := _fare_now(r, 0.6)
		_leave(r)
		got_out.emit(r, paid)
		said.emit(r, Banter.pick("paid" if paid > 0 else "huff"), 2)
	elif r.temper >= 1.0 and not r.main:
		_leave(r)
		got_out.emit(r, 0)
		said.emit(r, Banter.pick("huff"), 2)
	elif r.quirk == Quirks.Kind.SLEEPER and r.asleep and r.age < 30.0 and not (player.honking and player.position.distance_to(r.pos) < WAKE_REACH):
		# still asleep, in the road; a horn will do it, or in the end he wakes up anyway
		r.timer = 0.4
		if randf() < 0.12 and _clock >= _quiet_until:
			_quiet_until = _clock + 1.5
			said.emit(r, Banter.pick("sleeper_road"), 2)
	else:
		if r.quirk == Quirks.Kind.SLEEPER and r.asleep:
			r.asleep = false
			r.nap = 8.0
			said.emit(r, Banter.pick("sleeper_wake"), 2)
		r.state = State.RUNNING
		r.timer = 0.0
		r.angle = 0.0
		if (randf() < 0.6 or r.quirk == Quirks.Kind.AAJI) and _clock >= _quiet_until:
			_quiet_until = _clock + 0.8
			said.emit(r, Banter.pick("aaji_walk" if r.quirk == Quirks.Kind.AAJI else "run"), 2)


## Back along the way they flew, then along the road the rickshaw took, until they catch it.
func _run(r: Rider, delta: float) -> void:
	var me := player.position
	var gap := r.pos.distance_to(me)
	r.timer += delta
	if gap > GIVE_UP or r.timer > 75.0:
		_leave(r)
		r.fade = 0.5
		lost.emit(r)
		said.emit(r, Banter.pick("give_up"), 2)
		return
	var target := me
	var last := _trail_base + _trail.size() - 1
	if gap > 60.0:
		if not r.back.is_empty():
			target = r.back[-1]
			if r.pos.distance_to(target) < 5.0:
				r.back.remove_at(r.back.size() - 1)
		elif r.trail_i < last:
			var q := _trail[clampi(r.trail_i - _trail_base, 0, _trail.size() - 1)]
			target = Vector2(q.x, q.y)
			r.base = q.z
			if r.pos.distance_to(target) < 8.0:
				r.trail_i += 1
	else:
		r.base = player.lift
	var to := target - r.pos
	var d := to.length()
	var pace := AAJI_WALK if r.quirk == Quirks.Kind.AAJI else RUN
	if d > 0.01:
		r.dir = to / d
		r.pos += r.dir * minf(pace * delta, d)
	r.step += delta * (5.0 if r.quirk == Quirks.Kind.AAJI else 9.0)
	if gap < 16.0 and absf(player.speed) < BOARD_SPEED * 1.3:
		if _sit(r) and _clock >= _quiet_until:
			_quiet_until = _clock + 1.2
			said.emit(r, Banter.pick("back_in"), 2)


func _sit(r: Rider) -> bool:
	var taken := {}
	for o in people:
		if o.state == State.SEATED:
			taken[o.seat] = true
	for s in FILL_ORDER:
		if not taken.has(s):
			r.seat = s
			r.state = State.SEATED
			r.h = 0.0
			r.told = false
			r.back = PackedVector2Array()
			Game.play("ting", 1.4, -12.0)
			return true
	return false


func _leave(r: Rider) -> void:
	luggage.untie(r)
	if r.state == State.SEATED:
		var t := player.drawn_at()
		r.pos = t * Vector2(-4.0, -13.0)
		r.dir = t.basis_xform(Vector2(0.0, -1.0)).normalized()
	r.seat = -1
	r.state = State.GONE
	r.fade = 1.0


## Riding along: their stop?
func _ride(r: Rider) -> void:
	var t := player.drawn_at()
	r.pos = t * (_push_spot(r) if pushing and _pushes(r) else SPOT[r.seat])
	r.dir = Vector2.from_angle(player.rotation)
	r.base = player.lift
	if r.to == Vector2.INF or not live or player.level != 0:
		return
	var d := player.position.distance_to(r.to)
	if r.quirk == Quirks.Kind.SLEEPER and r.asleep:
		if d < NEAR_STOP and not r.told:
			r.told = true
			said.emit(r, Banter.pick("snore"), 2)
			noted.emit(r.pos, "Zzz… honk to wake him!", false)
		elif r.told and d > NEAR_STOP * 2.2 and not r.missed:
			r.missed = true                 # slept straight through it
			noted.emit(r.pos, "He slept past his stop", false)
		return
	if d < NEAR_STOP:
		if absf(player.speed) < DROP_SPEED:
			var paid := _fare_now(r, 1.0)
			_leave(r)
			got_out.emit(r, paid)
			said.emit(r, Banter.pick("paid" if paid > 0 else "huff"), 2)
		elif not r.told:
			r.told = true
			said.emit(r, Banter.pick("stop_here"), 2)
	elif r.told and d > NEAR_STOP * 2.2:
		# straight past their stop: they let themselves out
		r.leaving = true
		said.emit(r, Banter.pick("bail"), 2)
		_throw(r, player.linear_velocity * 0.75, 50.0, -1.0)


# --- people waving for a ride ----------------------------------------------------------------

func _wait(r: Rider, delta: float) -> void:
	r.step += delta
	if r.rival != null and not is_instance_valid(r.rival):
		r.rival = null                    # (a freed one says it is null, so the race just stops)
		r.haggle = -1.0
	if r.rival != null:
		if not is_instance_valid(r.rival) or r.rival.fare_at < 0.0 or r.rival.position.distance_to(r.pos) > 2600.0 \
				or (r.haggle >= 0.0 and r.rival.position.distance_to(r.pos) > 60.0):
			r.rival = null                # knocked out of the race (spat on, kicked), or gone past
			r.haggle = -1.0
		elif r.haggle < 0.0 and r.rival.position.distance_to(r.pos) < 36.0 and r.rival.speed < 30.0:
			# he got there first: now they argue the fare, and you still have a moment to steal it
			r.haggle = HAGGLE
			r.rival.halt = HAGGLE + 0.5
			said.emit(r, Banter.pick("cab_otp" if r.rival.cab else "haggle"), 0)
		elif r.haggle >= 0.0:
			r.haggle -= delta
			r.rival.halt = maxf(r.rival.halt, 0.3)
			if r.haggle < 0.0:
				# done: in they get
				r.rival.fare_at = -1.0
				r.rival.halt = 1.3
				r.state = State.GONE
				r.fade = 0.35
				r.dir = (r.rival.position - r.pos).normalized()
				if r.pal != null and r.pal.state == State.WAITING:
					r.pal.state = State.GONE        # his friend goes with him
					r.pal.fade = 0.35
					r.pal.dir = r.dir
				rival_took.emit(r)
				r.rival = null
				return
	var d := r.pos.distance_to(player.position)
	if live and d < WAVE_REACH and absf(player.speed) < BOARD_SPEED and player.level == 0:
		if r.pal != null and r.pal.state == State.WAITING and free_seats() < 2:
			if not r.told and not r.second:
				r.told = true
				said.emit(r, Banter.pick("boys_two"), 0)
			return
		if free_seats() > 0:
			r.state = State.BOARDING
			r.pin = _next_pin()
			if r.rival != null:
				r.beat = true
				r.beat_cab = r.rival.cab
				r.rival.fare_at = -1.0     # you got there first (or cut in while they argued)
				r.rival.halt = 0.0
				said.emit(r.rival.agent, Banter.pick("cab_beaten" if r.rival.cab else "me_rival_lost"), 0)
				r.rival = null
				r.haggle = -1.0
		elif not r.told:
			r.told = true
			said.emit(r, Banter.pick("full"), 0)
		return
	if d > 1700.0 and r.age > 4.0:
		r.pal = null
		people.erase(r)
		return
	if d < 600.0 and randf() < delta * 0.3:
		said.emit(r, Banter.pick("wave"), 0)


func _board(r: Rider, delta: float) -> void:
	var me := player.position
	var to := me - r.pos
	var d := to.length()
	if d > 340.0:
		r.state = State.WAITING          # you drove off; they wait where they are
		r.de = -1
		return
	if d > 0.01:
		r.dir = to / d
		r.pos += r.dir * minf(RUN * 0.8 * delta, d)
	r.step += delta * 8.0
	if d < 15.0 and absf(player.speed) < BOARD_SPEED * 1.3 and _sit(r):
		_greet(r)
		got_in.emit(r)


func _new_flaggers() -> void:
	if not flaggers:
		return
	var p := player.position
	if _last != Vector2.INF:
		_driven += minf(p.distance_to(_last), 60.0)
	_last = p
	if _driven < _gap:
		return
	var waiting := 0
	for r in people:
		if r.state == State.WAITING:
			waiting += 1
	if waiting >= 2 or free_seats() <= 0:
		return
	if _put_flagger():
		_driven = 0.0
		_gap = randf_range(2400.0, 4800.0)


## Somebody at the kerb up ahead, on your side of the road, waving.
func _put_flagger() -> bool:
	var at := Vector2.ZERO
	var dir := Vector2.ZERO
	if ahead.size() > 1:
		if on_ride and left < 9000.0:
			return false                  # nobody new in the last kilometre
		var got := _along(ahead, randf_range(850.0, 1150.0))
		if got.is_empty():
			return false
		at = got[0]
		dir = got[1]
	else:
		dir = player.agent.dir.rotated(randf_range(-0.7, 0.7))
		at = player.position + dir * randf_range(800.0, 1100.0)
	city.nearest(at, true)
	if city.near_edge < 0:
		return false
	var e := city.near_edge
	if city.deck.has(e) or city.highway.has(e) or city.e_length[e] < 80.0:
		return false
	if city.deck_at(at, 0.0) and city.deck_h > 0.05:
		return false                      # not under a flyover: you might be on top of it
	var s := clampf(city.near_along, 25.0, city.e_length[e] - 25.0)
	var de := e * 2
	city.locate(de, s)
	if city.at_dir.dot(dir) < 0.0:
		de += 1
		s = city.e_length[e] - s
		city.locate(de, s)
	var n := Vector2(-city.at_dir.y, city.at_dir.x)
	var kerb := city.at_point - n * (city.e_width[e] * 0.5 + 5.0)       # traffic keeps left
	if view.grow(30.0).has_point(kerb):
		return false
	var r := _person()
	_cast(r)
	r.pos = kerb
	r.spot = kerb
	r.dir = n
	r.de = de
	r.along = s
	_destination(r, kerb)
	people.append(r)
	if r.quirk == Quirks.Kind.BOYS:
		# never one college boy on his own
		var b := _person()
		_cast(b, Quirks.Kind.BOYS)
		while b.who == r.who:
			b.who = Quirks.BOYS_NAMES.pick_random()
		b.pos = kerb + n.orthogonal() * 7.0
		b.spot = b.pos
		b.dir = n
		b.de = de
		b.along = s
		b.to = r.to
		b.to_name = r.to_name
		b.fare = r.fare
		b.pal = r
		b.second = true
		r.pal = b
		people.append(b)
	if randf() < rival_odds and s > 240.0:
		var cab := randf() < (cab_odds if cab_odds >= 0.0 else CAB_ODDS[zone])
		# on a ride it comes up from behind you, along your route; otherwise it is already up there
		if ahead.size() > 1:
			r.rival = _rival_behind(de, s, cab)
		var behind := r.rival != null
		if r.rival == null:
			r.rival = traffic.spawn_rival(de, s - randf_range(220.0, 380.0), de, s, 1.15, cab)
		if testing and r.rival:
			print("[teen chaki] a %s sets off for %s, %s" % ["SurgeCab" if cab else "rival", r.who, "behind you" if behind else "up ahead"])
	return true


## A rival on the road you just drove, 50 to 85 m back and out of sight, racing you to fare_s along fare_de.
func _rival_behind(fare_de: int, fare_s: float, cab := false) -> Vehicle:
	var n := _trail.size()
	for back: int in [70, 60, 85, 50]:
		if n <= back + 6:
			continue
		var t := _trail[n - 1 - back]
		var t2 := _trail[n - 1 - back + 5]
		if t.z > 1.0:
			continue                      # up on a flyover
		var a := Vector2(t.x, t.y)
		city.nearest(a, true)
		if city.near_edge < 0 or city.near_dist > 40.0 or city.deck.has(city.near_edge):
			continue
		var e := city.near_edge
		var de := e * 2
		var s := city.near_along
		city.locate(de, s)
		if city.at_dir.dot(Vector2(t2.x, t2.y) - a) < 0.0:
			if city.e_oneway[e] == 1:
				continue
			de += 1
			s = city.e_length[e] - s
		var v := traffic.spawn_rival(de, s, fare_de, fare_s, 1.3, cab)
		if v:
			return v
	return null


## [point, direction] `dist` px along path, or [] if it is shorter than that.
func _along(path: PackedVector2Array, dist: float) -> Array:
	var walked := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var d := a.distance_to(b)
		if walked + d >= dist and d > 0.01:
			return [a.lerp(b, (dist - walked) / d), (b - a) / d]
		walked += d
	return []


## Where somebody wants to go, and what they will pay for it: shared-rickshaw rates.
func _destination(r: Rider, from: Vector2) -> void:
	var trip := randf_range(7000.0, 26000.0)
	if on_ride and _route.size() > 1:
		var i := _closest(from)
		var end := _route_at[_route_at.size() - 1]
		var want := _route_at[i] + trip
		if want > end - 2500.0:
			r.to = Vector2.INF            # going all the way
			r.to_name = dest_name
			trip = maxf(end - _route_at[i], 3000.0)
		else:
			r.to = _route_point(want)
			r.to_name = city.area_at(r.to)[0]
	else:
		var p := (from + Vector2.from_angle(randf() * TAU) * trip * 0.7).clamp(Vector2(600, 600), city.size - Vector2(600, 600))
		city.nearest(p, true)
		if city.near_edge >= 0:
			city.locate(city.near_edge * 2, city.near_along)
			p = city.at_point
		r.to = p
		r.to_name = city.area_at(p)[0]
		trip = from.distance_to(p) * 1.3
	if r.to_name == "":
		r.to_name = "पुढे"
	r.fare = int(snappedf(15.0 + 12.0 * trip / 10000.0, 5.0)) + Quirks.BAG_FEE[r.bag]


func _closest(p: Vector2) -> int:
	var best := 0
	var best_d := INF
	for i in range(0, _route.size(), 2):
		var d := _route[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


func _route_point(dist: float) -> Vector2:
	var i := _route_at.bsearch(dist)
	if i <= 0:
		return _route[0]
	if i >= _route.size():
		return _route[_route.size() - 1]
	var a := _route_at[i - 1]
	var b := _route_at[i]
	return _route[i - 1].lerp(_route[i], (dist - a) / maxf(b - a, 0.01))


## A passer-by, dressed for the neighbourhood (Crowd).
func _person() -> Rider:
	var w := Crowd.Walker.new()
	crowd._dress(w)
	var r := Rider.new()
	r.kind = Agent.Kind.PERSON
	r.half_len = 2.6
	r.half_wid = 4.0
	r.looks = w.looks
	r.who = w.who
	return r


func _next_pin() -> Color:
	var used := {}
	for r in people:
		if r.state != State.WAITING and r.state != State.GONE:
			used[r.pin.to_html()] = true
	for c in PINS:
		if not used.has(c.to_html()):
			return c
	return PINS[randi() % PINS.size()]


# --- shouting for passengers -----------------------------------------------------------------

func _shout(delta: float) -> void:
	_call_wait -= delta
	_shout_wait -= delta
	if not shouting or player.level != 0 or absf(player.speed) > BOARD_SPEED:
		_shout_wait = maxf(_shout_wait, 1.0)     # it takes a moment for anybody to take notice
		return
	if _call_wait <= 0.0:
		_call_wait = 1.9
		said.emit(player.agent, Banter.pick("me_shout").replace("%s", dest_name), 1)
	if _shout_wait > 0.0 or free_seats() <= 0:
		return
	_shout_wait = randf_range(1.1, 2.2)
	var near: Array = []
	for w in crowd.walkers:
		if w.kind != Agent.Kind.PERSON or w.mode == Crowd.Mode.LEAP:
			continue
		if w.pos.distance_to(player.position) < SHOUT_REACH:
			near.append(w)
	if near.is_empty():
		return
	var best: Crowd.Walker = near.pick_random()
	if randf() < 0.4:
		said.emit(best, Banter.pick("no_thanks"), 0)   # a Punekar has opinions about shared rickshaws
		return
	crowd.take(best)
	var r := Rider.new()
	r.kind = Agent.Kind.PERSON
	r.half_len = 2.6
	r.half_wid = 4.0
	r.looks = best.looks
	r.who = best.who if best.who != "" else "Kaka"
	r.pos = best.pos
	r.dir = best.dir
	r.state = State.BOARDING
	_cast(r)
	r.pin = _next_pin()
	_destination(r, r.pos)
	people.append(r)
	said.emit(r, Banter.pick("coming"), 0)


# --- who they are -----------------------------------------------------------------------------

## Decide who somebody is, and dress them for it (a plain passenger keeps their own clothes).
func _cast(r: Rider, kind := -1) -> void:
	var turn := _cast_i
	if kind < 0:
		_cast_i += 1
		if not force_kind.is_empty():
			kind = force_kind[turn % force_kind.size()]
		elif not force_bag.is_empty():
			kind = Quirks.Kind.PLAIN
		else:
			kind = Quirks.pick(zone, area)
	r.quirk = kind
	if kind != Quirks.Kind.PLAIN:
		Quirks.dress(r, kind)
		return
	r.bag = force_bag[turn % force_bag.size()] if not force_bag.is_empty() else Quirks.pick_bag(_sofa_claimed())
	if r.bag != Quirks.Bag.NONE:
		r.who = Quirks.bag_name(r.bag)


func _sofa_claimed() -> bool:
	for o in people:
		if o.bag == Quirks.Bag.SOFA and o.state != State.GONE:
			return true
	return false


## First time in: the quirk starts working.
func _greet(r: Rider) -> void:
	if r.greeted:
		return
	r.greeted = true
	if r.bag == Quirks.Bag.SOFA and luggage.has_sofa():
		r.bag = Quirks.Bag.ONIONS           # one sofa on the roof is plenty
		r.fare -= Quirks.BAG_FEE[Quirks.Bag.SOFA] - Quirks.BAG_FEE[Quirks.Bag.ONIONS]
	if r.bag != Quirks.Bag.NONE:
		luggage.tie_on(r)
	var line := ""
	match r.quirk:
		Quirks.Kind.AAJI:
			r.asked = r.fare
			r.fare = maxi(10, int(snappedf(r.fare * 0.7, 5.0)))
			line = Banter.pick("aaji_haggle").replace("%a", str(r.asked)).replace("%b", str(r.fare))
			noted.emit(r.pos, "Aaji bargained: ₹%d%s₹%d" % [r.asked, Game.TO, r.fare], false)
		Quirks.Kind.BOYS:
			if not r.second:
				line = Banter.pick("boys_fast")
		Quirks.Kind.SLEEPER:
			r.nap = 2.5
			line = Banter.pick("sleeper_settle")
		Quirks.Kind.GROOM:
			r.due = _way_to(r) / GROOM_PACE + GROOM_SPARE
			line = Banter.pick("groom_board")
			noted.emit(r.pos, "Muhurat in %s!" % Hud.clock(r.due).get_slice(".", 0), true)
		Quirks.Kind.TOURIST:
			line = Banter.pick("tourist_board")
	if line == "" and r.bag != Quirks.Bag.NONE:
		line = Banter.pick(["", "onions_board", "chickens_board", "sofa_board"][r.bag])
	if line != "":
		said.emit(r, line, 2)


## How far the rickshaw has to go to somebody's stop, along the ride if there is one.
func _way_to(r: Rider) -> float:
	if on_ride and _route.size() > 1:
		var i := _closest(player.position)
		var end := _route_at[_route_at.size() - 1]
		if r.to == Vector2.INF:
			return maxf(end - _route_at[i], 600.0)
		return maxf(_route_at[_closest(r.to)] - _route_at[i], 600.0)
	return player.position.distance_to(r.to) * 1.35 if r.to != Vector2.INF else 6000.0


## Every tick: the groom's clock, the boys' patience, the kaka's nap, the tourist's boredom.
func _quirks(delta: float) -> void:
	var kmh := absf(player.speed) * 0.36
	var waiting := someone_coming()
	for r in people:
		if r.quirk == Quirks.Kind.GROOM and r.greeted and not r.late and r.state in [State.SEATED, State.FLYING, State.DAZED, State.RUNNING]:
			r.due -= delta
			if r.due <= 0.0:
				r.late = true
				said.emit(r, Banter.pick("groom_late"), 2)
				noted.emit(r.pos, "The muhurat has gone!", false)
		if r.state != State.SEATED:
			continue
		r.talk_wait -= delta
		r.slow = r.slow + delta if kmh < 15.0 else 0.0
		match r.quirk:
			Quirks.Kind.BOYS:
				if kmh > 50.0:
					r.hype = minf(1.0, r.hype + 0.012 * delta)
				elif kmh < 15.0 and not waiting:
					r.hype = maxf(0.0, r.hype - 0.012 * delta)
				if r.slow > 7.0 and not waiting and r.talk_wait <= 0.0 and not r.second:
					r.talk_wait = randf_range(6.0, 10.0)
					said.emit(r, Banter.pick("boys_fast"), 2)
			Quirks.Kind.GROOM:
				if r.slow > 4.0 and r.talk_wait <= 0.0 and not r.late:
					r.talk_wait = randf_range(5.0, 8.0)
					said.emit(r, Banter.pick("groom_rush"), 2)
			Quirks.Kind.SLEEPER:
				if r.asleep:
					if player.honking:
						_wake(r)
					elif randf() < delta * 0.07:
						said.emit(r, Banter.pick("snore"), 2)
				else:
					r.nap -= delta
					if r.nap <= 0.0 and not (r.to != Vector2.INF and player.position.distance_to(r.to) < NEAR_STOP * 2.0):
						r.asleep = true
			Quirks.Kind.TOURIST:
				r.bored += delta
				if r.bored > 25.0 and r.talk_wait <= 0.0:
					r.bored = 0.0
					r.talk_wait = 8.0
					said.emit(r, Banter.pick("tourist_bored"), 2)
			Quirks.Kind.AAJI:
				# flat out is wild driving too
				r.fast = r.fast + delta if kmh > 65.0 else 0.0
				if r.fast > 3.0:
					r.fast = 0.0
					_dock(r)


## Something happened that some passengers care about. main.gd reports near misses, spits, kicks and
## slaps; crashes, bumps, swerves, flights and the sofa are reported here. amount: metres, for a flight.
func event(what: String, amount := 1.0) -> void:
	if not live:
		return
	for r in people:
		if r.state != State.SEATED or r.main:
			continue
		match r.quirk:
			Quirks.Kind.TOURIST:
				var v: float = Quirks.VIEWS.get(what, 0.0) * amount * randf_range(0.7, 1.4)
				if v <= 0.0:
					continue
				r.views += v
				r.bored = 0.0
				if v >= 1800.0 and _clock >= r.pop_wait:
					r.pop_wait = _clock + 1.2
					noted.emit(r.pos, "+%s views" % Quirks.views_text(v), true)
				if r.talk_wait <= 0.0 and randf() < 0.35:
					r.talk_wait = randf_range(4.0, 7.0)
					said.emit(r, Banter.pick("tourist_wow"), 2)
			Quirks.Kind.BOYS:
				var t: float = Quirks.THRILL.get(what, 0.0) * amount
				if t <= 0.0:
					continue
				r.hype = minf(1.0, r.hype + t)
				if r.talk_wait <= 0.0 and randf() < 0.3 and not r.second:
					r.talk_wait = randf_range(4.0, 7.0)
					said.emit(r, Banter.pick("boys_hype"), 2)
			Quirks.Kind.AAJI:
				if what in Quirks.WILD:
					_dock(r)


## Aaji takes ₹5 off for that. Not below ₹5, and a pile-up counts once.
func _dock(r: Rider) -> void:
	if _clock < r.wild_wait or r.fare - r.cut <= 5:
		return
	r.wild_wait = _clock + 2.5
	r.cut += 5
	if _clock >= r.pop_wait:
		r.pop_wait = _clock + 1.0
		noted.emit(r.pos, "Aaji: −₹5", false)
	if r.talk_wait <= 0.0:
		r.talk_wait = randf_range(3.5, 6.0)
		said.emit(r, Banter.pick("aaji_wild"), 2)


func _in_seat(n: int) -> Rider:
	for o in people:
		if o.state == State.SEATED and o.seat == n:
			return o
	return null


## A sleeping kaka in a hard turn rolls one place toward the outside of it (side: -1 left, 1 right).
func _roll(r: Rider, side: float) -> void:
	var n: int = NEXT_TO[r.seat][0 if side < 0.0 else 1]
	if n < 0:
		return
	var o := _in_seat(n)
	if o == null:
		r.seat = n                         # into the gap; and next time, perhaps, over the side
		return
	if n >= 4:
		# the one hanging off that side is shoved clean off, and he takes the place
		said.emit(o, Banter.pick("squashed"), 2)
		_throw(o, player.linear_velocity, 90.0, side)
		r.seat = n
		noted.emit(o.pos, "Rolled off by a sleeping kaka!", false)
	elif _clock >= _quiet_until:
		_quiet_until = _clock + 1.0
		o.temper = minf(1.0, o.temper + 0.05)
		said.emit(o, Banter.pick("squashed"), 2)


func _wake(r: Rider) -> void:
	r.asleep = false
	r.nap = 7.0
	if r.missed and r.state == State.SEATED:
		# miles past his stop: out he gets, right here, paying half
		said.emit(r, Banter.pick("sleeper_missed"), 2)
		if absf(player.speed) < DROP_SPEED:
			var paid := _fare_now(r, 1.0)
			_leave(r)
			got_out.emit(r, paid)
		else:
			r.leaving = true
			_throw(r, player.linear_velocity * 0.75, 50.0, -1.0)
	elif r.state == State.SEATED:
		said.emit(r, Banter.pick("sleeper_wake"), 2)


## Tests: a sleeping kaka who needs a horn, at his stop or asleep in the road nearby.
func sleeper_needs_honk() -> bool:
	for r in people:
		if r.quirk != Quirks.Kind.SLEEPER or not r.asleep:
			continue
		if r.state == State.SEATED and r.to != Vector2.INF and player.position.distance_to(r.to) < NEAR_STOP * 1.2:
			return true
		if r.state == State.DAZED and player.position.distance_to(r.pos) < WAKE_REACH * 0.9:
			return true
	return false


func _on_swept(v: Vehicle) -> void:
	event("sofa")
	var o: Variant = luggage.sofa
	if o != null and o.state == State.SEATED and _clock >= _quiet_until:
		_quiet_until = _clock + 1.0
		said.emit(o, Banter.pick("sofa_hit"), 2)
	if randf() < 0.4:
		said.emit(v.agent, Banter.pick("sofa_swept"), 0)
	noted.emit(v.position, "सोफा!", true)


func _on_spilled(r: Variant, bag: int, _n: int) -> void:
	r.spilled = true
	event("spill")
	said.emit(r, Banter.pick("onions" if bag == Quirks.Bag.ONIONS else "chickens"), 2)
	noted.emit(player.position, ("Onions everywhere!" if bag == Quirks.Bag.ONIONS else "The chickens are out!") + " Drive back slowly to pick them up", false)


func _on_gathered(r: Variant, bag: int) -> void:
	if _clock >= r.pop_wait:
		r.pop_wait = _clock + 0.4
		noted.emit(player.position, "+1 कांदा" if bag == Quirks.Bag.ONIONS else "कोकोको! +1", true)


func _on_sofa_off(r: Variant) -> void:
	r.bag_lost = Luggage.SOFA_HITS
	noted.emit(player.position, "The sofa came off!", false)
	if r.state in [State.SEATED, State.FLYING, State.DAZED, State.RUNNING, State.BOARDING]:
		said.emit(r, Banter.pick("sofa_gone"), 2)
		_leave(r)
		r.fade = 0.0                       # he is over there now, sitting on it
		r.extra = 0
		r.note = "Sat down on his sofa in the road"
		got_out.emit(r, 0)


# --- drawing ---------------------------------------------------------------------------------

func _raised(p: Vector2, h: float) -> Vector2:
	return p + (p - Streets.cam) * (h / (Streets.EYE - h)) if h > 0.5 else p


func _paint(c: Node2D, high: bool) -> void:
	var r := view.grow(40.0)
	var now := Time.get_ticks_msec() * 0.001
	var up := player.lift > 2.5
	if up == high:
		_paint_aboard(c)
	for p in people:
		if p.state == State.SEATED or (p.base > 2.5) != high or not r.has_point(p.pos):
			continue
		var shade := Color(0.07, 0.05, 0.14, 0.4)
		match p.state:
			State.WAITING:
				var ring := 0.5 + 0.5 * sin(now * 5.0 + p.spot.x)
				c.draw_circle(p.pos, 8.5 + ring * 2.5, Color(1.0, 0.76, 0.17, 0.30 + ring * 0.22))
				_man(c, p.looks[2], p.pos, p.dir.angle(), 1.0, Color.WHITE, shade)
				# the waving arm
				var t := Transform2D(p.dir.angle(), p.pos)
				var hand := Vector2(3.0, -7.0 + sin(now * 11.0 + p.spot.y) * 2.2)
				c.draw_line(t * Vector2(0.5, -2.6), t * hand, SKIN, 1.3)
				c.draw_circle(t * hand, 1.0, SKIN)
				match p.bag:
					Quirks.Bag.ONIONS:
						Luggage.c_sack(c, t * Transform2D(0.0, Vector2(-1.0, 7.5)), Luggage.ONIONS)
					Quirks.Bag.CHICKENS:
						Luggage.c_crate(c, t * Transform2D(0.0, Vector2(-1.0, 7.5)), Luggage.CHICKENS, now)
					Quirks.Bag.SOFA:
						Luggage.c_sofa(c, t * Transform2D(PI, Vector2(-9.0, 0.0)))
			State.FLYING:
				var ground := _raised(p.pos, p.base)
				c.draw_circle(ground + Vector2(1.5, 2.0), 3.6, Color(shade, 0.35 * clampf(1.0 - p.h / 80.0, 0.2, 1.0)))
				_man(c, p.looks[3], _raised(p.pos, p.base + p.h), p.angle, 1.0 + p.h / 70.0, Color.WHITE, Color.TRANSPARENT)
			State.DAZED:
				var at := _raised(p.pos, p.base)
				_man(c, p.looks[3], at, p.angle, 1.0, Color.WHITE, shade)
				if p.quirk == Quirks.Kind.SLEEPER and p.asleep:
					_zzz(c, at, now)
				else:
					for k in 3:
						var a := now * 5.0 + k * TAU / 3.0
						_star(c, at + Vector2(cos(a) * 5.5, sin(a) * 2.6 - 6.0), Color("ffe066"))
			State.RUNNING, State.BOARDING:
				var at := _raised(p.pos, p.base)
				c.draw_circle(at, 6.5, Color(p.pin, 0.35))
				_man(c, p.looks[int(p.step) % 2], at, p.dir.angle(), 1.0, Color.WHITE, shade)
			State.GONE:
				_man(c, p.looks[int(p.step) % 2], _raised(p.pos, p.base), p.dir.angle(), 1.0, Color(1, 1, 1, clampf(p.fade, 0.0, 1.0)), Color(shade, shade.a * clampf(p.fade, 0.0, 1.0)))


## Where somebody pushing walks: in a row behind the rickshaw, hands on the back of it.
func _push_spot(r: Rider) -> Vector2:
	var i := 0
	for o in seated():
		if o == r:
			break
		if _pushes(o):
			i += 1
	var across: Array[float] = [-4.0, 4.0, -10.0, 10.0, 0.0, -16.0]
	return Vector2(-17.0 - (6.0 if i >= 4 else 0.0), across[mini(i, across.size() - 1)])


## Everyone in the rickshaw: elbows out of the back, a shoulder beside the driver, and two hanging off.
## Over the top of it: a groom's pheta, a tourist's phone, a sleeping kaka's snores.
func _paint_aboard(c: Node2D) -> void:
	# they lurch forward under braking and back pulling away, a little more than the rickshaw itself
	var t := player.drawn_at().translated_local(Vector2(player.pitch * 2.2, 0.0))
	var now := Time.get_ticks_msec() * 0.001
	var shade := Color(0.07, 0.05, 0.14, 0.4)
	for p in people:
		if p.state != State.SEATED:
			continue
		if pushing and _pushes(p):
			# out and pushing, leaning into it, arms out to the back of the rickshaw
			var at := t * _push_spot(p)
			var arm := t.basis_xform(Vector2(4.5, 0.0))
			c.draw_line(at, at + arm, SKIN, 1.2)
			_man(c, p.looks[int(p.step) % 2], at, t.get_rotation(), 1.0, Color.WHITE, shade)
			continue
		if hop > 0.0:
			# over the speed breaker flat out: everybody up in the air, for a moment
			var u := 1.0 - hop / HOP
			var h := sin(u * PI) * 16.0
			_man(c, p.looks[3], _raised(t * SPOT[p.seat], player.lift + h), t.get_rotation() + sin(u * PI * 2.0 + p.seat) * 0.5, 1.0 + h / 60.0, Color.WHITE, Color(shade, 0.25))
			continue
		var s := SPOT[p.seat]
		match p.quirk:
			Quirks.Kind.GROOM:
				var at := t * (s + Vector2(-1.5, 0.0))
				c.draw_line(at, t * (s + Vector2(-6.0, -1.0)), Color("e06a10"), 1.4)
				c.draw_circle(at, 2.6, Color("ff8a1c"))
				c.draw_circle(at + Vector2(-0.5, -0.5), 1.1, Color("ffb45a"))
			Quirks.Kind.TOURIST:
				var side := signf(s.y) if s.y != 0.0 else -1.0
				var at := t * Vector2(s.x + 3.0, side * 8.6)
				c.draw_set_transform(at, t.get_rotation(), Vector2.ONE)
				c.draw_rect(Rect2(-1.4, -2.2, 2.8, 4.4), Color("1d1f26"))
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
				if fmod(now, 1.0) < 0.6:
					c.draw_circle(at, 0.8, Color("ff3b30"))
			Quirks.Kind.SLEEPER:
				if p.asleep:
					_zzz(c, t * s, now + p.seat)
		match p.seat:
			0, 2:
				var side := signf(s.y)
				c.draw_set_transform_matrix(t)
				c.draw_circle(Vector2(s.x - 0.6, side * 6.7), 2.2, p.pin)
				c.draw_circle(Vector2(s.x - 0.6, side * 7.9), 1.3, SKIN)
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
			3:
				c.draw_set_transform_matrix(t)
				c.draw_circle(Vector2(4.0, 6.4), 2.1, p.pin)
				c.draw_circle(Vector2(4.6, 7.0), 1.6, Color("1f1715"))
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
			4, 5:
				var side := signf(s.y)
				c.draw_set_transform_matrix(t)
				c.draw_circle(s, 5.4, Color(p.pin, 0.75))
				c.draw_line(Vector2(s.x + 1.0, side * 8.6), Vector2(s.x + 2.2, side * 6.2), SKIN, 1.5)
				c.draw_set_transform_matrix(Transform2D.IDENTITY)
				_man(c, p.looks[2], t * s, t.get_rotation(), 1.15, Color.WHITE, Color(0.07, 0.05, 0.14, 0.4))


func _man(c: Node2D, tex: ImageTexture, at: Vector2, angle: float, scale: float, tint: Color, shade: Color) -> void:
	var s := tex.get_size() / Art.SS
	if shade.a > 0.0:
		c.draw_set_transform(at + Vector2(1.8, 2.2), angle, Vector2.ONE * scale)
		c.draw_texture_rect(tex, Rect2(-s * 0.5, s), false, shade)
	c.draw_set_transform(at, angle, Vector2.ONE * scale)
	c.draw_texture_rect(tex, Rect2(-s * 0.5, s), false, tint)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## Snores, rising and fading.
func _zzz(c: Node2D, at: Vector2, now: float) -> void:
	for k in 3:
		var u := fmod(now * 0.6 + k / 3.0, 1.0)
		var z := at + Vector2(3.0 + u * 5.0, -5.0 - u * 9.0)
		var w := 1.2 + u * 1.2
		var col := Color(0.96, 0.95, 1.0, 1.0 - u)
		c.draw_polyline(PackedVector2Array([z + Vector2(-w, -w), z + Vector2(w, -w), z + Vector2(-w, w), z + Vector2(w, w)]), Color(0.1, 0.1, 0.2, 0.6 * (1.0 - u)), 1.4)
		c.draw_polyline(PackedVector2Array([z + Vector2(-w, -w), z + Vector2(w, -w), z + Vector2(-w, w), z + Vector2(w, w)]), col, 0.7)


func _star(c: Node2D, at: Vector2, col: Color) -> void:
	c.draw_line(at - Vector2(1.6, 0), at + Vector2(1.6, 0), col, 0.8)
	c.draw_line(at - Vector2(0, 1.6), at + Vector2(0, 1.6), col, 0.8)

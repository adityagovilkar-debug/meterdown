extends Node
## Game flow for Meter Down: the stand (title) → a run or a free ride → results.
## The world is drawn small (540 pixels high) in its own viewport and enlarged with crisp pixels.
##
## Test switches (after `--` on the Godot command line):
##   --run N          start run N (1–15) straight away; 0 is a free ride
##   --ride "A|B"     ride from place A to place B, by name (see LANDMARKS in _dev/places.py)
##   --at X,Y[,DEG]   put the rickshaw here, in world pixels
##   --geo LAT,LON[,DEG]   the same, by latitude and longitude
##   --hold ACTION    keep an input action pressed (e.g. accelerate); may be repeated
##   --hold ACTION@A-B   press it only from A to B seconds (e.g. right@4-4.6, a hard swerve)
##   --tap ACTION@S   press an action briefly at S seconds (e.g. pause@4); may be repeated
##   --click X,Y[,N]@S   click there at S seconds, or turn the mouse wheel N notches in; may be repeated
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
##   --map N          open the map: 1 is the area round you, 2 the whole city
##   --title          stay on the title screen
##   --pick           open the "pick your own ride" screen; with --ride, filled in
##   --quiet          no speech bubbles
##   --rain           start the ride in a downpour
##   --power N        start with power-up N (see Pickups.Kind): 0 lemon, 1 horn, 2 CNG, 3 jugaad, 4 nap
##   --stall D        after a second, park D pixels short of the nearest stall (0: right at it, and stop there)
##   --stops          the test driver pulls up at a stall now and then
##   --kicks          the test driver kicks whenever it can (with --shot, also a picture just after the first)
##   --temper X       start with the passenger X angry (0 to 1)
##   --pressure X     start with the driver X in need of a urinal (0 to 1)
##   --mix N          make vehicles of kind N (Agent.Kind) common, to look at them
##   --talk X         the share of passing remarks shown (the game uses Banter.TALK, 0.75)
##   --deck N         a ride over flyover N: from 16 m before the foot of its ramp to where it comes down
##   --seats N        start with N extra passengers crammed in (1 to 5)
##   --spits N        start with N mouthfuls of pan masala (the game starts you with 3)
##   --spit           the test driver spits at whatever is ahead, every 1.2 s
##   --shout          the test driver holds C (shout for passengers) whenever it is slow
##   --flag           the test driver stops for people waving
##   --no-flaggers    nobody waves
##   --hurl S         a hard crash at S seconds, to throw people out
##   --rivals         every person waving has a rival after them
##   --leave          the test driver does not wait for anyone; with --hurl, the fare who hired you flies out too
##   --finish S       end the ride at S seconds as if the line were crossed (for the results and the paper)
##   --quirk K[,K…]   new passengers are these sorts in turn (Quirks.Kind): 0 plain, 1 Aaji, 2 college boys,
##                    3 sleepy kaka, 4 groom, 5 tourist
##   --bag B[,B…]     and carry these in turn (Quirks.Bag): 0 nothing, 1 onions, 2 chickens, 3 sofa
##   --honk           the test driver honks when a sleeping kaka needs waking
##   --power N        also 6 fire-crackers, 7 dhol-tasha, 8 red beacon, 9 grass (see Pickups.Kind)
##   --crackers N     start with N strings of fire-crackers (Z drops one)
##   --drop           the test driver drops fire-crackers whenever something is close behind
##   --signal         the test driver puts its hand out whenever something is close behind
##   --uturn S        the test driver tries a handbrake U-turn at S seconds (and every 12 s after)
##   --empty S        run out of CNG at S seconds (everybody out to push, to a pump up the road)
##   --breaker V      after a second, put the rickshaw just short of the nearest speed breaker, doing V px/s at it
##   --mama WHAT      at 2 s a traffic mama comes after you for WHAT: red, wrong or beacon
##   --post           a mama at every signal
##   --wrong          after a second, put the rickshaw on the nearest one-way, facing the wrong way
##   --tow S          at S seconds, a no-parking stretch right where the rickshaw stands (the van comes 5 s later)
##   --puddles        puddles about, as just after the rain
##   --cab            every rival is an app cab (SurgeCab)
##   --dog            lots of street dogs, and every one goes after the rickshaw
##   --zone           after a second, put the rickshaw by the nearest hospital or school (a no-horn zone), and honk
##   --onfoot         after a second, put the rickshaw on the left-hand footpath, facing along it (add --hold accelerate)
##   --stream URL     fetch the city's blocks over HTTP from URL (as the web version does), not from data/squares/
##   --webfonts       use the fonts the web version brings with it, not the Windows ones
##   --web            the web version's thinner traffic and crowd (WEB_SHARE)

const VIEW_H := 540.0
const FREE_DEST: Array[String] = ["Swargate", "Shivajinagar", "Deccan", "Station", "Katraj", "Hadapsar", "Kothrud"]
const MEDAL := [1.15, 1.45, 1.9]         ## gold, silver, bronze, as a share of the route's own time
const TITLE_SPOT := Vector2(18.5163, 73.8562)

const SIGHT := 14000.0                   ## how much of the route is worked out for the road arrows
const LONG := 5000.0                     ## metres; on rides longer than this, knocks do less damage
const TEMPER_AT_STALL := 0.08            ## how fast the passenger loses patience at a stall, per second
const TEMPER_COOLS := 0.006              ## and how fast it comes back while you are moving along
const PRESSURE_RISES := 1.0 / 420.0      ## the driver's need for a urinal, per second, without any tea

enum State { TITLE, LOADING, COUNT, PLAYING, PAUSED, DONE }

var state := State.TITLE
var city := City.new()
## The ride being driven, empty for a free ride: name, from, to, the start (edge, along), the goal
## (edge, along), km, the key its best time is saved under, and its place in the list (-1 if your own).
var ride := {}
var run_time := 0.0
var count_left := 0.0
var goals := [0.0, 0.0, 0.0]
var near := 0
var bumps := 0
const WEB_SHARE := 0.6                   ## the share of the usual traffic and people in the web version
var footpath := 0                        ## people sent jumping off the footpath (a fine only if a mama sees)
var top_speed := 0.0
var near_chain := 0
var chain_left := 0.0
var has_passenger := false
var temper := 0.0                        ## the passenger: 0 calm … 1 gets out and walks
var pressure := 0.15                     ## the driver: 0 … 1 cannot think of anything but a urinal
var power := {}                          ## power-up (Pickups.Kind) -> seconds left
var chai_left := 0.0                     ## after a cutting, near misses give more josh
var stops := 0
var kicks := 0
var picked := 0
var walked_out := false
## Money on this ride, in rupees: the meter (the fare who hired you), shared fares paid at their stops,
## the tip, and fines. The galla (Game.cash) gets the lot when the ride is over.
var meter := 0
var shared := 0
var fined := 0
var tip := 0
var spits := 0                           ## mouthfuls of pan masala left
var spat_hits: Array = []                ## what got a mouthful: Agent.Kind, one each
var hurls := 0
var flights: Array = []                  ## this ride's flights: [metres, who, street]
var most_aboard := 0
var carried := 0                         ## passengers who got in along the way
var dropped := 0                         ## and paid at their stop
var lost_riders := 0
var rivals_won := 0
var rivals_lost := 0
var slaps := 0
var perks := 0                           ## tips, shagun and blessings from passengers with quirks
var sweeps := 0                          ## vehicles the sofa on the roof swept aside
var stories := {}                        ## what the passengers' quirks came to, for the paper
var crackers := 0                        ## strings of fire-crackers left
var cabs_won := 0                        ## fares got from under an app cab's nose
var cabs_lost := 0                       ## and taken by one
var bus_shoves := 0                      ## a city bus swinging into its stop with you in the way
var dog_grabs := 0                       ## passengers pulled off the side by a dog
var _shoved := {}                        # bus -> when it last shoved you
var _dry_at := -1.0                      # px of the ride driven when the tank runs dry (-1: it will not)
var _dry_check := 0.0                    # free rides: the next px of driving at which it might
var _trick_pop := {}                     # trick -> when it last made a note on screen
var odo := 0.0                           ## px the rickshaw has actually driven on this ride
var left_behind := false                 ## the fare who hired you gave up running after you
var _odo_last := Vector2.INF
var _slow_end := 0                       # real ms: slow motion until then
var _banner_m := 0.0                     # the flight on the banner now, so a shorter one landing just after
var _banner_until := 0                   # (real ms) does not take its place
var _slow_next := 0                      # and no more of it until then
var _base_scale := 1.0
var _wait_told := 0.0

var _cam := Vector2.ZERO
var _look := Vector2.ZERO
var _shake := 0.0
var _heat := 0.0
var _route_wait := 0.0
var _area_wait := 0.0
var _area := ""
var _area_next := ""
var _area_seen := {}                     # neighbourhood -> when its board last came up
var _talk_wait := 0.0
var _jam := 0.0
var _toughness := 1.0
var _loading := 0
var _measuring := false
var _line_was := Vector2(-1, 0)          # directed edge and distance, to notice red lights being jumped
var _route := PackedVector2Array()
var _last_skid := [Vector2.INF, Vector2.INF]
var _screech_at := -10000
var _horn_was := false
var _view := Vector2(960, 540)
var _unit := 1.0                         # screen units per world pixel
var turn_map := false                    ## the map turns so that the rickshaw points up the screen (O)
var _turn_cam := 0.0                     # how far the world is turned on screen, radians; 0 is north up
var _span := Vector2(960, 540)           # the part of the world drawn each frame: the view, or more when it turns
const TURN_EASE := 2.0                   ## how quickly the turning map comes round to where you are heading
const TURN_MOST := 2.0                   ## and the fastest it ever turns, radians a second
var _rows: Array = []
var _test := {}
var _test_clock := 0.0
var _slow_frames := 0
var _frames := 0
var _stuck_for := 0.0
var _kick_wait := 0.0
var _kicked := {}                        # vehicle -> when it was last kicked
var _angry_crash := -99.0
var _climb_t := 0.0
var _was_on_hw := false
var _yell_wait := 0.0
var _urgent_wait := 0.0
var _wet := 0.0
var _rain_to := 0.0
var _weather_wait := 0.0
var _passenger := Agent.new()            # where the passenger's words come from: the back seat
var _keeper := Agent.new()               # and the stall keeper's
var _auto_stop_wait := 20.0
var _auto_stall_t := 8.0
var _parked_at_stall := false

@onready var _port: SubViewport = $World
@onready var _streets: Streets = $World/Streets
@onready var _marks: StreetMarks = $World/Marks
@onready var _stalls: Stalls = $World/Stalls
@onready var _pickups: Pickups = $World/Pickups
@onready var _seats: Seats = $World/Seats
@onready var _spit: Spit = $World/Spit
@onready var _luggage: Luggage = $World/Luggage
@onready var _tricks: Tricks = $World/Tricks
@onready var _rules: Rules = $World/Rules
@onready var _trains: Trains = $World/Trains
@onready var _traffic: Traffic = $World/Traffic
@onready var _crowd: Crowd = $World/Crowd
@onready var _player: Player = $World/Player
@onready var _screen: ColorRect = $Screen
@onready var _hud: Hud = $HUD


func _ready() -> void:
	city.load_data()
	_test = _parse_test_args()
	if _test.has("seed"):
		seed(_test.seed)
	if _test.is_empty():
		Game.adopt_old_save()
	Game.setup(self)
	_streets.setup(city)
	_player.setup(city, _streets)
	_traffic.setup(city, _player)
	_crowd.setup(city, _player, _traffic)
	_marks.setup(city, _traffic)
	_hud.city = city
	_hud.streets = _streets
	_trains.setup(city)
	_stalls.setup(city, _player, _streets)
	_pickups.setup(city, _player)
	_pickups.picked.connect(_on_picked)
	_luggage.setup(_player, _traffic)
	_seats.setup(city, _player, _traffic, _crowd, _luggage)
	_spit.setup(_traffic, _player)
	_tricks.setup(city, _player, _traffic, _crowd, _seats)
	_tricks.did.connect(_on_trick)
	_rules.setup(city, _player, _traffic, _crowd, _seats, _streets, _stalls)
	_rules.did.connect(_on_rule)
	_hud.rules = _rules
	_crowd.dog_grab.connect(_on_dog_grab)
	_crowd.dog_chase.connect(_on_dog_chase)
	_seats.noted.connect(func(at: Vector2, text: String, good: bool) -> void: _hud.pop(at, text, Hud.GREEN if good else Color("ffb08a")))
	_luggage.swept.connect(_on_swept)
	_luggage.spilled.connect(_on_spilled)
	_luggage.sofa_off.connect(_on_sofa_off)
	_seats.said.connect(func(a: Agent, text: String, who: int) -> void: _hud.say(a, text, who, true))
	_seats.got_in.connect(_on_got_in)
	_seats.hurled.connect(_on_hurled)
	_seats.landed.connect(_on_landed)
	_seats.got_out.connect(_on_got_out)
	_seats.lost.connect(_on_lost)
	_seats.rival_took.connect(_on_rival_took)
	_spit.hit.connect(_on_spat)
	_hud.seats = _seats
	_hud.stalls = _stalls
	_hud.gantries = city.gantries
	_hud.pickups = _pickups
	_hud.to_screen = _to_screen
	_hud.action.connect(_on_hud_action)
	_player.crashed.connect(_on_crash)
	_player.jolted.connect(_on_jolted)
	_player.locked_up.connect(_on_locked_up)
	_player.toppled_scooters.connect(_on_toppled)
	_traffic.near_miss.connect(_on_near_miss)
	_traffic.said.connect(_hud.say)
	_crowd.said.connect(_hud.say)
	_hud.quiet = _test.has("quiet")
	_crowd.jumped.connect(_on_jumped)
	if OS.has_feature("web") or _test.has("web"):
		# in a browser the game runs at about half its desktop speed: a thinner crowd keeps it smooth
		_traffic.amount = roundi(_traffic.amount * WEB_SHARE)
		_crowd.amount = roundi(_crowd.amount * WEB_SHARE)
	if _test.has("traffic"):
		_traffic.amount = _test.traffic
	_traffic.force_kind = _test.get("mix", -1)
	_hud.talk_share = _test.get("talk", Banter.TALK)
	(_screen.material as ShaderMaterial).set_shader_parameter("world", _port.get_texture())
	# the map turning with the rickshaw, as he left it; test runs only if told to (--turn-map)
	turn_map = _test.has("turn_map") if not _test.is_empty() else Game.turn_map_on()
	get_viewport().size_changed.connect(_fit)
	_fit()
	for i in city.runs.size():
		_rows.append(_run(i))
	if _test.has("report"):
		print("[teen chaki] ready after %d ms" % Time.get_ticks_msec())
	if _test.has("run"):
		_start(_test.run - 1)
	elif _test.has("deck"):
		_begin(_test.deck)
	elif _test.has("ride") and not _test.has("pick"):
		_begin(_own_ride(_place(_test.ride[0]), _place(_test.ride[1])))
	else:
		_show_title()
		if _test.has("pick"):
			_hud.show_picker(_place(_test.ride[0]) if _test.has("ride") else [], _place(_test.ride[1]) if _test.has("ride") else [])
	for a: String in _test.get("hold", []):
		if not "@" in a:
			Input.action_press(a)
	if _test.has("fast"):
		Engine.time_scale = _test.fast
		_base_scale = _test.fast
		Engine.max_physics_steps_per_frame = 32


## The i-th ready-made run, in the shape of `ride`.
func _run(i: int) -> Dictionary:
	var r: Array = city.runs[i]
	return {"name": r[0], "mr": r[1], "from": r[2], "to": r[3], "note": r[4], "ea": int(r[5]), "sa": r[6], "eb": int(r[7]), "sb": r[8], "km": r[9], "key": str(i), "index": i}


## A ride between two places: [name, Marathi, area, edge, along, x, y].
func _own_ride(a: Array, b: Array) -> Dictionary:
	return {"name": a[0] + Game.TO + b[0], "mr": "", "from": a[0], "to": b[0], "note": "", "ea": int(a[3]), "sa": a[4], "eb": int(b[3]), "sb": b[4],
		"km": 0.0, "key": "%s > %s" % [a[0], b[0]], "index": -1}


## For --deck: the Nth flyover piece that starts on the ground, followed piece by piece to where it comes down.
func _deck_ride(t: Dictionary, n: int) -> void:
	var feet: Array = []
	for e: int in city.deck:
		if int(city.deck[e][0]) == 0:
			feet.append(e)
	if feet.is_empty():
		return
	feet.sort()
	var e: int = feet[n % feet.size()]
	var last := e
	for k in 20:
		if int(city.deck[last][1]) == 0:
			break
		var nxt := -1
		for o: int in city.deck:
			if o != last and city.e_a[o] == city.e_b[last]:
				nxt = o
		if nxt < 0:
			break
		last = nxt
	city.locate(e * 2, 0.0)
	t.at = city.at_point - city.at_dir * 160.0
	t.angle = city.at_dir.angle()
	var name: String = city.road_name(e)[0] if city.road_name(e)[0] != "" else "Flyover"
	t.deck = {"name": name, "mr": "", "from": "foot", "to": "end", "note": "", "ea": e, "sa": 10.0, "eb": last,
		"sb": maxf(10.0, city.e_length[last] - 20.0), "km": 0.0, "key": "deck test", "index": -1}
	city.locate(e * 2, 0.0)
	print("teen chaki: deck %d of %d: %s, %d pieces long, foot at %s heading %.0f" % [n % feet.size(), feet.size(), name, 1 + int(last != e), city.at_point.round(), rad_to_deg(city.at_dir.angle())])


func _place(named: String) -> Array:
	for p: Array in city.places:
		if p[0] == named:
			return p
	push_warning("no such place: " + named)
	return city.places[0]


## Seconds a careful driver would take: each road at its usual speed, and a little for every bend.
func _par(path: PackedVector2Array) -> float:
	var t := city.route_seconds
	for i in range(1, path.size() - 1):
		if absf((path[i] - path[i - 1]).angle_to(path[i + 1] - path[i])) > 0.8:
			t += 1.4
	return t


# --- flow ------------------------------------------------------------------------------------

func _show_title() -> void:
	get_tree().paused = false
	state = State.TITLE
	ride = {}
	_measuring = false
	_player.active = false
	_marks.show_goal = false
	_marks.route.clear()
	_hud.goal = Vector2.INF
	_hud.big_map = 0
	_hud.clear_notes()
	_dry()
	for r: Dictionary in _rows:
		r.best = Hud.clock(Game.best(r.key)) if Game.best(r.key) > 0.0 else ""
	var stand := _stand()
	_place_at(stand.origin, stand.get_rotation())
	_hud.show_title(_rows)


func _start(i: int) -> void:
	_begin(_run(i) if i >= 0 else {})


## Set out on a ride. Finding the way across the whole city takes a moment, so a card covers it.
func _begin(r: Dictionary) -> void:
	get_tree().paused = false
	state = State.LOADING
	ride = r
	_loading = 0
	_measuring = false
	_player.active = false
	_hud.clear_notes()
	_hud.big_map = 0
	_hud.show_loading(r.from + Game.TO + r.to if not r.is_empty() else "Free ride", Banter.pick("loading"))
	if r.is_empty():
		city.clear_goal()
	else:
		city.set_goal(r.eb, r.sb)


func _set_off() -> void:
	run_time = 0.0
	near = 0
	bumps = 0
	footpath = 0
	top_speed = 0.0
	near_chain = 0
	_stuck_for = 0.0
	_jam = 0.0
	_line_was = Vector2(-1, 0)
	_toughness = 1.0
	_marks.marks.clear()
	has_passenger = not ride.is_empty()
	temper = _test.get("temper", 0.0)
	pressure = _test.get("pressure", 0.15)
	power.clear()
	chai_left = 0.0
	stops = 0
	kicks = 0
	picked = 0
	walked_out = false
	_kick_wait = 0.0
	_kicked.clear()
	_angry_crash = -99.0
	_yell_wait = 0.0
	_parked_at_stall = false
	_stalls.clear()
	_pickups.clear()
	_spit.clear()
	meter = 0
	shared = 0
	fined = 0
	tip = 0
	spat_hits.clear()
	hurls = 0
	flights.clear()
	most_aboard = 0
	carried = 0
	dropped = 0
	lost_riders = 0
	rivals_won = 0
	rivals_lost = 0
	slaps = 0
	perks = 0
	sweeps = 0
	stories = {}
	crackers = _test.get("crackers", 0)
	cabs_won = 0
	cabs_lost = 0
	bus_shoves = 0
	dog_grabs = 0
	_shoved.clear()
	_tricks.clear()
	_rules.clear()
	_rules.post_odds = 1.0 if _test.has("post") else Rules.POST_ODDS
	_rules.test_puddles = _test.has("puddles")
	_crowd.dog_odds = 1.0 if _test.has("dog") else 0.25
	_crowd.dog_share = 0.45 if _test.has("dog") else 0.06
	_trick_pop.clear()
	odo = 0.0
	left_behind = false
	_odo_last = Vector2.INF
	_slow_end = 0
	_wait_told = 0.0
	_dry()
	_weather_wait = 0.5 if _test.has("rain") else randf_range(140.0, 300.0)
	_hud.big_map = _test.get("map", 0)
	var stand := _stand()
	var spot := stand.origin
	var angle := stand.get_rotation()
	if not ride.is_empty():
		_marks.set_goal(ride.eb, ride.sb)
		_hud.goal = _marks.goal_point
		city.locate(ride.ea * 2, ride.sa)
		spot = city.at_point
		_route = city.route_from(spot, Vector2.ZERO)
		ride.km = city.route_length / 10000.0
		if _test.has("report"):
			var up := 0.0
			for i in range(1, mini(_route.size(), city.route_lift.size())):
				if city.route_lift[i] > 3.0 and city.route_lift[i - 1] > 3.0:
					up += _route[i].distance_to(_route[i - 1])
			print("[teen chaki] route: %.1f km, %.0f m of it up on flyovers" % [ride.km, up / 10.0])
		_toughness = clampf(LONG / maxf(1.0, city.route_length * 0.1), 0.1, 1.0)
		var par := _par(_route)
		for k in 3:
			goals[k] = par * MEDAL[k]
		for i in range(1, _route.size()):
			if _route[i].distance_to(_route[0]) > 6.0:
				angle = (_route[i] - _route[0]).angle()
				break
	else:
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
	count_left = 3.2 if _test.is_empty() else 0.01
	_route_wait = 0.0
	_hud.show_play()
	_area_seen.clear()
	_area_seen[_area] = run_time
	_talk_wait = 1.0
	_hud.toast((ride.from + Game.TO + ride.to) if not ride.is_empty() else "Free ride")
	_pickups.route = _route
	if _test.has("power"):
		_on_picked(_test.power)
	var dest: String = ride.to if not ride.is_empty() else FREE_DEST.pick_random()
	_seats.ahead = _route
	_seats.left = city.route_length if not ride.is_empty() else 0.0
	_seats.view = _view_rect()
	_seats.flaggers = not _test.has("no_flaggers")
	_seats.testing = not _test.is_empty()
	_seats.rival_odds = 1.0 if _test.has("rivals") else Seats.RIVAL_ODDS
	_seats.cab_odds = 1.0 if _test.has("cab") else -1.0
	_rules.route = _route if not ride.is_empty() else PackedVector2Array()
	_seats.force_kind = _test.get("quirk", [])
	_seats.force_bag = _test.get("bag", [])
	_seats.start(_route if not ride.is_empty() else PackedVector2Array(), not ride.is_empty(), dest)
	if _test.has("seats"):
		_seats.fill(_test.seats)
	most_aboard = _seats.aboard()
	spits = _test.get("spits", 3)
	# now and then on a long ride, the tank runs dry partway; on a free ride, a chance every 4 km
	_dry_at = -1.0
	_dry_check = 40000.0
	if not ride.is_empty() and city.route_length >= Tricks.EMPTY_RIDE and randf() < Tricks.EMPTY_ODDS:
		_dry_at = city.route_length * randf_range(0.3, 0.65)


## Where the rickshaw waits on the title screen and starts a free ride: the kerb outside Dagdusheth.
func _stand() -> Transform2D:
	city.nearest(city.geo(TITLE_SPOT), true)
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
	_look_around()
	_area = _area_next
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
		_hud.show_pause(turn_map)
	else:
		state = State.PLAYING
		get_tree().paused = false
		_hud.show_play()


func _finish(ok: bool) -> void:
	_rules.finish_tow()                  # arrived on the end of a tow rope: still ₹200
	state = State.DONE
	_rules.live = false
	if _player.towed_by != null:
		_player.tow(null)
	_player.active = false
	_stalls.finish()
	var medal := -1
	var prev := 0.0
	if ok:
		for k in 3:
			if run_time <= goals[k]:
				medal = k
				break
		Game.play("bell", 1.0, -3.0)
		# Test runs (command-line switches) never touch the real save file.
		prev = Game.best(ride.key) if not _may_save() else Game.record(ride.key, run_time)
		_me_say("me_there", 1.0)
		# the meter, for the distance driven, though nobody pays for much of a detour; then the tip
		meter = _fare(minf(odo / 10000.0, ride.km * 1.25))
		var share: float = [0.3, 0.15, 0.05, 0.0][medal if medal >= 0 else 3]
		tip = int(snappedf(meter * share * (1.0 if temper < 0.35 else (0.5 if temper < 0.7 else 0.0)), 5.0))
		_seats.settle()
	else:
		meter = 0
		tip = 0
	var earned := meter + tip + shared + perks - fined
	if _may_save():
		Game.add_cash(earned)
	var best_f: Array = []
	for f: Array in flights:
		if best_f.is_empty() or f[0] > best_f[0]:
			best_f = f
	var heads := ["एकदम भारी!", "लई भारी!", "चालतंय की!"]
	var mood := ""
	if has_passenger and ok:
		mood = ["Passenger: pleased, and says so", "Passenger: grumbling, but pays", "Passenger: furious, pays to the rupee and not a paisa more"][0 if temper < 0.35 else (1 if temper < 0.7 else 2)]
	var paper := _paper(ok, best_f)
	if not _test.is_empty():
		print("[teen chaki] paper: %s | %s | %s | %s" % [paper.kicker, paper.head, paper.deck, " / ".join(paper.items.map(func(it: Array) -> String: return it[0]))])
	_hud.show_results({
		"ok": ok, "head": (heads[medal] if medal >= 0 else "पोहोचलो एकदाचे!") if ok else ("प्रवासी उतरला!" if walked_out else ("प्रवासी हरवला!" if left_behind else "रिक्षा बंद पडली")),
		"sub": ("%s, in one piece. %.1f km" % [ride.to, ride.km] if ok else ("Your passenger got out and walked. No fare." if walked_out else ("Your passenger gave up running after you. No fare." if left_behind else "The rickshaw has given up. A tow to the garage, then."))),
		"time": run_time, "medal": medal, "prev": prev, "goals": goals, "near": near, "bumps": bumps, "footpath": footpath,
		"top": roundi(top_speed * 0.36), "more": ride.index >= 0 and ride.index < city.runs.size() - 1, "own": ride.index < 0,
		"mood": mood, "extra": "%d stops     %d kicks     %d spat on     %d flights     %d things picked up" % [stops, kicks, spat_hits.size(), hurls, picked],
		"money": [["Meter", meter], ["Tip", tip], ["Shared fares (%d)" % dropped, shared], ["Passenger tips", perks], ["Fines", -fined]], "earned": earned, "galla": Game.cash(),
		"flight": ("Longest flight: %s, %.1f m, %s" % [best_f[1], best_f[0], best_f[2]]) if not best_f.is_empty() else "",
		"paper": paper,
	})


func _on_hud_action(what: String, arg: int) -> void:
	match what:
		"start":
			_start(arg)
		"free":
			_start(-1)
		"resume":
			_set_paused(false)
		"turn_map":
			_set_turn_map(not turn_map)
			_hud.show_pause(turn_map)
		"restart":
			_begin(ride)
		"next":
			_start(ride.index + 1)
		"pick":
			_show_title()
			var last := Game.last_ride()
			_hud.show_picker(_place(last[0]) if last else [], _place(last[1]) if last else [])
		"measure":
			_measuring = true
			city.set_goal(int(_hud.pick_to[3]), _hud.pick_to[4])
		"ride":
			if _test.is_empty() or _test.has("save"):
				Game.remember_ride(_hud.pick_from[0], _hud.pick_to[0])
			_begin(_own_ride(_hud.pick_from, _hud.pick_to))
		"title":
			_show_title()
		"quit":
			get_tree().quit()


# --- events on the road ----------------------------------------------------------------------

func _on_crash(force: float, other: Node) -> void:
	if other is Vehicle:
		_traffic.hit_by_player(other, force)
		var ov := other as Vehicle
		if state == State.PLAYING and ov.agent.kind == Agent.Kind.MAMA and force > 45.0:
			_rules.mama_hit("hit")
			_hud.say(ov.agent, Banter.pick("mama_hit"), 0, true)
		if state == State.PLAYING and ov.agent.kind == Agent.Kind.BUS and (ov.swing > 0.0 or ov.out_t > 0.0) and force > 20.0 \
				and _shoved.get(ov.get_instance_id(), -99.0) < run_time - 6.0:
			_shoved[ov.get_instance_id()] = run_time
			bus_shoves += 1
			_hud.pop(ov.position, "बस थांबा!", Hud.RED)
			_hud.say(ov.agent, Banter.pick("bus_shove"), 0, true)
			if not _test.is_empty():
				print("[teen chaki] a bus shoved you at its stop at %.1f s" % _test_clock)
	if force < 24.0:
		return
	_shake = maxf(_shake, clampf(force / 16.0, 1.0, 11.0))
	Game.play("crash" if force > 85.0 else "bump", randf_range(0.88, 1.1), clampf(-14.0 + force / 14.0, -14.0, 0.0))
	if state != State.PLAYING:
		return
	_seats.knock(force)
	if power.has(Pickups.Kind.LEMON):
		# the evil eye is kept off, and so is every dent
		if force > 50.0:
			_hud.pop(_player.position, "निंबू-मिरची!", Hud.GREEN)
		return
	bumps += 1
	near_chain = 0
	_player.josh = maxf(0.0, _player.josh - 0.04 - force * 0.0006)
	_player.condition = maxf(0.0, _player.condition - maxf(0.0, force - 55.0) * 0.0006 * _toughness)
	if has_passenger and force > 110.0 and run_time - _angry_crash > 3.0:
		# only the really hard ones, and a pile-up counts once
		_angry_crash = run_time
		temper = minf(1.0, temper + 0.02)
		_yell("pass_crash", 0.45)
	if other is Vehicle and other.agent.kind == Agent.Kind.COW:
		_me_say("me_cow", 0.8)
	elif _player.condition < 0.3:
		_me_say("me_hurt", 0.5)
	elif force > 70.0:
		_me_say("me_hit" if other is Vehicle else "me_wall", 0.4)
	if _player.condition <= 0.0:
		if not ride.is_empty():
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
	var gain := (0.075 if close else 0.05) + 0.012 * mini(near_chain, 6)
	_player.josh = minf(1.0, _player.josh + gain * (1.5 if chai_left > 0.0 else 1.0))
	Game.play("whoosh", randf_range(0.95, 1.2), -7.0)
	var text := "Just missed!" if close else "Near miss"
	if near_chain > 1:
		text += " ×%d" % near_chain
	_hud.pop((v.position + _player.position) * 0.5, text, Hud.YELLOW if near_chain < 4 else Hud.RED)
	_seats.event("near")
	# somebody hanging off that side gives the rider a cuff on the way past
	if v.agent.kind in [Agent.Kind.SCOOTER, Agent.Kind.CYCLE] and gap < 6.0:
		var d := _player.agent.dir
		var h := _seats.hanger(signf((v.position - _player.position).dot(Vector2(-d.y, d.x))))
		if h != null:
			slaps += 1
			_seats.event("slap")
			v.knock(120.0)
			Game.play("slap", randf_range(0.9, 1.1), -3.0)
			_hud.pop(v.position, "थप्पड!", Hud.YELLOW)
			_hud.say(h, Banter.pick("slap"), 2, true)
			if randf() < 0.6:
				_hud.say(v.agent, Banter.pick("slapped"), 0, true)


func _on_jumped(a: Agent) -> void:
	if state != State.PLAYING or a.kind != Agent.Kind.PERSON:
		return
	near_chain = 0
	if _player.surface == City.Surface.ROAD:
		_player.josh = maxf(0.0, _player.josh - 0.05)
		_hud.pop(a.pos, "माफ करा!", Hud.CREAM)
		return
	# a short cut over the footpath, as everybody takes: they jump, they say what they think, and that is all,
	# unless a mama is watching
	_player.josh = maxf(0.0, _player.josh - 0.05)
	footpath += 1
	_hud.pop(a.pos, "माफ करा!", Hud.CREAM)
	_rules.offence("footpath", _player.position)


func _on_toppled(n: int) -> void:
	_player.josh = maxf(0.0, _player.josh - 0.03 * n)
	if state == State.PLAYING:
		_hud.pop(_player.position, "Oops", Hud.CREAM)


## The driver's own remarks, not too often. must: something the player should hear about.
func _me_say(what: String, chance: float, must := false) -> void:
	if (_talk_wait > 0.0 and not must) or randf() > chance:
		return
	_talk_wait = randf_range(6.0, 11.0)
	_hud.say(_player.agent, Banter.pick(what), 1, must)


## The passenger, from the back seat.
func _yell(what: String, chance: float) -> void:
	if not has_passenger or _yell_wait > 0.0 or randf() > chance:
		return
	_yell_wait = randf_range(2.2, 3.4)
	_passenger.pos = _player.position - _player.agent.dir * 8.0
	_hud.say(_passenger, Banter.pick(what), 2, true)


# --- stops, kicks, power-ups, rain -----------------------------------------------------------

func _roadside(delta: float) -> void:
	_yell_wait -= delta
	_urgent_wait -= delta
	_kick_wait -= delta
	chai_left -= delta
	var what := _stalls.tick(delta)
	var s := _stalls.visiting
	match what:
		"start":
			Game.play("ting", 1.0, -6.0)
			_hud.say(_player.agent, Banter.pick(["me_chai", "me_vada", "me_loo"][s.kind]), 1, true)
			_keeper.pos = s.pos
			if s.kind != Stalls.Kind.LOO and randf() < 0.6:
				_hud.say(_keeper, Banter.pick("keeper"), 0, true)
			_yell_wait = 0.9
		"done":
			stops += 1
			match s.kind:
				Stalls.Kind.CHAI:
					pressure = minf(1.0, pressure + 0.45)
					chai_left = 40.0
					_hud.pop(s.pos, "चहा! Josh, and near misses count more", Hud.YELLOW)
				Stalls.Kind.VADA:
					pressure = minf(1.0, pressure + 0.15)
					_hud.pop(s.pos, "वडापाव! Josh", Hud.YELLOW)
				Stalls.Kind.LOO:
					_player.josh = minf(1.0, _player.josh + 0.35 * pressure)
					pressure = 0.0
					_hud.pop(s.pos, "सुटलो! Josh", Hud.YELLOW)
					_me_say("me_relief", 1.0, true)
			_stalls.finish()
		"left":
			_hud.pop(_player.position, "Half a cutting", Hud.CREAM)
	if _stalls.visiting and absf(_player.speed) < 12.0:
		var k := _stalls.visiting.kind
		_player.josh = minf(1.0, _player.josh + Stalls.JOSH[k] * delta / Stalls.VISIT[k])
		if has_passenger:
			temper = minf(1.0, temper + TEMPER_AT_STALL * delta)
			_yell(["pass_chai", "pass_vada", "pass_loo"][k] if randf() < 0.6 else "pass_stop", 1.0)
	elif absf(_player.speed) > 50.0:
		temper = maxf(0.0, temper - TEMPER_COOLS * delta)
	# hills
	if _player.grade > 0.035 and absf(_player.speed) > 20.0:
		_climb_t += delta
		if _climb_t > 4.0 and _climb_t - delta <= 4.0:
			if randf() < 0.4:
				_yell("pass_climb", 1.0)
			else:
				_me_say("me_climb", 0.9)
	else:
		_climb_t = 0.0
	if _player.grade < -0.035 and _player.speed > 150.0 and randf() < delta * 0.08:
		_me_say("me_down", 1.0)
	var on_hw := city.near_edge >= 0 and city.highway.has(city.near_edge)
	if on_hw and not _was_on_hw:
		_me_say("me_highway", 0.6)
	_was_on_hw = on_hw
	# nature calls
	pressure = minf(1.0, pressure + PRESSURE_RISES * delta)
	_player.bursts_locked = pressure >= 1.0
	if _player.bursts_locked and _urgent_wait <= 0.0:
		_urgent_wait = randf_range(11.0, 16.0)
		_me_say("me_urgent", 1.0, true)
	if has_passenger and temper >= 1.0 and not walked_out:
		# a parting word, then the card
		walked_out = true
		_passenger.pos = _player.position - _player.agent.dir * 8.0
		_hud.say(_passenger, Banter.pick("pass_leave"), 2, true)
		var ride_was := run_time
		get_tree().create_timer(2.2, false).timeout.connect(func() -> void:
			if state == State.PLAYING and walked_out and run_time >= ride_was:
				_finish(false))
	# power-ups wear off
	for k: int in power.keys():
		power[k] -= delta
		if power[k] <= 0.0:
			power.erase(k)
			_hud.toast("%s: over" % Pickups.NAMES[k])
	_player.free_burst = power.has(Pickups.Kind.CNG)
	_tricks.dhol = power.has(Pickups.Kind.DHOL)
	_tricks.beacon = power.has(Pickups.Kind.BEACON)
	_rules.beacon = _tricks.beacon
	_rules.wet = _wet
	_crowd.hanging = Vector2(1.0 if _seats.hanger(-1.0) != null else 0.0, 1.0 if _seats.hanger(1.0) != null or _seats._in_seat(3) != null else 0.0)
	_tricks.grass = power.has(Pickups.Kind.GRASS)
	_run_dry_maybe()
	var nap := 0.3 if power.has(Pickups.Kind.NAP) else 1.0
	_traffic.drowse = move_toward(_traffic.drowse, nap, delta * 1.5)
	_crowd.drowse = _traffic.drowse
	_weather(delta)


func _kick() -> void:
	if _kick_wait > 0.0:
		return
	_kick_wait = 0.6
	var hit: Array = _traffic.kick()
	var v: Vehicle = hit[0]
	var n := Vector2(-_player.agent.dir.y, _player.agent.dir.x)
	var side := signf((v.position - _player.position).dot(n)) if v else (1.0 if randf() < 0.5 else -1.0)
	_player.show_leg(side)
	Game.play("kick", randf_range(0.9, 1.1), -4.0 if v else -12.0)
	if v == null:
		return
	if hit[1]:
		# a bus does not notice
		_shake = maxf(_shake, 2.0)
		_me_say("me_kick_big", 0.8, true)
		return
	kicks += 1
	_seats.event("kick")
	if v.agent.kind == Agent.Kind.MAMA:
		_rules.mama_hit("kick")
		_hud.say(v.agent, Banter.pick("mama_hit"), 0, true)
	# josh for sending a two-wheeler or a rival rickshaw on its way; once each
	var id := v.get_instance_id()
	if v.agent.kind in Vehicle.KICKABLE and _kicked.get(id, -99.0) < run_time - 8.0:
		_player.josh = minf(1.0, _player.josh + 0.05)
	_kicked[id] = run_time
	if not _test.is_empty():
		print("[teen chaki] kicked a %s at %.1f s" % [Agent.Kind.keys()[v.agent.kind], _test_clock])
		if _test.has("shot") and not _test.has("kick_shot"):
			_test.kick_shot = _test_clock + 0.1
	_hud.pop(v.position, "लाथ!", Hud.YELLOW)
	if has_passenger:
		temper = maxf(0.0, temper - 0.04)
	if randf() < 0.7:
		_hud.say(v.agent, Banter.pick("kicked"), 0, true)
	if randf() < 0.35:
		_yell("pass_kick", 1.0)
	else:
		_me_say("me_kick", 0.35)


func _on_picked(kind: int) -> void:
	picked += 1
	if kind == Pickups.Kind.JUGAAD:
		_player.condition = minf(1.0, _player.condition + 0.4)
	elif kind == Pickups.Kind.PAN:
		spits = mini(spits + Pickups.SPITS, 15)
	elif kind == Pickups.Kind.CRACKERS:
		crackers = mini(crackers + Tricks.CRACKERS, Tricks.CRACKERS_MOST)
	else:
		power[kind] = Pickups.LASTS[kind]
	if kind == Pickups.Kind.CNG and _tricks.empty:
		_tricks.refill()                   # a cylinder in the road: no need to push to the pump
	if kind == Pickups.Kind.GRASS:
		_tricks.call_cows()
	if kind == Pickups.Kind.BEACON:
		Game.play("vip", 1.0, -6.0)
	_hud.toast(Pickups.NAMES[kind])
	_hud.pop(_player.position, Pickups.ABOUT[kind], Pickups.RINGS[kind])
	var lines: Array[String] = ["नजर लागणार नाही आता!", "आता ऐका आवाज!", "टाकी फुल्ल! उडू!", "तार, टेप आणि श्रद्धा!", "पुणं झोपलंय. आपण नाही!", "पुडी आली! आता बघा!",
		"फटाके! मागच्यांची दिवाळी!", "वाजवा रे! मिरवणूक निघाली!", "लाल दिवा! आता आपण साहेब!", "गवत! आता गायी आपल्या मागे."]
	_hud.say(_player.agent, lines[kind], 1, true)


## Z: a lit string of fire-crackers out of the back.
func _drop_crackers() -> void:
	if crackers <= 0:
		_hud.toast("No fire-crackers")
		return
	crackers -= 1
	_tricks.drop_crackers()
	_me_say("me_crackers", 0.5)


## V: the driver's hand out of the side.
func _signal() -> void:
	_tricks.signal_hand()


## Time for the tank to run dry? Never up on a flyover, nor with a full cylinder from the road.
func _run_dry_maybe() -> void:
	if _tricks.empty or _player.level != 0 or power.has(Pickups.Kind.CNG):
		return
	var now := false
	if _test.has("empty"):
		now = _test_clock >= _test.empty
		if now:
			_test.erase("empty")
	elif not ride.is_empty():
		now = _dry_at >= 0.0 and odo >= _dry_at
	elif odo >= _dry_check:
		_dry_check += 40000.0
		now = randf() < 0.25
	if now:
		_dry_at = -1.0
		_tricks.run_dry(_route)


## A trick done, or something a pick-up did (tricks.gd): josh, a note on screen, the passengers' say.
func _on_trick(what: String, at: Vector2, n: float) -> void:
	if state != State.PLAYING:
		return
	var p := _player
	match what:
		"tilt":
			_pop_once(what, at, "दोन चाकांवर! %.0f m" % n, Hud.YELLOW, 0.0)
			_seats.event("tilt", clampf(n / 15.0, 0.5, 2.0))
			_me_say("me_tilt", 0.5)
		"uturn":
			var chowk := n > 0.0
			p.josh = minf(1.0, p.josh + (0.3 if chowk else 0.15))
			Game.play("screech", 1.0, -5.0)
			_hud.pop(at, "चौकात U-turn!" if chowk else "U-turn!", Hud.YELLOW)
			_seats.fling_one()
			_seats.event("uturn", 1.5 if chowk else 1.0)
			_me_say("me_uturn", 0.8, true)
			if chowk:
				stories.uturn_at = _street_here(at)
		"landed":
			p.josh = minf(1.0, p.josh + 0.12)
			_hud.pop(at, "सगळे परत जागेवर!", Hud.GREEN)
			_seats.event("landed")
			_me_say("me_landed", 0.7, true)
		"breaker":
			_hud.pop(at, "%d out!" % int(n), Color("ffb08a"))
			_seats.event("breaker")
		"signal":
			if n > 0.0:
				_pop_once(what, at, "%d confused" % int(n), Hud.CREAM, 1.0)
				_seats.event("signal")
		"crackers":
			p.josh = minf(1.0, p.josh + 0.04 * n)
			_pop_once(what, at, "फटाके!", Color("ff8a2a"), 0.6)
			_seats.event("crackers")
		"dance":
			_pop_once(what, at, "नाचा!", Color("f0c040"), 3.0)
			_seats.event("dance")
		"pulled":
			_pop_once(what, at, "VIP! %d pull over" % int(n), Color("ff6a5a"), 2.5)
			_seats.event("beacon")
		"cows":
			_pop_once(what, at, "गायी मागे: %d" % int(n), Color("9ad84a"), 1.5)
			_seats.event("cows")
			_me_say("me_cows", 0.5)
		"dry":
			_hud.toast("सीएनजी संपला! Everybody out and push")
			if _tricks.pump != Vector2.INF:
				_hud.pop(at, "Pump %d m ahead" % roundi(_tricks.pump_m()), Color("4fd07a"), 3.0)
			_me_say("me_empty", 1.0, true)
			_seats.event("push")
			if not _test.is_empty():
				print("[teen chaki] out of CNG at %.1f s, pump %.0f m away, %d pushing" % [_test_clock, _tricks.pump_m(), _seats.pushers()])
		"pump":
			_hud.toast("पंपावर! Filling up…")
			_me_say("me_pump", 1.0, true)
		"filled":
			Game.play("pump", 1.0, -5.0)
			_hud.toast("टाकी फुल्ल!")
			power[Pickups.Kind.CNG] = 8.0          # and a few free bursts, to make up for it
			if n >= 20.0:
				stories.pushed = maxf(stories.get("pushed", 0.0), n)
			if not _test.is_empty():
				print("[teen chaki] filled up at %.1f s after pushing %.0f m" % [_test_clock, n])


## A note on screen for this, unless one went up for it less than `gap` seconds ago.
## What the rules did: the mama after you, fines, the towing van, puddles.
func _on_rule(what: String, at: Vector2, n: float) -> void:
	var mama: Agent = _rules.mama.agent if _rules.mama != null and is_instance_valid(_rules.mama) else null
	if not _test.is_empty() and not what.begins_with("unseen") and what != "splash":
		print("[teen chaki] rules: %s %d at %.1f s%s" % [what, n, _test_clock, (" (%s)" % ", ".join(_rules.charges)) if what in ["seen", "caught", "charge"] else ""])
	match what:
		"unseen_red":
			if randf() < 0.5:
				_me_say("me_red", 0.6)
			else:
				_crowd.remark("red")
		"unseen_footpath":
			if randf() < 0.25:
				_me_say("me_footpath", 0.8)
		"unseen_wrong":
			if randf() < 0.5:
				_me_say("me_wrong", 0.7)
			else:
				_crowd.remark("wrong")
		"seen":
			Game.play("whistle", 1.06, -1.0)
			_hud.toast("Traffic mama! Lose him in the lanes")
			if mama:
				_hud.say(mama, Banter.pick("mama_beacon" if _rules.charges.has("beacon") else "mama_seen"), 0, true)
			if has_passenger:
				temper = minf(1.0, temper + 0.03)
		"charge":
			_hud.pop(at, "+₹%d" % roundi(n), Hud.RED)
		"caught":
			_hud.pop(at, "Pulled over!", Hud.RED)
			if mama:
				_hud.say(mama, Banter.pick("mama_caught"), 0, true)
			get_tree().create_timer(1.2, false).timeout.connect(func() -> void:
				if state == State.PLAYING:
					_me_say("me_caught", 1.0, true))
		"fined":
			_charge(roundi(n))
			_hud.pop(at, "Fined ₹%d" % roundi(n), Hud.RED)
			Game.play("coins", 0.8, -6.0)
			_me_say("me_fined", 1.0, true)
			if has_passenger:
				temper = minf(1.0, temper + 0.05)
		"escaped":
			_player.josh = minf(1.0, _player.josh + 0.2)
			_hud.pop(_player.position + Vector2(0, -18), "Lost the mama!  Josh", Hud.GREEN)
			if mama and randf() < 0.6:
				_hud.say(mama, Banter.pick("mama_lost"), 0, true)
			_me_say("me_escaped", 1.0, true)
			_seats.event("near")
		"horn_fine":
			_charge(roundi(n))
			_hud.pop(_player.position + Vector2(0, -18), "No-horn zone! ₹%d" % roundi(n), Hud.RED)
			_crowd.remark("shh")
		"tow_coming":
			_hud.toast("Towing van! Move it!")
			_crowd.remark("tow_coming")
		"tow_hook":
			_hud.pop(at, "Hooking on…", Color("ffb21e"))
		"towed_up":
			_me_say("me_towed", 1.0, true)
			if n > 0.0:
				var r := _seats.seated()
				if not r.is_empty():
					_hud.say(r.pick_random(), Banter.pick("towed"), 2, true)
		"towed":
			_charge(roundi(n))
			_hud.pop(_player.position + Vector2(0, -18), "Towed! ₹%d to get it back" % roundi(n), Hud.RED)
		"tow_dodged":
			_hud.pop(_player.position + Vector2(0, -18), "Got away from the tow van!", Hud.GREEN)
			_me_say("me_tow_dodged", 0.8)
		"splash":
			if n > 0.0:
				_hud.pop(at, "छपाक!", Color("8fc8ff"))
				_seats.event("near")


## A fine, out of this ride's takings (or, on a free ride, straight out of the galla).
func _charge(rupees: int) -> void:
	if state != State.PLAYING:
		return
	fined += rupees
	if ride.is_empty() and _may_save():
		Game.add_cash(-rupees)


func _on_dog_grab(dog: Agent, side: float) -> void:
	if state != State.PLAYING:
		return
	var r := _seats.dog_grab(side)
	if r == null:
		return
	dog_grabs += 1
	var lady := Seats.is_lady(r)
	stories.dog_who = r.who
	stories.dog_lady = lady
	(dog as Crowd.Walker).carry = (Crowd.SARIS.pick_random()[1] as String) if lady else (Crowd.SHIRTS.pick_random() as String)
	(dog as Crowd.Walker).carry_t = 6.0
	_hud.pop(dog.pos, "भू!", Hud.YELLOW)
	_hud.say(r, Banter.pick("dog_lady" if lady else "dog_man"), 2, true)
	if not _test.is_empty():
		print("[teen chaki] a dog pulled %s off the %s side at %.1f s" % [r.who, "right" if side > 0.0 else "left", _test_clock])


func _on_dog_chase(dog: Agent) -> void:
	if state != State.PLAYING:
		return
	_hud.say(dog, Banter.pick("dog_chase"), 0, false)
	if not _test.is_empty():
		print("[teen chaki] a dog is after the rickshaw at %.1f s" % _test_clock)


func _pop_once(what: String, at: Vector2, text: String, col: Color, gap: float) -> void:
	if run_time < _trick_pop.get(what, -99.0) + gap:
		return
	_trick_pop[what] = run_time
	_hud.pop(at, text, col)


## Now and then on a long ride, a shower. Roads get slippery and everyone slows down.
func _weather(delta: float) -> void:
	_weather_wait -= delta
	if _weather_wait <= 0.0:
		if _rain_to > 0.0:
			_rain_to = 0.0
			_weather_wait = randf_range(220.0, 420.0)
		else:
			_rain_to = randf_range(0.65, 1.0)
			_weather_wait = randf_range(70.0, 130.0) if not _test.has("rain") else 9999.0
			_hud.toast("पाऊस आला!")
			_crowd.remark("rain")
			_me_say("me_rain", 0.8)
	_wet = move_toward(_wet, _rain_to, delta * (0.2 if _rain_to > _wet else 0.08))
	_player.wet = _wet
	_traffic.wet = _wet
	Game.rain(_wet)


func _dry() -> void:
	_wet = 0.0
	_rain_to = 0.0
	_player.wet = 0.0
	_traffic.wet = 0.0
	_traffic.drowse = 1.0
	_crowd.drowse = 1.0
	_player.free_burst = false
	_player.bursts_locked = false
	Game.rain(0.0)


func _on_jolted(s: float) -> void:
	_shake = maxf(_shake, s * 5.0)
	if state == State.PLAYING:
		_seats.bounce(s)
		_me_say("me_hole", 0.25)


## Which neighbourhood is this? It decides who is about, what they drive and what they say.
func _look_around() -> void:
	var a := city.area_at(_player.position)
	_area_next = a[0]
	_crowd.zone = city.zone_at(_player.position)
	_crowd.area = a[0]
	_seats.zone = _crowd.zone
	_seats.area = a[0]
	_traffic.zone = _crowd.zone


func _new_area() -> void:
	var now := run_time
	if _area_next == _area:
		return
	_area = _area_next
	if now - _area_seen.get(_area, -99.0) > 45.0:
		_hud.welcome(city.area_at(_player.position), Banter.WELCOME.get(_area, ""))
	_area_seen[_area] = now


## Crossing a stop line on red. Nobody stops you. Somebody mentions it.
func _watch_signals() -> void:
	city.nearest(_player.position, false, _player.level)
	var e := city.near_edge
	if e < 0 or _player.speed < 30.0:
		return
	var along := city.near_along
	city.locate(e * 2, along)
	var de := e * 2 + (1 if city.at_dir.dot(_player.agent.dir) < 0.0 else 0)
	var s := city.e_length[e] - along if de & 1 else along
	var line: Array = city.stop_lines.get(de, [])
	if not line.is_empty() and int(_line_was.x) == de and _line_was.y < line[0] and s >= line[0] and not _traffic.signal_green(line[2], line[1]):
		if not _test.is_empty():
			print("[teen chaki] jumped a red light at %.1f s" % _test_clock)
		_rules.offence("red", _player.position)
	_line_was = Vector2(de, s)


# --- camera ----------------------------------------------------------------------------------

func _fit() -> void:
	var logical := get_viewport().get_visible_rect().size
	var real := Vector2(get_window().size)
	if real.y < 10.0 or logical.y < 10.0:
		return
	_view = Vector2(ceilf(VIEW_H * logical.x / logical.y), VIEW_H)
	_unit = logical.y / VIEW_H
	# turned, the screen can show any part of the circle round its middle: draw all of that
	var side := ceilf(_view.length()) + 2.0
	_span = Vector2(side, side) if turn_map else _view
	_port.size = Vector2i(_span) + Vector2i(2, 2)
	var m := _screen.material as ShaderMaterial
	m.set_shader_parameter("world_size", Vector2(_port.size))
	m.set_shader_parameter("view_size", _view)
	m.set_shader_parameter("zoom", real.y / VIEW_H)


## The part of the world that can be on screen (all of it that might be, when the map is turned).
func _view_rect() -> Rect2:
	return Rect2(_cam - _span * 0.5, _span)


func _to_screen(p: Vector2) -> Vector2:
	return ((p - _cam).rotated(-_turn_cam) + _view * 0.5) * _unit


## The map turning with the rickshaw, or north always up. Remembered, except in test runs.
func _set_turn_map(on: bool) -> void:
	turn_map = on
	if _may_save():
		Game.set_turn_map(on)
	_fit()
	_update_camera(0.0)
	_streets.stream(_view_rect(), true)
	_hud.toast("The map turns with you" if on else "North stays up")


func _update_camera(delta: float) -> void:
	var v := _player.agent.vel
	var want := Vector2(clampf(v.x * 0.78, -175.0, 175.0), clampf(v.y * 0.66, -125.0, 125.0))
	if state == State.TITLE:
		want = Vector2(-_view.x * 0.17, 0.0)       # keep the rickshaw clear of the menu
	if turn_map and state != State.TITLE:
		# the world comes round slowly to where the rickshaw points: a quick swerve hardly moves it, and
		# standing still or crawling it stays put
		var fast := absf(_player.speed)
		var aim := _player.rotation + PI / 2.0
		if delta <= 0.0:
			_turn_cam = aim
		elif fast > 20.0:
			var step := angle_difference(_turn_cam, aim) * (1.0 - exp(-TURN_EASE * clampf(fast / 120.0, 0.35, 1.0) * delta))
			_turn_cam += clampf(step, -TURN_MOST * delta, TURN_MOST * delta)
		_turn_cam = wrapf(_turn_cam, -PI, PI)
		# and the rickshaw sits low on the screen, lower the faster it goes, with the road ahead above it
		want = Vector2(0.0, -1.0).rotated(_turn_cam) * clampf(50.0 + fast * 0.42, 50.0, 140.0)
	else:
		_turn_cam = 0.0
	_look = _look.lerp(want, 1.0 - exp(-2.6 * delta)) if delta > 0.0 else want
	_cam = _player.position + _look
	if _shake > 0.05:
		_cam += Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
		_shake *= exp(-9.0 * delta)
	_cam = _cam.clamp(_span * 0.5 + Vector2(30, 30), city.size - _span * 0.5 - Vector2(30, 30))
	var corner := _cam - _span * 0.5
	var whole := corner.floor()
	_port.canvas_transform = Transform2D(0.0, -whole)
	var m := _screen.material as ShaderMaterial
	m.set_shader_parameter("center", _cam - whole)
	m.set_shader_parameter("turn", _turn_cam)
	_hud.turn = _turn_cam
	m.set_shader_parameter("heat", _heat)
	m.set_shader_parameter("wet", _wet)
	m.set_shader_parameter("drowse", clampf((1.0 - _traffic.drowse) / 0.7, 0.0, 1.0))
	_streets.riding = _player.level == 1
	_streets.set_camera(_cam, _player.position)
	var r := _view_rect()
	_marks.view = r
	_traffic.view = r
	_crowd.view = r
	_trains.view = r
	_trains.cam = _cam
	_stalls.view = r
	_pickups.view = r
	_seats.view = r
	_luggage.view = r
	_spit.view = r
	_tricks.view = r
	_rules.view = r


# --- per frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if state == State.PAUSED:
		return
	# a really good flight goes by in slow motion
	Engine.time_scale = _base_scale * (0.35 if Time.get_ticks_msec() < _slow_end and state == State.PLAYING else 1.0)
	if state == State.LOADING:
		# let the card appear before the heavy work of setting off
		_loading += 1
		if _loading > 2 and (ride.is_empty() or city.goal_ready()):
			_set_off()
		return
	_frames += 1
	if delta > 0.0205 * Engine.time_scale:
		_slow_frames += 1
	_heat = lerpf(_heat, 1.0 if _player.boosting else 0.0, 1.0 - exp(-6.0 * delta))
	_update_camera(delta)
	_streets.stream(_view_rect())
	_engine_sound()
	if _measuring and city.goal_ready():
		_measuring = false
		city.locate(int(_hud.pick_from[3]) * 2, _hud.pick_from[4])
		var path := city.route_from(city.at_point, Vector2.ZERO)
		var own := _own_ride(_hud.pick_from, _hud.pick_to)
		_hud.measured(path, city.route_length / 10000.0, _par(path) * MEDAL[0], Game.best(own.key))
	if state == State.PLAYING or state == State.COUNT:
		_talk_wait -= delta
		_area_wait -= delta
		if _area_wait <= 0.0:
			_area_wait = 1.2
			_look_around()
			if state == State.PLAYING:
				_new_area()
		_route_wait -= delta
		if _route_wait <= 0.0 and city.goal_ready():
			_route_wait = 0.35 if _hud.big_map == 0 else 1.0
			_route = city.route_from(_player.position, _player.agent.dir, SIGHT if _hud.big_map == 0 else 1e9, _player.level)
			_marks.route = _route
			_marks.route_lift = city.route_lift
			_pickups.route = _route
			_seats.ahead = _route if not ride.is_empty() else PackedVector2Array()
			_rules.route = _seats.ahead
			_seats.left = city.route_length
			_hud.route = _route
			_hud.left_m = city.route_length / 10.0
		elif city.goal_edge < 0:
			_marks.route = PackedVector2Array()
			_hud.route = PackedVector2Array()
		_hud.free_ride = ride.is_empty()
		_hud.run_time = run_time
		_hud.goals = goals
		_hud.kmh = _player.speed * 0.36
		_hud.josh = _player.josh
		_hud.condition = _player.condition
		_hud.boosting = _player.boosting
		_hud.me = _player.position
		_hud.my_angle = _player.rotation
		_hud.fares = {"near": near, "bumps": bumps, "footpath": footpath}
		_hud.has_passenger = has_passenger
		_passenger.pos = _player.position - _player.agent.dir * 8.0
		_hud.temper = temper
		_hud.pressure = pressure
		_hud.power = power
		_hud.chai_left = chai_left
		_hud.meter = meter
		_hud.shared = shared + perks
		_hud.fined = fined
		_hud.spits = spits
		_hud.crackers = crackers
		_hud.pump_m = _tricks.pump_m() if _tricks.empty else -2.0
		_hud.pump_dir = (_tricks.pump - _player.position).angle() if _tricks.pump != Vector2.INF else 0.0
		_hud.filling = _tricks.filling / Tricks.FILL
		if city.near_edge >= 0 and _player.surface != City.Surface.DIRT:
			city.nearest(_player.position, false, _player.level)
			var n := city.road_name(city.near_edge)
			if city.highway.has(city.near_edge):
				n = [(n[0] if n[0] != "" else "Bypass") + "  ·  NH 48", n[1] if n[1] != "" else "राष्ट्रीय महामार्ग ४८"]
			if n[0] != "" or n[1] != "":
				_hud.street = n
		_hud.grade = _player.grade if absf(_player.speed) > 20.0 else 0.0


func _engine_sound() -> void:
	if state == State.TITLE or state == State.DONE or state == State.LOADING:
		Game.engine(0.8, -26.0)
		Game.horn(false)
		return
	var v := absf(_player.speed) / Player.TOP
	var gas := Input.get_action_strength("accelerate") if _player.active else 0.0
	if _player.auto:
		gas = maxf(_player.auto_gas, 0.0)
	var strain := clampf(_player.grade * 12.0, 0.0, 1.0) * gas          # labouring up a hill
	# up through the four gears: the note climbs, drops at each change, and climbs again
	var rev := 0.8 + 0.9 * minf(_player.rpm, 1.4) + 0.1 * _player.gear
	if _player.speed < 0.0:
		rev = 0.8 + v * 2.2                                               # reverse: one low gear, whining
	var lift := 4.0 if _player.shifting else 0.0
	if _player.out_of_gas:
		Game.engine(0.6, -60.0)
	else:
		Game.engine(rev + gas * 0.12 + (0.25 if _player.boosting else 0.0) - strain * 0.12 - (0.10 if _player.shifting else 0.0),
			-15.0 + gas * 3.5 + v * 2.0 + strain * 3.0 - lift)
	Game.horn(_player.honking)
	if _player.honking and not _horn_was and not _tricks.empty:
		_traffic.hear_horn(power.has(Pickups.Kind.HORN))
		_crowd.hear_horn()
		_rules.honked()
	_horn_was = _player.honking
	_marks.horn_from = _player.agent if _player.honking else null


func _physics_process(delta: float) -> void:
	chain_left -= delta
	_seats.live = state == State.PLAYING
	_tricks.live = state == State.PLAYING
	_rules.live = state == State.PLAYING
	_crowd.live = state == State.PLAYING
	if state == State.COUNT and _streets.waiting(_view_rect()):
		_hud.count = "…"                   # in a browser: the city round you is still coming over the network
	elif state == State.COUNT:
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
			_me_say("me_start", 0.8)
	elif state == State.PLAYING:
		run_time += delta
		top_speed = maxf(top_speed, _player.speed)
		_skid_marks()
		_watch_signals()
		_remarks(delta)
		_roadside(delta)
		if state != State.PLAYING:
			return
		_seats.shouting = Input.is_action_pressed("shout") or _test.has("shout")
		_odometer()
		if not ride.is_empty():
			var rel := _player.position - _marks.goal_point
			if absf(rel.dot(_marks.goal_dir)) < 20.0 and absf(rel.cross(_marks.goal_dir)) < _marks.goal_half + 14.0:
				if _seats.main_aboard():
					_finish(true)
				elif run_time > _wait_told:
					_wait_told = run_time + 4.0
					_hud.toast("Wait for %s!" % _seats.main_rider().who)
		# nobody may leave the map
		var p := _player.position
		var inside := p.clamp(Vector2(90, 90), city.size - Vector2(90, 90))
		if p != inside:
			_player.linear_velocity += (inside - p) * 4.0
	if _test.has("auto"):
		_auto_drive(delta)
	if not _test.is_empty():
		_run_test(delta)


func _remarks(delta: float) -> void:
	if _player.boosting:
		_me_say("me_josh", delta * 0.6)
	elif _player.surface == City.Surface.DIRT and _player.speed > 60.0:
		_me_say("me_dirt", delta * 0.25)
	_jam = _jam + delta if absf(_player.speed) < 12.0 else 0.0
	if _jam > 5.0:
		_me_say("me_jam", delta * 0.4)
	elif not ride.is_empty() and run_time > goals[2]:
		_me_say("me_late", delta * 0.06)


## Brakes stamped on at speed: the wheels lock and the tyres scream.
func _on_locked_up() -> void:
	if Time.get_ticks_msec() - _screech_at > 900:
		_screech_at = Time.get_ticks_msec()
		Game.play("screech", randf_range(0.92, 1.08), -8.0)


func _skid_marks() -> void:
	var d := _player.agent.dir
	var n := Vector2(-d.y, d.x)
	var slip := absf(_player.linear_velocity.dot(n))
	for k in 2:
		var at := _player.position - d * 8.0 + n * (6.0 if k else -6.0)
		if (slip > 38.0 or _player.skidding) and _player.surface != City.Surface.DIRT:
			if _last_skid[k] != Vector2.INF:
				if _player.level == 0:
					_marks.skid(_last_skid[k], at, _player.skidding)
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
			_hud.big_map = 0
			_route_wait = 0.0
		elif state == State.TITLE and _hud.picking:
			_show_title()
		elif state == State.PLAYING or state == State.PAUSED:
			_set_paused(state == State.PLAYING)
	elif event.is_action_pressed("kick") and state == State.PLAYING:
		_kick()
	elif event.is_action_pressed("spit") and state == State.PLAYING:
		_spit_now()
	elif event.is_action_pressed("crackers") and state == State.PLAYING:
		_drop_crackers()
	elif event.is_action_pressed("signal") and state == State.PLAYING:
		_signal()
	elif event.is_action_pressed("restart") and (state == State.PLAYING or state == State.DONE):
		_begin(ride)
	elif event.is_action_pressed("map") and state == State.PLAYING:
		_hud.big_map = (_hud.big_map + 1) % 3
		_route_wait = 0.0
	elif event.is_action_pressed("turn_map"):
		_set_turn_map(not turn_map)
		if state == State.PAUSED:
			_hud.show_pause(turn_map)
	elif event.is_action_pressed("names"):
		_hud.show_names = not _hud.show_names
		_hud.toast("Place names on" if _hud.show_names else "Place names off")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == State.PLAYING and _test.is_empty():
		_set_paused(true)


func _exit_tree() -> void:
	_seats.clear()                       # college boys point at each other: break that, or they never go
	_streets.stop()
	city.stop()
	Game.shutdown()


# --- passengers, fares, pan masala -----------------------------------------------------------

## Test runs never write the save file, unless told to with --save.
func _may_save() -> bool:
	return _test.is_empty() or _test.has("save")


## The meter: Pune rates, give or take. km: distance driven.
func _fare(km: float) -> int:
	return 26 + roundi(maxf(0.0, km - 1.5) * 17.0)


func _odometer() -> void:
	var p := _player.position
	if _odo_last != Vector2.INF:
		odo += minf(p.distance_to(_odo_last), 40.0)
	_odo_last = p
	if not ride.is_empty():
		meter = _fare(odo / 10000.0)


func _spit_now() -> void:
	if spits <= 0:
		_me_say("me_dry", 1.0, true)
		_hud.toast("No pan masala left. Look for a pouch")
		return
	spits -= 1
	_spit.fire()
	_me_say("me_spit", 0.6, true)


func _street_here(p: Vector2) -> String:
	city.nearest(p, false, 0)
	if city.near_edge >= 0:
		var n := city.road_name(city.near_edge)
		if n[0] != "":
			return n[0]
	var a := city.area_at(p)
	return a[0] if a[0] != "" else "the road"


func _on_got_in(r: Seats.Rider) -> void:
	carried += 1
	most_aboard = maxi(most_aboard, _seats.aboard())
	_hud.pop(_player.position, "+1  %s  ₹%d" % [r.to_name, r.fare], r.pin)
	if r.beat:
		rivals_won += 1
		if r.beat_cab:
			cabs_won += 1
		_hud.pop(_player.position + Vector2(0, -18), "Beat the SurgeCab!" if r.beat_cab else "Beat the rival!", Hud.GREEN)
	if not _test.is_empty():
		print("[teen chaki] %s got in at %.1f s, for %s, ₹%d (%d aboard)" % [r.who, _test_clock, r.to_name, r.fare, _seats.aboard()])


func _on_hurled(r: Seats.Rider, guess_m: float) -> void:
	hurls += 1
	if r.main:
		temper = minf(1.0, temper + 0.12)
	var now := Time.get_ticks_msec()
	if guess_m >= 9.0 and now > _slow_next and state == State.PLAYING:
		_slow_end = now + int(clampf(guess_m * 110.0, 900.0, 2200.0))
		_slow_next = _slow_end + 6000
	if not _test.is_empty():
		print("[teen chaki] %s thrown out at %.1f s, good for about %.1f m" % [r.who, _test_clock, guess_m])


func _on_landed(r: Seats.Rider, m: float) -> void:
	var street := _street_here(r.pos)
	flights.append([m, r.who, street])
	if not _test.is_empty():
		print("[teen chaki] %s landed %.1f m away, on %s" % [r.who, m, street])
	if m < 3.0:
		return                            # a hop is not news
	var rank := Game.record_flight(m, r.who, street, _may_save())
	if Time.get_ticks_msec() < _banner_until and m <= _banner_m:
		return                            # a longer one from the same crash is up there already
	_banner_m = m
	_banner_until = Time.get_ticks_msec() + 2600
	var wow: String = ["अरे बाप रे!", "उडाले!", "बघा, बघा!", "ऐतिहासिक!", "विमानतळ इथे नाही!", "काय उडी आहे!"].pick_random()
	_hud.banner(wow, "%s flew %.1f m!" % [r.who, m], "NEW RECORD" if rank == 0 else ("No. %d of all time" % (rank + 1) if rank > 0 else ""))
	_shake = maxf(_shake, 2.0)


func _on_got_out(r: Seats.Rider, paid: int) -> void:
	if r.main:
		return
	if paid > 0:
		shared += paid - r.extra
		perks += r.extra
		dropped += 1
		Game.play("coins", 1.0, -4.0)
		_hud.pop(r.pos, "₹%d" % paid, Hud.GREEN)
		if ride.is_empty() and _may_save():
			Game.add_cash(paid)              # a free ride never ends, so it goes straight in the galla
	else:
		_hud.pop(r.pos, "No fare!", Hud.RED)
	if r.note != "":
		_hud.pop(r.pos + Vector2(0, 16), r.note, Hud.GREEN if r.extra > 0 else Color("ffb08a"))
	_remember(r)
	if not _test.is_empty():
		print("[teen chaki] %s got out at %.1f s and paid ₹%d (%s%s) %s" % [r.who, _test_clock, paid, Quirks.Kind.keys()[r.quirk], ("" if r.bag == 0 else ", " + Quirks.Bag.keys()[r.bag]), r.note])


## What a passenger's quirk came to, for tomorrow's paper.
func _remember(r: Seats.Rider) -> void:
	match r.quirk:
		Quirks.Kind.GROOM:
			stories["groom"] = "late" if r.late else "on time"
		Quirks.Kind.TOURIST:
			stories["views"] = maxf(stories.get("views", 0.0), r.views)
		Quirks.Kind.AAJI:
			if r.cut == 0 and r.flights == 0:
				stories["blessed"] = true
			elif r.fare - r.cut <= 10:
				stories["docked"] = maxi(5, r.fare - r.cut)
		Quirks.Kind.SLEEPER:
			if r.missed:
				stories["slept"] = _street_here(r.pos)
		Quirks.Kind.BOYS:
			stories["thrills"] = maxf(stories.get("thrills", 0.0), r.hype)
	if r.bag == Quirks.Bag.CHICKENS and r.spilled:
		stories["chickens"] = r.bag_lost + r.bag_loose


func _on_swept(v: Vehicle) -> void:
	sweeps += 1
	_shake = maxf(_shake, 2.0)
	if not _test.is_empty():
		print("[teen chaki] the sofa swept a %s at %.1f s" % [Agent.Kind.keys()[v.agent.kind], _test_clock])


func _on_spilled(r: Seats.Rider, bag: int, n: int) -> void:
	stories["spill_%d" % bag] = _street_here(_player.position)
	if not _test.is_empty():
		print("[teen chaki] %d %s out on the road at %.1f s" % [n, "onions" if bag == Quirks.Bag.ONIONS else "chickens", _test_clock])


func _on_sofa_off(r: Seats.Rider) -> void:
	stories["sofa_off"] = _street_here(_player.position)
	_shake = maxf(_shake, 4.0)
	if not _test.is_empty():
		print("[teen chaki] the sofa came off at %.1f s" % _test_clock)


func _on_lost(r: Seats.Rider) -> void:
	lost_riders += 1
	if r.main and state == State.PLAYING:
		left_behind = true
		_finish(false)
	else:
		_hud.pop(r.pos, "%s gave up. No fare" % r.who, Hud.RED)


func _on_rival_took(r: Seats.Rider) -> void:
	rivals_lost += 1
	var cab: bool = r.rival != null and is_instance_valid(r.rival) and r.rival.cab
	if cab:
		cabs_lost += 1
	_hud.pop(r.pos, "SurgeCab took your fare!" if cab else "Rival took your fare!", Hud.RED)
	_me_say("me_cab_lost" if cab else "me_rival_lost", 1.0, true)
	if not _test.is_empty():
		print("[teen chaki] a rival took %s at %.1f s" % [r.who, _test_clock])


func _on_spat(v: Vehicle) -> void:
	if v.agent.kind == Agent.Kind.MAMA:
		_rules.mama_hit("spit")
	spat_hits.append(v.agent.kind)
	_seats.event("spit")
	_hud.pop(v.position, "पचक!", Hud.RED)
	if has_passenger and randf() < 0.3:
		_yell("pass_kick", 1.0)
	if not _test.is_empty():
		print("[teen chaki] spat on a %s at %.1f s" % [Agent.Kind.keys()[v.agent.kind], _test_clock])


## Tomorrow's front page of the Pune Pipani, about what you did on this ride. The biggest story leads.
func _paper(ok: bool, best: Array) -> Dictionary:
	var to: String = ride.get("to", "Pune")
	var from: String = ride.get("from", "Pune")
	var here := _street_here(_player.position)
	var words: Array[String] = ["NO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN"]
	var s: Array = []          # [weight, kicker, headline, subhead, photo]
	if not best.is_empty() and best[0] >= 4.0:
		s.append([best[0] * 3.0, "पुण्यात खळबळ!", "%s FLIES %.1f METRES ON %s" % [str(best[1]).to_upper(), best[0], str(best[2]).to_upper()],
			"Lands, dusts off, runs after rickshaw. \"I had already paid,\" says %s." % best[1], "fly"])
	if most_aboard >= 4:
		s.append([most_aboard * 5.0, "धक्कादायक!", "%s PASSENGERS IN A THREE-SEATER" % words[mini(most_aboard, 7)],
			"Driver: \"There was room on the roof.\" RTO 'looking into it'.", "crowd"])
	if hurls >= 3:
		s.append([hurls * 4.0, "विशेष बातमी", "%d PASSENGERS LEAVE RICKSHAW MID-RIDE" % hurls,
			"\"It is a shared rickshaw,\" says driver. \"They share the road too.\"", "fly"])
	if not spat_hits.is_empty():
		var bus := Agent.Kind.BUS in spat_hits
		s.append([6.0 + spat_hits.size() * 3.0, "लाल रंग!", "RICKSHAW SPITS AT CITY BUS, BUS SPEECHLESS" if bus else "%d VEHICLES TURN RED ON %s" % [spat_hits.size(), here.to_upper()],
			"Pan masala blamed. Car washes report record day.", "spit"])
	if kicks >= 3:
		s.append([kicks * 3.0, "रस्त्यावर राडा", "DRIVER KICKS %d VEHICLES ON WAY TO %s" % [kicks, to.to_upper()], "Calls it 'traffic management'. Union to discuss.", "plain"])
	if left_behind:
		s.append([40.0, "पुण्यात खळबळ!", "PASSENGER LEFT BEHIND, STILL RUNNING", "Last seen heading for %s on foot. \"Faster than the rickshaw,\" say witnesses." % to, "fly"])
	elif walked_out:
		s.append([38.0, "धक्कादायक!", "PASSENGER WALKS OUT, CALLS IT 'SAFER'", "Pays nothing. Driver: \"Her loss.\"", "plain"])
	elif not ok:
		s.append([35.0, "दुर्घटना", "RICKSHAW GIVES UP NEAR %s" % here.to_upper(), "Driver blames potholes, the corporation, and the passenger.", "plain"])
	if ok and run_time <= goals[0]:
		s.append([14.0, "विक्रम!", "%s TO %s IN %s" % [from.to_upper(), to.to_upper(), Hud.clock(run_time)], "\"Impossible,\" says every map app. Driver: \"Shortcut.\"", "plain"])
	if near >= 12:
		s.append([near * 0.8, "थोडक्यात वाचले", "%d NEAR MISSES, ZERO SCRATCHES*" % near, "*Some scratches.", "plain"])
	if footpath >= 3:
		s.append([footpath * 3.0, "पुन्हा एकदा", "FOOTPATH USED AS ROAD, AGAIN", "%d pedestrians moved. Driver: \"It was empty. Mostly.\"" % footpath, "plain"])
	if stops >= 2:
		s.append([stops * 4.0, "चहा पुराण", "DRIVER STOPS %d TIMES MID-RIDE" % stops, "For tea, vada pav and 'other reasons'. Passenger not surprised.", "plain"])
	if rivals_lost > 0:
		s.append([rivals_lost * 7.0, "स्टँडवर वाद", "RIVAL STAND STEALS %d FARE%s" % [rivals_lost, "S" if rivals_lost > 1 else ""], "\"Next time,\" vows driver.", "plain"])
	if rivals_won > 0:
		s.append([rivals_won * 6.0, "स्टँडवर वाद", "FARE SNATCHED FROM RIVAL'S NOSE", "Rival: \"I saw her first.\" Driver: \"I stopped first.\"", "crowd"])
	if slaps > 0:
		s.append([slaps * 6.0, "हात की सलाम?", "HANGER-ON SLAPS %d SCOOTER RIDER%s" % [slaps, "S" if slaps > 1 else ""], "\"I was only holding on,\" he says.", "crowd"])
	# the passengers' own stories
	if stories.has("groom"):
		if stories.groom == "on time":
			s.append([26.0, "शुभमंगल!", "GROOM ARRIVES BY RICKSHAW, ON TIME, SLIGHTLY DUSTY", "Bride's family 'relieved'. Driver invited to the lunch.", "groom"])
		else:
			s.append([30.0, "मुहूर्त हुकला", "GROOM LATE FOR OWN WEDDING, BLAMES RICKSHAW", "Guests ate first. \"Traditional,\" says priest.", "groom"])
	if stories.get("views", 0.0) >= 30000.0:
		s.append([12.0 + stories.views / 8000.0, "व्हायरल!", "TOURIST'S RICKSHAW VIDEO HITS %s VIEWS" % Quirks.views_text(stories.views).to_upper(), "\"Incredible,\" says tourist. Tourist's mother 'has not been shown'.", "plain"])
	if stories.has("spill_%d" % Quirks.Bag.ONIONS):
		s.append([16.0, "बाजारभाव", "ONIONS ROLL ACROSS %s, PRICES FALL" % str(stories["spill_%d" % Quirks.Bag.ONIONS]).to_upper(), "Traders blame a rickshaw. Rickshaw blames the onions.", "onions"])
	if stories.has("spill_%d" % Quirks.Bag.CHICKENS):
		var gone: int = stories.get("chickens", 0)
		s.append([18.0, "कोकोको!", ("CHICKENS LOOSE ON %s, %d STILL AT LARGE" % [str(stories["spill_%d" % Quirks.Bag.CHICKENS]).to_upper(), gone]) if gone > 0 else "EVERY CHICKEN RECAPTURED BY RICKSHAW DRIVER",
			"Police 'monitoring the situation'." if gone > 0 else "\"I drove very slowly,\" he says. \"For once.\"", "chickens"])
	if stories.has("sofa_off"):
		s.append([28.0, "रस्त्यावर संसार", "SOFA LEFT ON %s, OWNER SITTING ON IT" % str(stories.sofa_off).to_upper(), "\"I am not moving,\" he says. Traffic goes round.", "sofa"])
	elif sweeps >= 2:
		s.append([sweeps * 6.0, "शिफ्टिंग", "SOFA ON RICKSHAW ROOF SWEEPS %d VEHICLES ASIDE" % sweeps, "\"It was tied on,\" says owner. \"Mostly.\"", "sofa"])
	if stories.has("slept"):
		s.append([15.0, "झोपेचा प्रवास", "MAN SLEEPS THROUGH STOP, WAKES UP ON %s" % str(stories.slept).to_upper(), "\"Nobody honked,\" he says. Pune finds this hard to believe.", "plain"])
	if stories.has("blessed"):
		s.append([9.0, "आशीर्वाद", "AAJI BLESSES RICKSHAW DRIVER", "\"A good boy,\" she says. Driver's mother informed.", "plain"])
	elif stories.has("docked"):
		s.append([13.0, "घासाघीस", "AAJI HAGGLES FARE DOWN TO ₹%d" % stories.docked, "\"He drove like a lunatic,\" she says. \"So.\"", "plain"])
	# Phase C: the tricks, and what the pick-ups did
	var tk := _tricks
	if tk.tilt_best >= 10.0:
		s.append([10.0 + tk.tilt_best * 0.5, "स्टंट!", "RICKSHAW DRIVES %d METRES ON TWO WHEELS ON %s" % [roundi(tk.tilt_best), tk.tilt_street.to_upper()],
			"\"The third wheel was resting,\" says driver.", "tilt"])
	if tk.uturns > 0:
		s.append([12.0 + tk.uturns * 5.0, "फिल्मी!", ("HANDBRAKE U-TURN AT %s CHOWK" % str(stories.uturn_at).to_upper()) if stories.has("uturn_at") else "RICKSHAW TURNS ROUND IN ITS OWN LENGTH",
			"One passenger carries on in the old direction. \"He wanted to go back,\" says driver.", "fly"])
	if tk.landed_all > 0:
		s.append([14.0 + tk.landed_all * 6.0, "चमत्कार!", "WHOLE RICKSHAW-LOAD GOES UP OVER SPEED BREAKER, ALL LAND IN THEIR SEATS",
			"Gymnastics federation 'watching closely'.", "crowd"])
	if stories.has("pushed"):
		s.append([22.0 + stories.pushed / 20.0, "सीएनजी संपला", "PASSENGERS PUSH RICKSHAW %d METRES TO PUMP" % roundi(stories.pushed),
			"\"The fare should be less,\" says one. Driver: \"The exercise is free.\"", "push"])
	if tk.swerved >= 3:
		s.append([minf(tk.swerved * 3.0, 30.0), "फटाके!", ("RIVAL RICKSHAWS SCATTER AS FIRE-CRACKERS GO OFF ON %s" % here.to_upper()) if tk.rivals_scared > 0 else "%d VEHICLES DANCE AS FIRE-CRACKERS GO OFF IN ROAD" % tk.swerved,
			"It is not Diwali. Police 'checking the calendar'.", "plain"])
	if tk.dancers >= 6:
		s.append([minf(tk.dancers * 1.2, 30.0), "मिरवणूक!", "%d DANCE IN THE ROAD AS RICKSHAW PLAYS DHOL-TASHA" % tk.dancers,
			"Traffic stops. Nobody minds. \"It is not even Ganpati,\" says one.", "crowd"])
	if tk.pulled >= 5:
		s.append([minf(tk.pulled * 1.5, 26.0), "लाल दिवा", "FAKE VIP IN RICKSHAW: %d VEHICLES PULL OVER" % tk.pulled,
			"\"He waved like a minister,\" says a bus driver. RTO 'very interested'.", "plain"])
	if tk.cows >= 3:
		s.append([minf(tk.cows * 5.0, 30.0), "गोमाता", "%s COWS FOLLOW RICKSHAW ACROSS %s" % [words[mini(tk.cows, 7)], here.to_upper()],
			"Bundle of grass blamed. Traffic behind 'could not overtake, did not try'.", "plain"])
	if tk.baffled >= 4:
		s.append([minf(tk.baffled * 2.0, 22.0), "हाताची भाषा", "DRIVER'S HAND SIGNAL CONFUSES %d MOTORISTS" % tk.baffled, "\"It meant left,\" he says. \"Or stop. Or hello.\"", "plain"])
	# Phase D: the mama, the patya, dogs, cabs and buses
	var rl := _rules
	if rl.escapes > 0:
		s.append([18.0 + rl.escapes * 6.0, "पाठलाग!", "RICKSHAW LOSES TRAFFIC POLICE IN %s" % rl.escape_street.to_upper(),
			"\"I was only taking a short cut,\" says driver. Police 'have the number'.", "escape"])
	if rl.caught > 0:
		var why := PackedStringArray()
		for k: String in rl.last_charges:
			if not Rules.CHARGES[k].to_upper() in why:
				why.append(Rules.CHARGES[k].to_upper())
		s.append([16.0 + rl.caught * 8.0, "दंड!", "RICKSHAW DRIVER FINED FOR %s" % " AND ".join(why) if not why.is_empty() else "RICKSHAW DRIVER FINED, AGAIN",
			"\"The signal was orange,\" he says. \"From one side.\"", "mama"])
	if rl.towed > 0:
		var words2: Array[String] = ["NO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX"]
		if rl.towed_aboard > 0:
			s.append([34.0, "टोइंग!", "RICKSHAW TOWED AWAY WITH %s PASSENGER%s INSIDE" % [words2[mini(rl.towed_aboard, 6)], "S" if rl.towed_aboard > 1 else ""],
				"\"We were only waiting five minutes,\" says one. ₹%d to get it back." % Rules.TOW_FINE, "tow"])
		else:
			s.append([20.0, "टोइंग!", "RICKSHAW TOWED FROM NO-PARKING", "Driver 'was just buying vada pav'. ₹%d to get it back." % Rules.TOW_FINE, "tow"])
	elif rl.tow_dodged > 0:
		s.append([9.0, "थोडक्यात", "RICKSHAW ESCAPES TOWING VAN BY A HOOK'S LENGTH", "Towing staff 'will be back'.", "tow"])
	if rl.horn_fines > 0:
		s.append([10.0 + rl.horn_fines * 5.0, "शांतता!", "DRIVER HONKS OUTSIDE %s, PAYS ₹%d" % [rl.horn_place.to_upper(), rl.horn_fines * Rules.HORN_FINE],
			"\"It was a friendly honk,\" he says.", "plain"])
	if rl.splashed >= 3:
		s.append([minf(rl.splashed * 3.0, 30.0), "पावसाळा", "%d PEDESTRIANS SPLASHED ON %s" % [rl.splashed, rl.splash_street.to_upper()],
			"Dry cleaners thank rickshaw. Pedestrians do not.", "splash"])
	if dog_grabs > 0:
		s.append([22.0 + dog_grabs * 6.0, "भू! भू!", ("STRAY DOG PULLS %s OUT OF RICKSHAW BY DUPATTA" % str(stories.dog_who).to_upper()) if stories.get("dog_lady", false) else "STRAY DOG TAKES PASSENGER'S SHIRT, AND PASSENGER",
			"Dog 'not available for comment'. Dupatta still missing.", "dog"])
	if cabs_lost > 0:
		s.append([cabs_lost * 8.0, "ॲप विरुद्ध मीटर", "SURGECAB TAKES %d FARE%s FROM UNDER RICKSHAW'S NOSE" % [cabs_lost, "S" if cabs_lost > 1 else ""],
			"\"Two-point-four times the fare,\" says passenger. \"But it had AC.\"", "cab"])
	if cabs_won > 0:
		s.append([cabs_won * 8.0, "ॲप विरुद्ध मीटर", "RICKSHAW BEATS APP CAB TO FARE", "Cab driver 'still looking for the pickup point'.", "cab"])
	if bus_shoves >= 1:
		s.append([bus_shoves * 7.0, "बस थांबा", "CITY BUS SHOVES RICKSHAW ASIDE AT ITS STOP%s" % ("" if bus_shoves == 1 else ", %d TIMES" % bus_shoves),
			"\"Everywhere is a bus stop,\" says the conductor.", "bus"])
	if rl.wrong_m >= 100.0:
		s.append([8.0 + rl.wrong_m / 40.0, "उलटा प्रवास", "RICKSHAW DRIVES %d METRES THE WRONG WAY%s" % [roundi(rl.wrong_m), (" DOWN " + rl.wrong_street.to_upper()) if rl.wrong_street != "" else ""],
			"\"It is one-way,\" he agrees. \"I was going one way.\"", "plain"])
	if stories.get("thrills", 0.0) >= 0.7:
		s.append([10.0, "कॉलेज कट्टा", "COLLEGE BOYS RATE RICKSHAW 'BETTER THAN ANY RIDE AT THE JATRA'", "Lectures missed: two. Regrets: none.", "crowd"])
	s.append([1.0, "पुणे", "RICKSHAW RIDE ENDS WITHOUT INCIDENT", "Readers disappointed. Editor considers resigning.", "plain"])
	s.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var top: Array = s[0]
	var items: Array = []
	for i in range(1, mini(s.size(), 3)):
		items.append([s[i][2], s[i][3]])
	var when := Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) + 86400)
	var days: Array[String] = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
	var months: Array[String] = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
	var caption := {"fly": "%s, airborne. Photo: a reader." % (best[1] if not best.is_empty() else "A passenger"), "crowd": "The rickshaw in question. Count the legs.",
		"spit": "The scene of the spitting.", "plain": "The rickshaw in question.", "groom": "The groom, in the rickshaw. Pheta: his own.",
		"onions": "The scene, after. Onions: everybody's now.", "chickens": "One of the chickens, refusing to comment.", "sofa": "The sofa in question.",
		"tilt": "Two wheels. The third: resting.", "push": "The passengers, at work.", "mama": "The fine being written. Driver, left, regretting.",
		"escape": "The rickshaw, leaving. Police, far left, still on the phone.",
		"tow": "The rickshaw, leaving without its driver.", "splash": "A pedestrian, moments after.", "dog": "The accused, with the dupatta.",
		"cab": "The app cab in question. Rating: falling.", "bus": "The bus stop, which is wherever the bus stops."}
	var look: ImageTexture = null
	var m := _seats.main_rider()
	if m != null:
		look = m.looks[3]
	return {"date": "%s, %d %s" % [days[when.weekday], when.day, months[when.month - 1]], "kicker": top[1], "head": top[2], "deck": top[3],
		"photo": top[4], "caption": caption[top[4]], "items": items, "look": look}


# --- tests -----------------------------------------------------------------------------------

## A stand-in driver: follows the route, dodging with the same eyes the traffic uses.
func _auto_drive(delta: float) -> void:
	_player.auto = true
	if state != State.PLAYING or _route.size() < 2:
		_player.auto_gas = 0.0
		return
	if _test.has("stops") and _auto_stall(delta):
		return
	var ahead := 34.0 + maxf(0.0, _player.speed) * 0.42
	# the point that far along the route
	var pts := _route
	var target := pts[pts.size() - 1]
	var walked := -pts[0].distance_to(_player.position) * 0.3
	var bend := 0.0
	for i in range(1, pts.size()):
		var d := pts[i - 1].distance_to(pts[i])
		# corners coming up: braking takes longer than it used to, so look further for them
		if i + 1 < pts.size() and walked < 210.0:
			bend = maxf(bend, absf((pts[i] - pts[i - 1]).angle_to(pts[i + 1] - pts[i])) * clampf(1.4 - walked / 210.0, 0.3, 1.0))
		if walked + d >= ahead and target == pts[pts.size() - 1]:
			target = pts[i - 1].lerp(pts[i], clampf((ahead - walked) / maxf(d, 0.1), 0.0, 1.0))
		walked += d
		if walked > 330.0:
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
	if _tricks.empty and _tricks.pump.distance_to(_player.position) < 140.0:
		aim = _tricks.pump                # pull in at the pump
	var turn := angle_difference(_player.rotation, (aim - _player.position).angle())
	_player.auto_turn = clampf(turn * 2.6, -1.0, 1.0)
	_player.auto_josh = Input.is_action_pressed("josh")
	var pace := clampf(45.0 + (_traffic._free[best] - 4.0) * 1.5 + maxf(0.0, _traffic._lead[best]) * 0.4, 0.0, 205.0)
	pace = minf(pace, lerpf(190.0, 62.0, clampf(bend / 1.1, 0.0, 1.0)))
	if _tricks.empty and _tricks.pump.distance_to(_player.position) < 140.0:
		pace = clampf(_tricks.pump.distance_to(_player.position) - 20.0, 0.0, 60.0)
	_player.auto_gas = 1.0 if _player.speed < pace else (-1.0 if _player.speed > pace + 18.0 else 0.0)
	_player.auto_josh = _player.josh > 0.5 and bend < 0.2 and _traffic._free[best] > 100.0
	_player.auto_slide = false
	if _test.has("uturn") and _test_clock >= _test.uturn:
		# a handbrake U-turn: once it is going fast, Space and full lock until it has come round
		if not _test.has("uturn_go") and _player.speed >= 140.0:
			_test.uturn_go = _test_clock
		if _test.has("uturn_go"):
			if _test_clock < _test.uturn_go + 1.4:
				_player.auto_gas = 1.0
				_player.auto_turn = 1.0
				_player.auto_slide = true
				_player.auto_josh = false
				return
			_test.erase("uturn_go")
			_test.uturn = _test_clock + 12.0
	if _player.out_of_gas:
		_player.auto_gas = 1.0 if _player.speed < pace else 0.0
	# somebody running back after a fall, or climbing in: wait for them
	if (_seats.someone_coming() and not _test.has("leave")) or (_test.has("flag") and _seats.waver_near(_player.position, Seats.WAVE_REACH - 8.0)):
		_player.auto_gas = -1.0 if _player.speed > 6.0 else 0.0
		_player.auto_josh = false
		_stuck_for = 0.0
		return
	# wedged against something: back out
	_stuck_for = _stuck_for + delta if absf(_player.speed) < 9.0 else maxf(0.0, _stuck_for - delta * 2.0)
	if _stuck_for > 1.6:
		_player.auto_gas = -1.0
		_player.auto_turn = -signf(turn)
		if _stuck_for > 3.0:
			_stuck_for = 0.0


## The test driver pulls up at a stall every minute or so. True while it is busy doing that.
func _auto_stall(delta: float) -> bool:
	_auto_stop_wait -= delta
	_auto_stall_t -= delta
	if _stalls.visiting:
		_player.auto_gas = -0.4 if _player.speed > 3.0 else 0.0
		_player.auto_turn = 0.0
		if _stalls.progress > 0.98:
			_auto_stop_wait = randf_range(90.0, 150.0)
		return true
	if _auto_stop_wait > 0.0:
		return false
	var s := _stalls.ahead(170.0)
	if s == null:
		_auto_stall_t = 8.0
		return false
	if _auto_stall_t <= 0.0:
		# cannot get to it: give up on that one
		s.used_until = _stalls.clock + 150.0
		_auto_stall_t = 8.0
		return false
	var aim := s.pos + s.out * 22.0
	var d := aim.distance_to(_player.position)
	if d > 200.0:
		return false
	var turn := angle_difference(_player.rotation, (aim - _player.position).angle())
	_player.auto_turn = clampf(turn * 2.0, -1.0, 1.0) if d > 18.0 else 0.0
	var pace := clampf(d * 1.1, 0.0, 120.0)
	_player.auto_gas = 1.0 if _player.speed < pace else -1.0
	_player.auto_josh = false
	if d < 22.0:
		_player.auto_gas = -1.0 if _player.speed > 3.0 else 0.0
	return true


func _run_test(delta: float) -> void:
	if _test.has("quitting"):
		return
	_test_clock += delta
	if _test.has("hurl") and _test_clock >= _test.hurl and state == State.PLAYING:
		_test.erase("hurl")
		print("[teen chaki] forcing a crash at %.1f s, %d aboard, %d km/h" % [_test_clock, _seats.aboard(), _player.speed * 0.36])
		_seats.knock(260.0)
		var m := _seats.main_rider()
		if _test.has("leave") and m and m.state == Seats.State.SEATED:
			_seats._throw(m, _seats._fastest(), 260.0, 0.0)
	if _test.has("spit") and state == State.PLAYING and fmod(_test_clock, 1.2) < delta and spits > 0:
		_spit_now()
	if _test.has("honk"):
		if _seats.sleeper_needs_honk():
			Input.action_press("horn")
		elif Input.is_action_pressed("horn"):
			Input.action_release("horn")
	if _test.has("finish") and _test_clock >= _test.finish and state == State.PLAYING:
		_test.erase("finish")
		_finish(true)
	if _test.has("kicks") and state == State.PLAYING and _kick_wait <= 0.0:
		_kick()
	if (_test.has("drop") or _test.has("signal")) and state == State.PLAYING and _something_behind():
		if _test.has("drop") and crackers > 0 and fmod(_test_clock, 2.0) < delta:
			_drop_crackers()
		if _test.has("signal"):
			_signal()
	if _test.get("kick_shot", INF) < _test_clock:
		_test.kick_shot = INF
		get_viewport().get_texture().get_image().save_png(str(_test.shot).replace(".png", "_kick.png"))
	if _test.has("stall") and not _parked_at_stall and state == State.PLAYING and _test_clock > 1.5:
		var best: Stalls.Stall = null
		for s in _stalls.list:
			if best == null or s.pos.distance_squared_to(_player.position) < best.pos.distance_squared_to(_player.position):
				best = s
		if best:
			_parked_at_stall = true
			_player.place(best.pos + best.out * 22.0 - best.out.orthogonal() * float(_test.stall), best.out.orthogonal())
			_player.josh = 0.2
			print("[teen chaki] parked at %s (%s) at (%d, %d)" % [best.name, Stalls.ENGLISH[best.kind], best.pos.x, best.pos.y])
	if _test.has("breaker") and state == State.PLAYING and _test_clock > 1.0:
		var best: Array = []
		for sq in _streets.squares():
			for b: Array in sq.breakers:
				if best.is_empty() or (b[0] as Vector2).distance_squared_to(_player.position) < (best[0] as Vector2).distance_squared_to(_player.position):
					best = b
		if not best.is_empty():
			var dir: Vector2 = best[1]
			_player.place(best[0] - dir * 130.0, dir)
			_player.linear_velocity = dir * float(_test.breaker)
			PhysicsServer2D.body_set_state(_player.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, dir * float(_test.breaker))
			print("[teen chaki] at a speed breaker (%d, %d), %d aboard, %d km/h" % [best[0].x, best[0].y, _seats.aboard(), _test.breaker * 0.36])
		_test.erase("breaker")
	if _test.has("mama") and state == State.PLAYING and _test_clock >= 2.0 and run_time > 0.5:
		if _rules.test_chase(str(_test.mama)):
			print("[teen chaki] a mama is after you (%s) at %.1f s" % [_test.mama, _test_clock])
			_test.erase("mama")
	if _test.has("tow") and state == State.PLAYING and _test_clock >= float(_test.tow):
		_test.erase("tow")
		_rules.no_parking_here()
		print("[teen chaki] no parking where the rickshaw stands, at %.1f s" % _test_clock)
	if _test.has("wrong") and state == State.PLAYING and _test_clock > 1.0:
		_test.erase("wrong")
		var best := -1
		var best_d := INF
		for k in 12:
			for e in city.edges_near(_player.position + Vector2.from_angle(k * TAU / 12.0) * (k % 3) * 400.0):
				if city.e_oneway[e] == 1 and city.e_traffic[e] == 1 and city.e_length[e] > 260.0 and not city.deck.has(e):
					city.locate(e * 2, city.e_length[e] * 0.5)
					var dd := city.at_point.distance_to(_player.position)
					if dd < best_d:
						best_d = dd
						best = e
		if best >= 0:
			city.locate(best * 2 + 1, 30.0)
			_player.place(city.at_point, city.at_dir)
			print("[teen chaki] on one-way %s, facing the wrong way" % city.road_name(best)[0])
	if _test.has("zone") and state == State.PLAYING and _test_clock > 1.2:
		var z := _rules.nearest_zone()
		if z != Vector2.INF:
			_test.erase("zone")
			city.nearest(z, true)
			if city.near_edge >= 0:
				city.locate(city.near_edge * 2, city.near_along)
				_player.place(city.at_point, city.at_dir)
				_test.hold = _test.get("hold", [])
				_test.hold.append("horn@%.2f-%.2f" % [_test_clock + 1.2, _test_clock + 1.5])
				print("[teen chaki] by a no-horn zone at (%d, %d), %s" % [z.x, z.y, _rules.zones.get(Vector2i(z), ["", "?"])[1]])
	if _test.has("onfoot") and state == State.PLAYING and _test_clock > 1.2:
		_test.erase("onfoot")
		city.nearest(_player.position, true, 0)
		var fe := city.near_edge
		if fe >= 0:
			city.locate(fe * 2, city.near_along)
			var fd := city.at_dir if city.at_dir.dot(_player.agent.dir) >= 0.0 else -city.at_dir
			var foot := city.at_point + Vector2(fd.y, -fd.x) * (city.e_width[fe] * 0.5 + maxf(city.e_foot[fe] * 0.5, 4.0))
			_player.place(foot, fd)
			print("[teen chaki] on the footpath of %s, %.0f px wide" % [city.road_name(fe)[0], city.e_foot[fe]])
	if _test.has("trace") and fmod(_test_clock, float(_test.get("every", 0.5))) < delta:
		print("[trace] t=%.2f heading=%d gear=%d pitch=%+.2f skid=%s pos=(%d, %d) v=%d km/h edge=%s surface=%s left=%d m josh=%.2f body=%.2f height=%.0f m grade=%+.3f hw=%s level=%d lift=%.0f" % [_test_clock, roundi(rad_to_deg(_player.rotation)), _player.gear + 1, _player.pitch, _player.skidding, _player.position.x, _player.position.y,
			_player.speed * 0.36, city.road_name(city.near_edge)[0], City.Surface.keys()[_player.surface], _hud.left_m, _player.josh, _player.condition,
			city.height(_player.position), _player.grade, city.highway.has(city.near_edge), _player.level, _player.lift])
	for a: String in _test.get("hold", []):
		if "@" in a:
			var q := a.split("@")
			var span := q[1].split("-")
			if _test_clock >= float(span[0]) and _test_clock < float(span[1]):
				Input.action_press(q[0])
			elif Input.is_action_pressed(q[0]):
				Input.action_release(q[0])
	for tap: Array in _test.get("tap", []):
		if tap[1] >= 0.0 and _test_clock >= tap[1]:
			for down: bool in [true, false]:
				var e := InputEventAction.new()
				e.action = tap[0]
				e.pressed = down
				Input.parse_input_event(e)
			print("[teen chaki] tapped %s, state was %s" % [tap[0], State.keys()[state]])
			tap[1] = -1.0
	for c: Array in _test.get("click", []):
		if c[1] >= 0.0 and _test_clock >= c[1]:
			var button := MOUSE_BUTTON_WHEEL_UP if c[2] > 0 else MOUSE_BUTTON_LEFT
			for k in maxi(1, c[2]):
				var move := InputEventMouseMotion.new()
				move.position = c[0]
				move.global_position = c[0]
				Input.parse_input_event(move)
				for down: bool in [true, false]:
					var e := InputEventMouseButton.new()
					e.position = c[0]
					e.global_position = c[0]
					e.button_index = button
					e.pressed = down
					Input.parse_input_event(e)
			c[1] = -1.0
	if _test.has("film") and fmod(_test_clock, _test.film[1]) < delta:
		_test.film[2] += 1
		get_viewport().get_texture().get_image().save_png("%s%03d.png" % [_test.film[0], _test.film[2]])
	if _test_clock >= _test.get("after", 2.0) or (state == State.DONE and _test_clock > _test.get("done", INF)):
		_finish_test()
	elif state == State.DONE and not _test.has("done"):
		_test.done = _test_clock + 1.0


## Something close behind, coming the same way (for the test driver's tricks).
func _something_behind() -> bool:
	var d := _player.agent.dir
	for v in _traffic.vehicles:
		var rel := v.position - _player.position
		if rel.dot(d) < -10.0 and rel.dot(d) > -150.0 and absf(rel.cross(d)) < 40.0 and v.agent.dir.dot(d) > 0.3:
			return true
	return false


func _finish_test() -> void:
	if _test.has("quitting"):
		return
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
		print("[teen chaki] ride=%s state=%s t=%.1f gold=%.1f pos=(%d, %d) near=%d bumps=%d footpath=%d body=%.2f top=%d km/h left=%d m" % [ride.get("name", "free"),
			State.keys()[state], run_time, goals[0], _player.position.x, _player.position.y, near, bumps, footpath, _player.condition, top_speed * 0.36, _hud.left_m])
		print("[teen chaki] area=%s zone=%s %.1f km squares=%d" % [_area, City.Zone.keys()[_crowd.zone], ride.get("km", 0.0), _streets.squares().size()])
		print("[teen chaki] vehicles=%d standing=%d jammed=%d pace=%d km/h people=%d %s" % [_traffic.vehicles.size(), still, jammed, pace * 0.36 / maxf(1.0, _traffic.vehicles.size()), _crowd.walkers.size(), kinds])
		print("[teen chaki] bubbles=%d (%.1f a minute)" % [_hud.spoken, _hud.spoken / maxf(run_time, 1.0) * 60.0])
		print("[teen chaki] passenger=%s temper=%.2f pressure=%.2f stops=%d kicks=%d picked=%d power=%s stalls=%d pickups=%d wet=%.2f walked=%s" % [has_passenger, temper, pressure,
			stops, kicks, picked, power.keys(), _stalls.list.size(), _pickups.items.size(), _wet, walked_out])
		var fl := PackedStringArray()
		for f: Array in flights:
			fl.append("%s %.1f m" % [f[1], f[0]])
		print("[teen chaki] seats: aboard=%d most=%d carried=%d dropped=%d lost=%d hurls=%d flights=[%s] rivals won=%d lost=%d spits left=%d hits=%d slaps=%d" % [_seats.aboard(), most_aboard,
			carried, dropped, lost_riders, hurls, ", ".join(fl), rivals_won, rivals_lost, spits, spat_hits.size(), slaps])
		print("[teen chaki] money: meter=%d tip=%d shared=%d perks=%d fined=%d odo=%.2f km left_behind=%s" % [meter, tip, shared, perks, fined, odo / 10000.0, left_behind])
		var who := PackedStringArray()
		for r in _seats.people:
			if r.state != Seats.State.GONE:
				who.append("%s(%s%s %s)" % [r.who, Quirks.Kind.keys()[r.quirk], ("" if r.bag == 0 else "+" + Quirks.Bag.keys()[r.bag]), Seats.State.keys()[r.state]])
		print("[teen chaki] riders: %s  sweeps=%d loose=%d sofa=%s stories=%s" % [" ".join(who), sweeps, _luggage.items.size(), _luggage.has_sofa(), stories])
		var tk := _tricks
		print("[teen chaki] tricks: tilt_best=%.0f m uturns=%d landed_all=%d swerved=%d rivals_scared=%d dancers=%d pulled=%d cows=%d baffled=%d crackers=%d empty=%s pushed=%.0f m pump=%.0f m" % [
			tk.tilt_best, tk.uturns, tk.landed_all, tk.swerved, tk.rivals_scared, tk.dancers, tk.pulled, tk.cows, tk.baffled, crackers, tk.empty, tk.pushed / 10.0, tk.pump_m()])
		var rl := _rules
		print("[teen chaki] rules: posts=%d mama=%s chases=%d escapes=%d caught=%d fines_paid=%d wrong=%.0f m zones=%d horn_fines=%d no_park=%d towed=%d dodged=%d puddles=%d splashed=%d" % [
			rl.posts.size(), Rules.Mama.keys()[rl.mama_state], rl.chases, rl.escapes, rl.caught, rl.fines_paid, rl.wrong_m, rl.zones.size(), rl.horn_fines, rl.no_park.size(),
			rl.towed, rl.tow_dodged, rl.puddles.size(), rl.splashed])
		print("[teen chaki] streets: cabs won=%d lost=%d bus_shoves=%d dog_grabs=%d" % [cabs_won, cabs_lost, bus_shoves, dog_grabs])
		print("[teen chaki] frames=%d slow=%d physics=%.2f ms script=%.2f ms fps=%d draws=%d" % [_frames, _slow_frames,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	if _test.has("shot"):
		var img := get_viewport().get_texture().get_image()
		var at := _to_screen(_player.position)
		print("[teen chaki] rickshaw on screen at (%d, %d)" % [at.x, at.y])
		img.save_png(_test.shot)
		print("[teen chaki] screenshot saved: ", _test.shot)
	_test.quitting = true
	Game.hush()
	get_tree().paused = true             # the world stops too, so nothing new starts making a noise
	await get_tree().create_timer(0.2, true, false, true).timeout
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
					t.at = city.geo(Vector2(p[0], p[1])) if args[i] == "--geo" else Vector2(p[0], p[1])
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
			"--click":
				var q := nxt.split("@")
				var at := q[0].split_floats(",")
				if not t.has("click"):
					t.click = []
				t.click.append([Vector2(at[0], at[1]), float(q[1]), int(at[2]) if at.size() > 2 else 0])
			"--after":
				t.after = float(nxt)
			"--fast":
				t.fast = float(nxt)
			"--turn-map":
				t.turn_map = true
			"--every":
				t.every = float(nxt)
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
			"--map":
				t.map = int(nxt)
			"--ride":
				t.ride = nxt.split("|")
			"--deck":
				_deck_ride(t, int(nxt))
			"--power":
				t.power = int(nxt)
			"--mix":
				t.mix = int(nxt)
			"--stall":
				t.stall = float(nxt)
			"--talk":
				t.talk = float(nxt)
			"--temper":
				t.temper = float(nxt)
			"--pressure":
				t.pressure = float(nxt)
			"--seats":
				t.seats = int(nxt)
			"--spits":
				t.spits = int(nxt)
			"--hurl":
				t.hurl = float(nxt)
			"--finish":
				t.finish = float(nxt)
			"--quirk":
				t.quirk = Array(nxt.split_floats(",")).map(func(x: float) -> int: return int(x))
			"--bag":
				t.bag = Array(nxt.split_floats(",")).map(func(x: float) -> int: return int(x))
			"--crackers":
				t.crackers = int(nxt)
			"--uturn":
				t.uturn = float(nxt)
			"--empty":
				t.empty = float(nxt)
			"--breaker":
				t.breaker = float(nxt)
			"--mama":
				t.mama = nxt
			"--tow":
				t.tow = float(nxt)
			"--no-flaggers":
				t.no_flaggers = true
			"--auto", "--report", "--trace", "--title", "--pick", "--quiet", "--rain", "--stops", "--kicks", "--shout", "--spit", "--flag", "--leave", "--rivals", "--honk", "--drop", "--signal", \
					"--post", "--wrong", "--puddles", "--cab", "--dog", "--zone", "--onfoot", "--web":
				t[args[i].trim_prefix("--")] = true
	return t

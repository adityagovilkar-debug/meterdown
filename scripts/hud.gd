class_name Hud
extends CanvasLayer
## Everything drawn at full resolution over the world: the fare meter, the street-name plate, the
## map, speech bubbles, menus. The look borrows from a rickshaw: black, hood yellow, meter red.

signal action(what: String, arg: int)

const YELLOW := Color("ffc12b")
const INK := Color("15141a")
const PANEL := Color(0.075, 0.07, 0.09, 0.90)
const CREAM := Color("f6ecd4")
const RED := Color("ff5a3c")
const GREEN := Color("59d98a")
const PLATE := Color("1c4f9c")
const MEDALS: Array[Color] = [Color("ffcf4a"), Color("d5dbe2"), Color("d9935a")]
const MEDAL_NAMES: Array[String] = ["Gold", "Silver", "Bronze"]
## Dot colours on the place names, by the kinds _dev/tiles.py gives them: food, hospital, college,
## worship, office, hotel, shopping, cinema, bank, building, park, government, fuel, heritage, station.
const DOTS: Array[Color] = [Color("f6ecd4"), Color("ff8f4a"), Color("ff5a5a"), Color("8fc8ff"), Color("ffc12b"), Color("6fa8e0"), Color("d08ae0"), Color("ff7ab0"), Color("e85a8a"),
	Color("7fd0a0"), Color("c9c2b4"), Color("7fc05a"), Color("9aa8c8"), Color("e0b040"), Color("c98f5a"), Color("5fd0d0")]
const PATYA := 16                  ## the kind that is a rude signboard

# written by main.gd every frame
var city: City
var streets: Streets
var maps := CityMap.new()
var to_screen := Callable()        ## world point -> screen point
var playing := false
var free_ride := false
var run_time := 0.0
var left_m := 0.0
var goals := [0.0, 0.0, 0.0]
var kmh := 0.0
var josh := 0.0
var condition := 1.0
var boosting := false
var street: Array = ["", ""]
var me := Vector2.ZERO
var my_angle := 0.0
var turn := 0.0                     ## how far the world is turned on screen (the map turning with you); 0 north up
var route := PackedVector2Array()
var goal := Vector2.INF
var count := ""
var fares := {"near": 0, "bumps": 0, "footpath": 0}
var big_map := 0                   ## 1 the area round you, 2 the whole city
var show_names := true
var quiet := false                 ## no speech (for tests)
var picking := false
var pick_from: Array = []
var pick_to: Array = []
var fps_text := ""
var spoken := 0                  ## bubbles shown this ride (for the test report)
var talk_share := Banter.TALK
var stalls: Stalls
var pickups: Pickups
var has_passenger := false
var temper := 0.0
var pressure := 0.0
var power := {}
var chai_left := 0.0
var grade := 0.0                  ## the slope under the rickshaw (Player.grade)
var gantries: Array = []          ## City.gantries
var seats: Seats
var rules: Rules                   ## the mama, one-ways, no-horn zones, no parking (rules.gd)
var meter := 0                     ## rupees on the meter for the fare who hired you
var shared := 0                    ## shared fares paid so far
var fined := 0
var spits := 0                     ## mouthfuls of pan masala left
var crackers := 0                  ## strings of fire-crackers left
var pump_m := -2.0                 ## out of CNG: metres to the pump (-1 none, -2 not out)
var pump_dir := 0.0                ## and which way it is
var filling := 0.0                 ## 0 … 1 of the tank filled at the pump
var _banner: Array = []            # a flight worth shouting about: [big words, the line, a note, age]
var _paper_t := Transform2D.IDENTITY   # how the newspaper sits on the results screen
var _quirk_bottom := 262.0         # where the list of passengers' quirks ends, for the speech bubbles
var _quirk_right := 332.0

var _face: Face
var _menu: Control
var _bubbles: Array = []           # [agent, text, age, life]
var _pops: Array = []              # [world point, text, colour, age]
var _toast := ""
var _toast_age := 99.0
var _board: Array = []             # the neighbourhood just entered: [name, Marathi, remark]
var _board_age := 99.0
var _card: Array = []              # what the loading card says
var _picker: Picker
var _map_age := 0.0
var _widths := {}
var _shown_street: Array = ["", ""]
var _street_age := 99.0


class Face:
	extends Control
	var hud: Hud

	func _draw() -> void:
		hud._paint(self)


func _ready() -> void:
	_face = Face.new()
	_face.hud = self
	_face.set_anchors_preset(Control.PRESET_FULL_RECT)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_face)


func _process(delta: float) -> void:
	for list: Array in [_bubbles, _pops]:
		for i in range(list.size() - 1, -1, -1):
			list[i][3 if list == _pops else 2] += delta
			if list[i][3 if list == _pops else 2] > list[i][4 if list == _pops else 3]:
				list.remove_at(i)
	_toast_age += delta
	_board_age += delta
	if not _banner.is_empty():
		_banner[3] += delta
		if _banner[3] > 3.2:
			_banner = []
	maps.new_frame()
	_street_age += delta
	if street != _shown_street and street[0] != "":
		_shown_street = street
		_street_age = 0.0
	if big_map == 2 and _map_age < 0.2:
		_map_age += delta              # a thousand names: a few times a second is plenty
	else:
		_map_age = 0.0
		_face.queue_redraw()


func clear_notes() -> void:
	_bubbles.clear()
	_pops.clear()
	_toast_age = 99.0
	_board_age = 99.0


## who: 0 anybody (white bubble), 1 the rickshaw driver (yellow), 2 the passenger (red).
## must: always shown; otherwise only a share of passing remarks are (Banter.TALK), never more than four.
func say(agent: Agent, text: String, who := 0, must := false) -> void:
	if quiet:
		return
	if not must and (_bubbles.size() >= 4 or randf() > talk_share):
		return
	spoken += 1
	for i in range(_bubbles.size() - 1, -1, -1):
		var b: Array = _bubbles[i]
		if b[0] == agent or b[1] == text:
			if not must:
				return
			_bubbles.remove_at(i)
	_bubbles.append([agent, text, 0.0, 1.7 + text.length() * 0.045, _wrap(text, 26), who])


## Break a line into pieces of at most `most` letters, at the spaces.
static func _wrap(text: String, most: int) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in text.split(" "):
		if line != "" and line.length() + word.length() >= most:
			out.append(line)
			line = word
		else:
			line = word if line == "" else line + " " + word
	out.append(line)
	return out


## The board that comes up as you enter a neighbourhood.
func welcome(area: Array, remark: String) -> void:
	_board = [area[0], area[1], remark]
	_board_age = 0.0


## A flight worth shouting about, big across the top of the screen.
func banner(big: String, line: String, note: String) -> void:
	_banner = [big, line, note, 0.0]


func pop(at: Vector2, text: String, color: Color, life := -1.0) -> void:
	if life < 0.0:
		life = clampf(0.6 + text.length() * 0.045, 1.1, 3.0)     # long enough to read
	_pops.append([at, text, color, 0.0, life])


func toast(text: String) -> void:
	_toast = text
	_toast_age = 0.0


static func clock(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


# --- painting --------------------------------------------------------------------------------

func _wide(s: String, px: int, bold := true) -> float:
	var k := "%d%s%s" % [px, "b" if bold else "n", s]
	if not _widths.has(k):
		if _widths.size() > 3000:
			_widths.clear()
		_widths[k] = Game.font(bold).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return _widths[k]


func _text(c: CanvasItem, at: Vector2, s: String, px: int, color: Color, align := 0, bold := true) -> float:
	var f := Game.font(bold)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if align == 1:
		at.x -= w * 0.5
	elif align == 2:
		at.x -= w
	c.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
	return w


func _box(c: CanvasItem, r: Rect2, fill: Color, edge := Color.TRANSPARENT, radius := 8, border := 2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	if edge.a > 0.0:
		sb.border_color = edge
		sb.set_border_width_all(border)
	c.draw_style_box(sb, r)


func _paint(c: Control) -> void:
	var size := c.size
	if not _card.is_empty():
		_paint_card(c, size)
		return
	if not playing:
		return
	if to_screen.is_valid() and big_map == 0:
		if show_names:
			_paint_names(c, size)
		_paint_landmarks(c, size)
		_paint_stalls(c, size)
		_paint_gantries(c, size)
		_paint_riders(c, size)
		_paint_rules(c, size)
		_paint_bubbles(c)
	if big_map == 1:
		_paint_map(c, Rect2(size.x * 0.06, size.y * 0.04, size.x * 0.88, size.y * 0.88), 3600.0)
	elif big_map == 2:
		_paint_map(c, Rect2(size.x * 0.02, size.y * 0.04, size.x * 0.96, size.y * 0.88), 0.0)
	if big_map:
		_text(c, Vector2(size.x * 0.5, size.y - 20), "Tab: the whole city" if big_map == 1 else "Tab: back to the road", 18, CREAM, 1, false)
		return
	_paint_meter(c)
	_paint_seats(c)
	_paint_quirks(c)
	_paint_dash(c, size)
	_paint_chips(c, size)
	_paint_map(c, Rect2(size.x - 264, 20, 244, 244), 620.0)
	_paint_plate(c, size)
	_paint_board(c, size)
	_paint_mama_dart(c, size)
	if goal != Vector2.INF:
		_paint_pointer(c, size)
	if _toast_age < 2.6:
		var a := clampf(minf(_toast_age * 6.0, (2.6 - _toast_age) * 2.5), 0.0, 1.0)
		var f := Game.font()
		var w := f.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
		_box(c, Rect2(size.x * 0.5 - w * 0.5 - 26, 92, w + 52, 58), Color(PANEL, 0.88 * a), Color(YELLOW, a), 10)
		_text(c, Vector2(size.x * 0.5, 133), _toast, 34, Color(CREAM, a), 1)
	if not _banner.is_empty():
		var t: float = _banner[3]
		var a := clampf(minf(t * 6.0, (3.2 - t) * 2.0), 0.0, 1.0)
		var big := int(64.0 * (1.0 + 0.3 * maxf(0.0, 1.0 - t * 5.0)))
		var y := size.y * 0.32          # under the area board
		_text(c, Vector2(size.x * 0.5 + 4, y + 4), _banner[0], big, Color(INK, a * 0.75), 1)
		_text(c, Vector2(size.x * 0.5, y), _banner[0], big, Color(YELLOW, a), 1)
		_text(c, Vector2(size.x * 0.5 + 3, y + 51), _banner[1], 36, Color(INK, a * 0.75), 1)
		_text(c, Vector2(size.x * 0.5, y + 48), _banner[1], 36, Color(CREAM, a), 1)
		if _banner[2] != "":
			_text(c, Vector2(size.x * 0.5 + 2, y + 86), _banner[2], 24, Color(INK, a * 0.75), 1)
			_text(c, Vector2(size.x * 0.5, y + 84), _banner[2], 24, Color(RED if _banner[2] == "NEW RECORD" else GREEN, a), 1)
	if count != "":
		_text(c, Vector2(size.x * 0.5 + 4, size.y * 0.42 + 4), count, 150, Color(INK, 0.7), 1)
		_text(c, Vector2(size.x * 0.5, size.y * 0.42), count, 150, YELLOW, 1)
	if fps_text != "":
		_text(c, Vector2(20, size.y - 12), fps_text, 16, CREAM, 0, false)


## The fare meter, top left: the clock and the distance on a ride, and always the money.
func _paint_meter(c: Control) -> void:
	var r := Rect2(20, 20, 300, 180)
	_box(c, r, PANEL, YELLOW, 12, 3)
	_paint_money(c)
	if free_ride:
		_text(c, Vector2(38, 52), "FREE RIDE", 18, YELLOW)
		_text(c, Vector2(38, 104), clock(run_time), 50, RED)
		_text(c, Vector2(38, 136), "%d near misses   %d bumps" % [fares.near, fares.bumps], 17, CREAM, 0, false)
		return
	_text(c, Vector2(38, 48), "TIME", 16, YELLOW)
	_text(c, Vector2(302, 48), "TO GO", 16, YELLOW, 2)
	_box(c, Rect2(34, 56, 160, 50), Color("24100c"), Color.TRANSPARENT, 5)
	_text(c, Vector2(44, 97), clock(run_time), 42, RED)
	_text(c, Vector2(302, 97), ("%.1f km" % (left_m / 1000.0)) if left_m >= 950.0 else "%d m" % (roundi(left_m / 10.0) * 10), 34, CREAM, 2)
	var tier := -1
	for i in 3:
		if run_time <= goals[i]:
			tier = i
			break
	if tier >= 0:
		c.draw_circle(Vector2(45, 130), 7.0, MEDALS[tier])
		_text(c, Vector2(60, 137), "%s if you make %s" % [MEDAL_NAMES[tier], clock(goals[tier])], 18, CREAM, 0, false)
	else:
		_text(c, Vector2(38, 137), "Late, but keep going", 18, CREAM, 0, false)


## The rupees, in the meter's own red digits, under the clock.
func _paint_money(c: Control) -> void:
	var y := 150.0
	_box(c, Rect2(34, y, 272, 38), Color("24100c"), Color.TRANSPARENT, 5)
	_text(c, Vector2(44, y + 29), "₹ %d" % (meter + shared - fined), 28, Color("ff7a3c"))
	var parts := PackedStringArray()
	if not free_ride:
		parts.append("meter %d" % meter)
	if shared > 0:
		parts.append("shared %d" % shared)
	if fined > 0:
		parts.append("fines −%d" % fined)
	_text(c, Vector2(298, y + 25), "  ".join(parts), 14, Color(CREAM, 0.75), 2, false)


## Six seats under the meter: who is aboard (in their colour, a star for the fare who hired you), who is
## on their way back after a fall, and what is free.
func _paint_seats(c: Control) -> void:
	if seats == null:
		return
	var r := Rect2(20, 208, 300, 46)
	_box(c, r, PANEL, Color(YELLOW, 0.55), 10, 2)
	var aboard: Array = []
	var away: Array = []
	var coming := 0
	for p in seats.people:
		match p.state:
			Seats.State.SEATED:
				aboard.append(p)
			Seats.State.FLYING, Seats.State.DAZED, Seats.State.RUNNING:
				away.append(p)
			Seats.State.BOARDING:
				away.append(p)
				coming += 1
	var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	for k in Seats.MOST:
		var b := Rect2(32 + k * 28, 218, 23, 26)
		if k < aboard.size():
			_box(c, b, aboard[k].pin, Color.TRANSPARENT, 5)
			if aboard[k].main:
				_text(c, b.get_center() + Vector2(0, 7), Game.STAR, 17, INK, 1)
			else:
				var mark: String = ["", "A", "B", "Z", "G", "T"][aboard[k].quirk] if aboard[k].quirk > 0 else ["", "O", "C", "S"][aboard[k].bag]
				if mark != "":
					_text(c, b.get_center() + Vector2(0, 6), mark, 15, INK, 1)
		elif k < aboard.size() + away.size():
			var p: Seats.Rider = away[k - aboard.size()]
			_box(c, b, Color(p.pin, 0.15), Color(p.pin, 0.45 + 0.55 * blink), 5, 2)
		else:
			_box(c, b, Color("2c2a33"), Color.TRANSPARENT, 5)
	var note := "%d of 6 aboard" % aboard.size()
	var col := Color(CREAM, 0.85)
	if away.size() > coming:
		note = "%d coming back" % (away.size() - coming)
		col = Color(YELLOW, 0.6 + 0.4 * blink)
	elif coming > 0:
		note = "%d getting in" % coming
	elif absf(kmh) < 15.0 and seats.free_seats() > 0 and seats.live:
		note = "C: shout!"
		col = YELLOW
	_text(c, Vector2(308, 238), note, 15, col, 2, false)


## Under the seats: a line for each passenger with a quirk or luggage, and how it stands.
func _paint_quirks(c: Control) -> void:
	_quirk_bottom = 262.0
	if seats == null:
		return
	var rows: Array = []
	for p in seats.people:
		if p.main or p.second or not (p.state in [Seats.State.SEATED, Seats.State.FLYING, Seats.State.DAZED, Seats.State.RUNNING]):
			continue
		if p.quirk == Quirks.Kind.PLAIN and p.bag == Quirks.Bag.NONE:
			continue
		rows.append(p)
	if rows.is_empty():
		return
	var lines: Array[String] = []
	var wide := 300.0
	for p: Seats.Rider in rows:
		var line := Quirks.status(p)
		if p.state != Seats.State.SEATED:
			line = "OUT!  " + line
		lines.append(line)
		wide = maxf(wide, Game.font(false).get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 52.0)
	var r := Rect2(20, 262, minf(wide, 560.0), 10.0 + rows.size() * 42.0)
	_box(c, r, PANEL, Color(YELLOW, 0.35), 10, 2)
	var blink := 0.55 + 0.45 * sin(Time.get_ticks_msec() * 0.012)
	for i in rows.size():
		var p: Seats.Rider = rows[i]
		var y := r.position.y + 8.0 + i * 42.0
		if p.state == Seats.State.SEATED:
			c.draw_circle(Vector2(38, y + 13), 7.0, p.pin)
		else:
			c.draw_arc(Vector2(38, y + 13), 6.0, 0.0, TAU, 20, Color(p.pin, blink), 2.5)
		var name := Quirks.label(p)
		if p.quirk == Quirks.Kind.BOYS and p.pal != null:
			name = "College boys"
		_text(c, Vector2(54, y + 19), name, 16, CREAM)
		var line := lines[i]
		var bad: bool = p.missed or p.bag_loose > 0 or (p.quirk == Quirks.Kind.GROOM and (p.late or p.due < 20.0)) or p.state != Seats.State.SEATED
		_text(c, Vector2(54, y + 37), line, 14, Color(RED, blink) if bad else Color(CREAM, 0.78), 0, false)
	_quirk_bottom = r.end.y + 4.0
	_quirk_right = r.end.x + 12.0


## Speed, josh, the state of the rickshaw and the temper of the passenger, bottom left.
func _paint_dash(c: Control, size: Vector2) -> void:
	var rows := 3 if has_passenger else 2
	var h := 118.0 if rows == 2 else 156.0
	var r := Rect2(20, size.y - 20 - h, 300, h)
	_box(c, r, PANEL, YELLOW if not boosting else RED, 12, 3)
	_text(c, r.position + Vector2(104, h * 0.5 + 15), "%d" % roundi(absf(kmh)), 62, CREAM, 2)
	_text(c, r.position + Vector2(60, h * 0.5 + 43), "km/h", 18, YELLOW, 1, false)
	var x := r.position.x + 126
	for i in rows:
		var v: float = [josh, condition, temper][i]
		var y := r.position.y + 22 + i * (46 if rows == 2 else 43)
		var col: Color = [YELLOW, GREEN if condition > 0.4 else RED, Color("ff8a5a") if temper < 0.7 else RED][i]
		var label: String = ["JOSH", "RICKSHAW", "PASSENGER"][i]
		if i == 2:
			label += "   " + ("शांत" if temper < 0.35 else ("चिडलाय" if temper < 0.7 else "भडकलाय!"))
		_text(c, Vector2(x, y + 8), label, 15, CREAM)
		_box(c, Rect2(x, y + 14, 154, 14), Color("2c2a33"), Color.TRANSPARENT, 4)
		if v > 0.02:
			var a := 1.0 if i != 2 or temper < 0.85 else 0.55 + 0.45 * absf(sin(Time.get_ticks_msec() * 0.008))
			_box(c, Rect2(x, y + 14, 154 * clampf(v, 0.0, 1.0), 14), Color(col, a), Color.TRANSPARENT, 4)
		if i == 0 and chai_left > 0.0:
			_text(c, Vector2(x + 154, y + 8), "चहा ×1.5", 14, YELLOW, 2)


## Power-ups that are on, the tea in your blood, and how badly the driver needs a urinal: above the dash.
func _paint_chips(c: Control, size: Vector2) -> void:
	var y := size.y - (156.0 if has_passenger else 118.0) - 20.0 - 10.0
	if rules != null:
		y = _paint_rule_chips(c, y)
	if absf(grade) > 0.012:
		# a climb, or a descent: why the rickshaw is slow, or suddenly quick
		y -= 40.0
		var up := grade > 0.0
		var col := Color("e8a33c") if up else Color("8fc4e0")
		var r := Rect2(20, y, 300, 34)
		_box(c, r, PANEL, col, 9, 2)
		var pct := roundi(absf(grade + signf(grade) * City.SLOPE_FLAT) * 100.0)
		_text(c, r.position + Vector2(14, 24), ("चढ  %s  %d%%" % [Game.UPHILL, pct]) if up else ("उतार  %s  %d%%" % [Game.DOWNHILL, pct]), 18, CREAM)
		_text(c, r.position + Vector2(288, 24), "slower" if up else "faster", 15, col, 2, false)
	for k: int in power.keys():
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var col: Color = Pickups.RINGS[k]
		_box(c, r, PANEL, col, 9, 2)
		c.draw_texture_rect(Art.power(k), Rect2(r.position + Vector2(10, 5), Vector2(24, 24)), false)
		_text(c, r.position + Vector2(42, 24), Pickups.NAMES[k], 18, CREAM)
		var left: float = clampf(power[k] / Pickups.LASTS[k], 0.0, 1.0)
		_box(c, Rect2(r.position.x + 184, y + 12, 104, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
		_box(c, Rect2(r.position.x + 184, y + 12, 104 * left, 10), col, Color.TRANSPARENT, 4)
	if spits > 0:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var col: Color = Pickups.RINGS[Pickups.Kind.PAN]
		_box(c, r, PANEL, col, 9, 2)
		c.draw_texture_rect(Art.power(Pickups.Kind.PAN), Rect2(r.position + Vector2(10, 5), Vector2(24, 24)), false)
		_text(c, r.position + Vector2(42, 24), "पान मसाला ×%d" % spits, 18, CREAM)
		_text(c, r.position + Vector2(288, 24), "X: spit", 15, col, 2, false)
	if crackers > 0:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var col: Color = Pickups.RINGS[Pickups.Kind.CRACKERS]
		_box(c, r, PANEL, col, 9, 2)
		c.draw_texture_rect(Art.power(Pickups.Kind.CRACKERS), Rect2(r.position + Vector2(10, 5), Vector2(24, 24)), false)
		_text(c, r.position + Vector2(42, 24), "फटाके ×%d" % crackers, 18, CREAM)
		_text(c, r.position + Vector2(288, 24), "Z: drop", 15, col, 2, false)
	if pump_m > -2.0:
		# out of CNG: everybody pushing, and how far to the pump, and which way
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var col := Color("4fd07a")
		var blink := 0.6 + 0.4 * absf(sin(Time.get_ticks_msec() * 0.005))
		_box(c, r, PANEL, Color(Color("e0443a"), blink), 9, 2)
		c.draw_texture_rect(Art.power(Pickups.Kind.CNG), Rect2(r.position + Vector2(10, 5), Vector2(24, 24)), false)
		if filling > 0.0:
			_text(c, r.position + Vector2(42, 24), "भरतोय…", 18, CREAM)
			_box(c, Rect2(r.position.x + 150, y + 12, 138, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
			_box(c, Rect2(r.position.x + 150, y + 12, 138 * clampf(filling, 0.0, 1.0), 10), col, Color.TRANSPARENT, 4)
		else:
			_text(c, r.position + Vector2(42, 24), "सीएनजी संपला! ढकला", 18, CREAM)
			if pump_m >= 0.0:
				_text(c, r.position + Vector2(262, 24), "%d m" % roundi(pump_m), 15, col, 2, false)
				var mid := r.position + Vector2(278, 17)
				var a := Vector2.from_angle(pump_dir - turn)
				c.draw_colored_polygon(PackedVector2Array([mid + a * 9.0, mid + a.rotated(2.5) * 7.0, mid + a.rotated(-2.5) * 7.0]), col)
	if pressure > 0.55:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var full := pressure >= 1.0
		var blink := 0.6 + 0.4 * absf(sin(Time.get_ticks_msec() * 0.006)) if full else 1.0
		_box(c, r, PANEL, Color(Color("5fb0c0"), blink), 9, 2)
		_text(c, r.position + Vector2(14, 24), "मुतारी शोधा! No bursts" if full else "मुतारी लागणार…", 18, Color(CREAM, blink))
		_box(c, Rect2(r.position.x + 214, y + 12, 74, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
		_box(c, Rect2(r.position.x + 214, y + 12, 74 * pressure, 10), Color("5fb0c0"), Color.TRANSPARENT, 4)


## The rules' chips, stacked up from y. Returns where the next one goes.
func _paint_rule_chips(c: Control, y: float) -> float:
	var ms := Time.get_ticks_msec()
	var flash := Color("3a7aff") if (ms / 250) % 2 == 0 else Color("ff3a2e")
	if rules.mama != null and is_instance_valid(rules.mama) and rules.mama_state in [Rules.Mama.MOUNTING, Rules.Mama.CHASE, Rules.Mama.WRITING]:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		_box(c, r, PANEL, flash, 9, 2)
		if rules.mama_state == Rules.Mama.WRITING:
			_text(c, r.position + Vector2(14, 24), "पावती फाडतोय…", 18, CREAM)
			_box(c, Rect2(r.position.x + 168, y + 12, 120, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
			_box(c, Rect2(r.position.x + 168, y + 12, 120 * rules.writing_left(), 10), RED, Color.TRANSPARENT, 4)
		else:
			var m := roundi(rules.mama.position.distance_to(me) / 10.0)
			_text(c, r.position + Vector2(14, 24), "मामा मागे!  %d m" % m, 18, CREAM)
			_text(c, r.position + Vector2(288, 24), "₹%d" % rules.fine_due, 16, RED, 2)
			if rules.catch_t > 0.05:
				_box(c, Rect2(r.position.x, y + 30, 300 * clampf(rules.catch_t / Rules.CATCH_TIME, 0.0, 1.0), 4), RED, Color.TRANSPARENT, 2)
	if rules.tow_state in [Rules.Tow.COMING, Rules.Tow.HOOKING, Rules.Tow.DRAGGING]:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		var amber := Color("ffb21e")
		var blink := 0.6 + 0.4 * absf(sin(ms * 0.008))
		_box(c, r, PANEL, Color(amber, blink), 9, 2)
		match rules.tow_state:
			Rules.Tow.COMING:
				_text(c, r.position + Vector2(14, 24), "टोइंग येतंय! निघा!", 18, CREAM)
			Rules.Tow.HOOKING:
				_text(c, r.position + Vector2(14, 24), "हुक लागतोय! निघा!", 18, CREAM)
				_box(c, Rect2(r.position.x + 188, y + 12, 100, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
				_box(c, Rect2(r.position.x + 188, y + 12, 100 * rules.hook_left(), 10), amber, Color.TRANSPARENT, 4)
			Rules.Tow.DRAGGING:
				_text(c, r.position + Vector2(14, 24), "रिक्षा उचलली!", 18, CREAM)
				_text(c, r.position + Vector2(288, 24), "₹%d" % Rules.TOW_FINE, 16, RED, 2)
	elif rules.parked > 1.0:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		_box(c, r, PANEL, Color("f2c21e"), 9, 2)
		_text(c, r.position + Vector2(14, 24), "नो पार्किंग!", 18, CREAM)
		_box(c, Rect2(r.position.x + 150, y + 12, 138, 10), Color("2c2a33"), Color.TRANSPARENT, 4)
		_box(c, Rect2(r.position.x + 150, y + 12, 138 * clampf(rules.parked / Rules.TOW_WAIT, 0.0, 1.0), 10), Color("f2c21e"), Color.TRANSPARENT, 4)
	if rules.wrong_now:
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		_box(c, r, PANEL, Color("d0281e"), 9, 2)
		_text(c, r.position + Vector2(14, 24), "उलटी दिशा!", 18, CREAM)
		_text(c, r.position + Vector2(288, 24), "one-way", 15, Color("ff8a7a"), 2, false)
	if not rules.in_zone.is_empty():
		y -= 40.0
		var r := Rect2(20, y, 300, 34)
		_box(c, r, PANEL, Color("8fc8ff"), 9, 2)
		_text(c, r.position + Vector2(14, 24), "हॉर्न वाजवू नये", 18, CREAM)
		_text(c, r.position + Vector2(288, 24), "₹%d a honk" % Rules.HORN_FINE, 15, Color("8fc8ff"), 2, false)
	return y


## Over the road: the mama (and a dart to him when he is off the screen), the mamas at their posts, the
## no-horn boards, no-parking signs, and the towing van's hook.
func _paint_rules(c: Control, size: Vector2) -> void:
	if rules == null:
		return
	var screen := Rect2(Vector2.ZERO, size)
	var mine: Vector2 = to_screen.call(me)
	var ms := Time.get_ticks_msec()
	var flash := Color("3a7aff") if (ms / 250) % 2 == 0 else Color("ff3a2e")
	for z: Array in rules.zones.values():
		var at_w: Vector2 = z[0]
		if at_w.distance_to(me) > 900.0:
			continue
		var at: Vector2 = to_screen.call(at_w)
		if not screen.grow(-20.0).has_point(at):
			continue
		var t := "हॉर्न वाजवू नये"
		var w := _wide(t, 15) + 18.0
		_box(c, Rect2(at.x - w * 0.5, at.y - 15, w, 26), Color("f4f1ea"), Color("d0281e"), 4, 2)
		_text(c, Vector2(at.x, at.y + 4), t, 15, INK, 1)
		var sub := str(z[1])
		if sub.length() > 30:
			sub = sub.substr(0, 28) + "…"
		_text(c, Vector2(at.x + 1, at.y + 27), sub, 13, Color(INK, 0.8), 1, false)
		_text(c, Vector2(at.x, at.y + 26), sub, 13, CREAM, 1, false)
	for np: Array in rules.no_park:
		var mid := ((np[0] as Vector2) + (np[1] as Vector2)) * 0.5 + (np[2] as Vector2) * 9.0
		if mid.distance_to(me) > 800.0:
			continue
		var at: Vector2 = to_screen.call(mid)
		if not screen.grow(-20.0).has_point(at):
			continue
		c.draw_circle(at, 13.0, Color("d0281e"))
		c.draw_circle(at, 10.0, Color("2f5fa8"))
		c.draw_line(at + Vector2(-7, -7), at + Vector2(7, 7), Color("d0281e"), 3.0)
		_text(c, Vector2(at.x + 1, at.y + 29), "टोइंग", 13, Color(INK, 0.8), 1)
		_text(c, Vector2(at.x, at.y + 28), "टोइंग", 13, Color("f2c21e"), 1)
	for p in rules.posts:
		if p.gone or p.at.distance_to(me) > 700.0:
			continue
		var at: Vector2 = to_screen.call(p.at)
		if screen.has_point(at):
			var t := "!" if p.saw > 0.0 else "मामा"
			var w := _wide(t, 14) + 12.0
			_box(c, Rect2(at.x - w * 0.5, at.y - 40, w, 22), Color(Color("2f5fa8"), 0.9), Color.TRANSPARENT, 5)
			_text(c, Vector2(at.x, at.y - 24), t, 14, Color.WHITE, 1)
	if rules.mama != null and is_instance_valid(rules.mama) and rules.mama_state != Rules.Mama.NONE:
		var at: Vector2 = to_screen.call(rules.mama.position)
		var after := rules.mama_state in [Rules.Mama.MOUNTING, Rules.Mama.CHASE]
		if screen.grow(-30.0).has_point(at):
			var t := "मामा"
			var w := _wide(t, 16) + 16.0
			_box(c, Rect2(at.x - w * 0.5, at.y - 46, w, 26), Color(flash if after else Color("2f5fa8"), 0.92), Color.TRANSPARENT, 6)
			_text(c, Vector2(at.x, at.y - 27), t, 16, Color.WHITE, 1)
	if rules.tow != null and is_instance_valid(rules.tow) and rules.tow_state == Rules.Tow.HOOKING:
		var at: Vector2 = to_screen.call(rules.tow.position)
		if screen.has_point(at):
			var t := "हुक %.1f" % (Rules.TOW_HOOK * rules.hook_left())
			var w := _wide(t, 16) + 16.0
			_box(c, Rect2(at.x - w * 0.5, at.y - 52, w, 26), Color(Color("ffb21e"), 0.92), Color.TRANSPARENT, 6)
			_text(c, Vector2(at.x, at.y - 33), t, 16, INK, 1)


## The mama after you and off the screen: a big red-and-blue dart at the edge, pointing at him, with how far.
## Drawn over the dash and the street plate, since he is usually right behind you, off the bottom.
func _paint_mama_dart(c: Control, size: Vector2) -> void:
	if rules == null or rules.mama == null or not is_instance_valid(rules.mama) or not rules.mama_state in [Rules.Mama.MOUNTING, Rules.Mama.CHASE]:
		return
	var at: Vector2 = to_screen.call(rules.mama.position)
	if Rect2(Vector2.ZERO, size).grow(-30.0).has_point(at):
		return
	var mine: Vector2 = to_screen.call(me)
	var flash := Color("3a7aff") if (Time.get_ticks_msec() / 250) % 2 == 0 else Color("ff3a2e")
	var d := (rules.mama.position - me).normalized().rotated(-turn)
	# along the edge of the screen in his direction, clear of the corners
	var q := mine + d * size.length()
	q = Vector2(clampf(q.x, 70.0, size.x - 70.0), clampf(q.y, 70.0, size.y - 70.0))
	if q.y > size.y - 175.0 and absf(q.x - size.x * 0.5) < 260.0:
		q.y = size.y - 175.0              # above the street plate, not on it
	var n := d.orthogonal()
	_dart(c, q + d * 20, q - d * 12 + n * 15, q - d * 4, q - d * 12 - n * 15, Color(INK, 0.9))
	_dart(c, q + d * 17, q - d * 10 + n * 12, q - d * 3, q - d * 10 - n * 12, flash)
	var line := "मामा  %d m" % roundi(rules.mama.position.distance_to(me) / 10.0)
	var w := _wide(line, 17) + 18.0
	var mid := q - d * 46.0
	_box(c, Rect2(mid.x - w * 0.5, mid.y - 16, w, 30), Color(INK, 0.9), flash, 7, 2)
	_text(c, Vector2(mid.x, mid.y + 6), line, 17, Color.WHITE, 1)


## Green signs over the highway: the gantry where it stands, and as you come up to one on your side of the
## road, its board big at the top of the screen, the way you read it from the driver's seat.
func _paint_gantries(c: Control, size: Vector2) -> void:
	var my_dir := Vector2.from_angle(my_angle)
	var best: Array = []
	var best_d := INF
	for g: Array in gantries:
		var at_w := Vector2(g[0], g[1])
		var rel := at_w - me
		var d := rel.length()
		if d > 2600.0:
			continue
		var dir := Vector2(g[2], g[3])
		var n := Vector2(-dir.y, dir.x)
		var half := float(g[4])
		if d < 900.0:
			var p0: Vector2 = to_screen.call(at_w + n * half)
			var p1: Vector2 = to_screen.call(at_w - n * half)
			var across := (p1 - p0).normalized()
			var up := Vector2(-across.y, across.x)
			c.draw_line(p0 + Vector2(6, 8), p1 + Vector2(6, 8), Color(0.05, 0.04, 0.10, 0.35), 10.0)
			c.draw_line(p0, p1, Color(0.16, 0.17, 0.19, 0.9), 8.0)
			c.draw_line(p0, p1, Color(0.58, 0.60, 0.63), 4.0)
			for q: Vector2 in [p0, p1]:
				c.draw_rect(Rect2(q - Vector2(7, 7), Vector2(14, 14)), Color(0.42, 0.44, 0.47))
			var mid: Vector2 = to_screen.call(at_w)
			var slab := PackedVector2Array([mid - across * 64 - up * 10, mid + across * 64 - up * 10, mid + across * 64 + up * 10, mid - across * 64 + up * 10])
			c.draw_colored_polygon(slab, Color(0.05, 0.42, 0.24))
			c.draw_polyline(slab + PackedVector2Array([slab[0]]), Color(0.92, 0.95, 0.92), 2.0)
		var ahead := rel.dot(my_dir)
		if dir.dot(my_dir) > 0.5 and ahead > -30.0 and ahead < 2500.0 and absf(rel.dot(n)) < half + 60.0 and ahead < best_d:
			best_d = ahead
			best = g
	if best.is_empty():
		return
	var a := clampf((2500.0 - best_d) / 400.0, 0.0, 1.0) * clampf((best_d + 30.0) / 70.0, 0.0, 1.0)
	var rows: Array = best[5]
	var w := 0.0
	for row: Array in rows:
		w = maxf(w, _wide(row[0], 24) + _wide(row[1], 16, false) + _wide(row[2], 16, false) + 100.0)
	w = clampf(w, 280.0, 480.0)
	var r := Rect2(Vector2(size.x * 0.5 - w * 0.5, 20.0), Vector2(w, 20.0 + rows.size() * 34.0))
	_box(c, r, Color(0.05, 0.42, 0.24, 0.96 * a), Color(0.95, 0.97, 0.95, a), 6, 3)
	for i in rows.size():
		var row: Array = rows[i]
		var y := r.position.y + 38.0 + i * 34.0
		var white := Color(1, 1, 1, a)
		_text(c, Vector2(r.position.x + 18, y), "↑" if i == 0 else Game.BEAR, 24, white)
		var x := r.position.x + 46
		x += _text(c, Vector2(x, y), row[0], 24, white) + 10.0
		_text(c, Vector2(x, y - 1), row[1], 16, Color(1, 1, 1, 0.85 * a), 0, false)
		if row[2] != "":
			_text(c, Vector2(r.end.x - 16, y - 1), row[2], 16, white, 2, false)
		if i == 0 and rows.size() > 1:
			c.draw_line(Vector2(r.position.x + 12, y + 11), Vector2(r.end.x - 12, y + 11), Color(1, 1, 1, 0.35 * a), 1.0)


## A small sign over each stall nearby, and a ring that fills while you are stopped at one.
func _paint_stalls(c: Control, size: Vector2) -> void:
	if stalls == null:
		return
	for s in stalls.list:
		var d := s.pos.distance_to(me)
		if d > 650.0:
			continue
		var at: Vector2 = to_screen.call(s.pos)
		if at.x < -80.0 or at.y < -40.0 or at.x > size.x + 80.0 or at.y > size.y + 40.0:
			continue
		var used := s.used_until >= stalls.clock
		var col: Color = Stalls.COLOURS[s.kind]
		if s == stalls.visiting:
			var ring := to_screen.call(s.pos + s.out * 12.0) as Vector2
			c.draw_arc(ring, 34.0, 0.0, TAU, 40, Color(INK, 0.6), 9.0)
			c.draw_arc(ring, 34.0, -PI / 2.0, -PI / 2.0 + TAU * stalls.progress, 40, col, 6.0)
		var top := Stalls.NAMES[s.kind]
		var low := s.name if s.name != top else ""
		var w := maxf(_wide(top, 19), _wide(low, 14, false) if low != "" else 0.0) + 22.0
		var h := 44.0 if low != "" else 28.0
		var r := Rect2(at.x - w * 0.5, at.y - 34.0 - h, w, h)
		var a := 0.45 if used else clampf((650.0 - d) / 200.0, 0.0, 1.0)
		_box(c, r, Color(col.darkened(0.55), 0.9 * a), Color(col, a), 6, 2)
		_text(c, Vector2(at.x, r.position.y + 21), top, 19, Color(1, 1, 1, a), 1)
		if low != "":
			_text(c, Vector2(at.x, r.position.y + 38), low, 14, Color(1, 1, 1, 0.85 * a), 1, false)
		c.draw_line(Vector2(at.x, r.end.y), Vector2(at.x, at.y - 12.0), Color(col, a), 2.0)


## Over people waving: what they will pay and where to (and a rival on the way). Over people running
## back: who. And every passenger's stop: a pin in their colour, or a dart round the rickshaw pointing at it.
func _paint_riders(c: Control, size: Vector2) -> void:
	if seats == null:
		return
	var screen := Rect2(Vector2.ZERO, size)
	var mine: Vector2 = to_screen.call(me)
	for p in seats.people:
		match p.state:
			Seats.State.WAITING:
				var far := p.pos.distance_to(me)
				if far > 1500.0 or p.second:
					continue
				var at: Vector2 = to_screen.call(p.pos)
				if not screen.grow(-30.0).has_point(at):
					# off screen: a dart round the rickshaw, so you know somebody is waving up there
					var d := (p.pos - me).normalized().rotated(-turn)
					var q := (mine + d * size.y * 0.36).clamp(Vector2(60, 60), size - Vector2(60, 60))
					var n := d.orthogonal()
					var col := RED if p.rival else YELLOW
					_dart(c, q + d * 12, q - d * 8 + n * 9, q - d * 3, q - d * 8 - n * 9, Color(INK, 0.85))
					_dart(c, q + d * 10, q - d * 6 + n * 7, q - d * 2, q - d * 6 - n * 7, col)
					var line := "₹%d%s" % [p.fare, "  Rival!" if p.rival else ""]
					_text(c, q - d * 26 + Vector2(1, 7), line, 15, Color(INK, 0.85), 1, false)
					_text(c, q - d * 26 + Vector2(0, 6), line, 15, col, 1, false)
					continue
				var top := "₹%d  %s" % [p.fare, p.to_name]
				if p.pal != null:
					top = "2 × ₹%d  %s" % [p.fare, p.to_name]
				var mid := ""
				if p.quirk != Quirks.Kind.PLAIN:
					mid = "%s: %s" % ["College boys" if p.pal != null else Quirks.LABEL[p.quirk], Quirks.WANTS[p.quirk]]
				elif p.bag != Quirks.Bag.NONE:
					mid = "%s: %s" % [Quirks.BAG_LABEL[p.bag], Quirks.BAG_WANTS[p.bag]]
				var low := ""
				if p.haggle >= 0.0:
					low = "Haggling! Stop here to steal it"
				elif p.rival:
					low = "Rival coming!"
				var w := maxf(maxf(_wide(top, 18), _wide(low, 15)), _wide(mid, 15, false)) + 22.0
				var h := 30.0 + (21.0 if low != "" else 0.0) + (20.0 if mid != "" else 0.0)
				var rr := Rect2(at.x - w * 0.5, at.y - 34.0 - h, w, h)
				_box(c, rr, Color(INK, 0.9), YELLOW if low == "" else RED, 6, 2)
				_text(c, Vector2(at.x, rr.position.y + 21), top, 18, YELLOW, 1)
				var ly := rr.position.y + 43
				if mid != "":
					_text(c, Vector2(at.x, rr.position.y + 41), mid, 15, CREAM, 1, false)
					ly += 20.0
				if low != "":
					var blink := 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.015) if p.haggle >= 0.0 else 1.0
					_text(c, Vector2(at.x, ly), low, 15, Color(RED, blink), 1)
					if is_instance_valid(p.rival):
						var ra: Vector2 = to_screen.call(p.rival.position)
						if screen.has_point(ra):
							var t := "प्रतिस्पर्धी"
							var tw := _wide(t, 16) + 16.0
							_box(c, Rect2(ra.x - tw * 0.5, ra.y - 54, tw, 26), Color(RED, 0.92), Color.TRANSPARENT, 6)
							_text(c, Vector2(ra.x, ra.y - 35), t, 16, Color.WHITE, 1)
				c.draw_line(Vector2(at.x, rr.end.y), Vector2(at.x, at.y - 10.0), YELLOW, 2.0)
			Seats.State.RUNNING, Seats.State.DAZED, Seats.State.FLYING:
				var at: Vector2 = to_screen.call(p.pos)
				if screen.has_point(at):
					if p.state != Seats.State.FLYING:
						_text(c, at + Vector2(2, -24), p.who, 16, Color(INK, 0.8), 1)
						_text(c, at + Vector2(0, -26), p.who, 16, p.pin, 1)
						var hint := ""
						if p.quirk == Quirks.Kind.SLEEPER and p.asleep:
							hint = "Asleep in the road. Honk!"
						elif p.quirk == Quirks.Kind.AAJI and p.state == Seats.State.RUNNING:
							hint = "Walking back. Not running."
						if hint != "":
							_text(c, at + Vector2(2, -44), hint, 15, Color(INK, 0.8), 1)
							_text(c, at + Vector2(0, -46), hint, 15, YELLOW, 1)
				else:
					var d := (p.pos - me).normalized().rotated(-turn)
					var q := (mine + d * size.y * 0.30).clamp(Vector2(60, 60), size - Vector2(60, 60))
					var n := d.orthogonal()
					_dart(c, q + d * 12, q - d * 8 + n * 9, q - d * 3, q - d * 8 - n * 9, p.pin)
					_text(c, q - d * 24 + Vector2(0, 6), p.who, 14, p.pin, 1)
			Seats.State.SEATED:
				if p.to == Vector2.INF:
					continue
				var at: Vector2 = to_screen.call(p.to)
				if screen.grow(-20.0).has_point(at):
					c.draw_line(at, at + Vector2(0, -26), INK, 4.0)
					c.draw_line(at, at + Vector2(0, -26), p.pin, 2.0)
					c.draw_circle(at + Vector2(0, -30), 9.0, INK)
					c.draw_circle(at + Vector2(0, -30), 7.0, p.pin)
					_text(c, at + Vector2(0, -44), p.to_name, 15, p.pin, 1)
				else:
					var d := (p.to - me).normalized().rotated(-turn)
					var q := (mine + d * size.y * 0.30).clamp(Vector2(60, 60), size - Vector2(60, 60))
					var n := d.orthogonal()
					_dart(c, q + d * 10, q - d * 6 + n * 7, q - d * 2, q - d * 6 - n * 7, Color(INK, 0.8))
					_dart(c, q + d * 8, q - d * 5 + n * 5, q - d * 1.5, q - d * 5 - n * 5, p.pin)
					var km := p.to.distance_to(me) / 10000.0
					_text(c, q - d * 20 + Vector2(0, 5), ("%.1f km" % km) if km >= 1.0 else "%d m" % (roundi(km * 100.0) * 10), 13, p.pin, 1, false)


## Blue municipal street-name board, bottom centre.
func _paint_plate(c: Control, size: Vector2) -> void:
	if _shown_street[0] == "" and _shown_street[1] == "":
		return
	var top: String = _shown_street[1] if _shown_street[1] != "" else _shown_street[0]
	var low: String = _shown_street[0] if _shown_street[1] != "" else ""
	var f := Game.font()
	var w := maxf(f.get_string_size(top, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x, f.get_string_size(low, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x) + 48.0
	var h := 76.0 if low != "" else 52.0
	var lift := 1.0 - pow(1.0 - clampf(_street_age * 3.0, 0.0, 1.0), 3.0)
	var r := Rect2(size.x * 0.5 - w * 0.5, size.y - 20 - h * lift, w, h)
	_box(c, r, PLATE, Color("e9f0fa"), 6, 3)
	_text(c, Vector2(size.x * 0.5, r.position.y + 37), top, 30, Color.WHITE, 1)
	if low != "":
		_text(c, Vector2(size.x * 0.5, r.position.y + 63), low, 18, Color("cfe0f7"), 1, false)


## Draw the map into r. half_m: metres from the middle to the side, or 0 for the whole city.
func _paint_map(c: Control, r: Rect2, half_m: float) -> void:
	var world := Rect2(Vector2.ZERO, city.size)
	if half_m > 0.0:
		var half := Vector2(half_m, half_m * r.size.y / r.size.x) * City.PX_PER_M
		world = Rect2(me - half, half * 2.0)
	else:
		var k := minf(r.size.x / world.size.x, r.size.y / world.size.y)
		r = Rect2(r.get_center() - world.size * k * 0.5, world.size * k)
	_box(c, r.grow(4), INK, YELLOW, 8, 3)
	c.draw_rect(r, Color("242826"))
	var zoom := r.size.x / world.size.x
	# the little map in the corner turns with the road when the road turns; the big ones never do
	var spin := turn if half_m > 0.0 and half_m < 1000.0 else 0.0
	if spin != 0.0:
		maps.paint_turned(c, r, me, zoom, spin)
	else:
		maps.paint(c, r, world)
	var put := func(p: Vector2) -> Vector2: return r.position + (p - world.position) * zoom
	if spin != 0.0:
		put = func(p: Vector2) -> Vector2: return r.get_center() + (p - me).rotated(-spin) * zoom
	if route.size() > 1:
		var line := PackedVector2Array()
		for p in route:
			var q: Vector2 = put.call(p)
			if r.has_point(q):
				if line.is_empty() or q.distance_squared_to(line[line.size() - 1]) > 4.0:
					line.append(q)
			elif line.size() > 1:
				break
			else:
				line.clear()
		if line.size() > 1:
			c.draw_polyline(line, INK, 8.0, true)
			c.draw_polyline(line, YELLOW, 4.5, true)
	var used: Array[Rect2] = []
	if goal != Vector2.INF:
		var g: Vector2 = put.call(goal)
		g = g.clamp(r.position + Vector2(9, 9), r.end - Vector2(9, 9))
		c.draw_circle(g, 9.0, INK)
		c.draw_circle(g, 6.5, RED)
		used.append(Rect2(g - Vector2(9, 9), Vector2(18, 18)))
	if seats:
		for p in seats.people:
			if p.state == Seats.State.SEATED and p.to != Vector2.INF:
				var q: Vector2 = (put.call(p.to) as Vector2).clamp(r.position + Vector2(7, 7), r.end - Vector2(7, 7))
				c.draw_circle(q, 7.0, INK)
				c.draw_circle(q, 5.0, p.pin)
			elif p.state == Seats.State.WAITING:
				var q: Vector2 = put.call(p.pos)
				if r.grow(-4).has_point(q):
					c.draw_circle(q, 5.0, INK)
					c.draw_circle(q, 3.4, YELLOW)
	var m: Vector2 = put.call(me)
	used.append(Rect2(m - Vector2(13, 13), Vector2(26, 26)))
	if half_m == 0.0 or half_m > 2000.0:
		# names, skipping any that would land on top of one already written
		for s: Array in city.suburbs:
			var p: Vector2 = put.call(Vector2(s[2], s[3]))
			if r.has_point(p):
				_area_name(c, used, p, s[0], 19 if half_m > 0.0 else 16, r)
		for l: Array in city.landmarks:
			var p: Vector2 = put.call(Vector2(l[2], l[3]))
			if r.has_point(p):
				c.draw_circle(p, 3.0 if half_m > 0.0 else 2.0, CREAM)
				_tag(c, used, p, l[0], 15 if half_m > 0.0 else 13, CREAM, r, false)
	if half_m > 0.0 and half_m < 1000.0:
		if stalls:
			for s in stalls.list:
				var p: Vector2 = put.call(s.pos)
				if r.grow(-4).has_point(p) and s.used_until < stalls.clock:
					c.draw_circle(p, 5.0, INK)
					c.draw_circle(p, 3.6, Stalls.COLOURS[s.kind])
		if pickups:
			for it: Array in pickups.items:
				var p: Vector2 = put.call(it[0])
				if r.grow(-4).has_point(p):
					c.draw_circle(p, 4.6, INK)
					c.draw_arc(p, 3.6, 0.0, TAU, 12, Pickups.RINGS[it[1]], 2.0)
		if rules:
			for z: Array in rules.zones.values():
				var p: Vector2 = put.call(z[0])
				if r.grow(-6).has_point(p):
					c.draw_arc(p, Rules.ZONE_R * zoom, 0.0, TAU, 20, Color(0.56, 0.78, 1.0, 0.55), 1.5)
			for post in rules.posts:
				var p: Vector2 = put.call(post.at)
				if not post.gone and r.grow(-4).has_point(p):
					c.draw_rect(Rect2(p - Vector2(4.5, 4.5), Vector2(9, 9)), INK)
					c.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color("4a8aff"))
			if rules.mama != null and is_instance_valid(rules.mama) and rules.mama_state != Rules.Mama.NONE:
				var p: Vector2 = (put.call(rules.mama.position) as Vector2).clamp(r.position + Vector2(7, 7), r.end - Vector2(7, 7))
				c.draw_circle(p, 6.5, INK)
				c.draw_circle(p, 4.8, Color("3a7aff") if (Time.get_ticks_msec() / 250) % 2 == 0 else Color("ff3a2e"))
			if rules.tow != null and is_instance_valid(rules.tow):
				var p: Vector2 = (put.call(rules.tow.position) as Vector2).clamp(r.position + Vector2(7, 7), r.end - Vector2(7, 7))
				c.draw_circle(p, 6.5, INK)
				c.draw_circle(p, 4.8, Color("ffb21e"))
	var d := Vector2.from_angle(my_angle - spin)
	var n := d.orthogonal()
	_dart(c, m + d * 13, m - d * 8 + n * 8.5, m - d * 4, m - d * 8 - n * 8.5, INK)
	_dart(c, m + d * 10, m - d * 6 + n * 6, m - d * 3, m - d * 6 - n * 6, Color.WHITE)


## A place's name beside its dot, if there is room (or anyway, on a dark slip, if `must`).
func _tag(c: CanvasItem, used: Array[Rect2], p: Vector2, s: String, px: int, color: Color, inside: Rect2, must: bool) -> void:
	var w := _wide(s, px, must)
	var spots: Array[Vector2] = [p + Vector2(9, px * 0.35), p + Vector2(-9 - w, px * 0.35), p + Vector2(-w * 0.5, -10), p + Vector2(-w * 0.5, px + 9)]
	for at in spots:
		if _claim(used, Rect2(at.x - 2, at.y - px, w + 4, px + 5), inside):
			if must:
				_box(c, Rect2(at.x - 6, at.y - px - 1, w + 12, px + 9), Color(INK, 0.9), Color.TRANSPARENT, 5)
			else:
				c.draw_string_outline(Game.font(false), at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, Color(INK, 0.85))
			_text(c, at, s, px, color, 0, must)
			return


func _area_name(c: CanvasItem, used: Array[Rect2], p: Vector2, s: String, px: int, inside: Rect2) -> void:
	var w := _wide(s, px)
	if _claim(used, Rect2(p.x - w * 0.5 - 4, p.y - px + 2, w + 8, px + 5), inside):
		c.draw_string_outline(Game.font(), p - Vector2(w * 0.5, 0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color(INK, 0.85))
		_text(c, p, s, px, Color(YELLOW, 0.95), 1)


## An arrowhead with a notch, as two triangles: Godot now and then fails to split it by itself.
func _dart(c: Control, tip: Vector2, left: Vector2, notch: Vector2, right: Vector2, col: Color) -> void:
	for side: Vector2 in [left, right]:
		c.draw_primitive(PackedVector2Array([tip, side, notch]), PackedColorArray([col, col, col]), PackedVector2Array())


func _claim(used: Array[Rect2], r: Rect2, inside: Rect2) -> bool:
	if not inside.encloses(r):
		return false
	for u in used:
		if u.intersects(r):
			return false
	used.append(r)
	return true


## Arrow on a ring around the rickshaw, pointing at the goal.
func _paint_pointer(c: Control, size: Vector2) -> void:
	var to := goal - me
	if to.length() < 420.0:
		return
	var d := to.normalized().rotated(-turn)
	var at: Vector2 = (to_screen.call(me) + d * size.y * 0.21).clamp(Vector2(40, 40), size - Vector2(40, 40))
	var n := d.orthogonal()
	_dart(c, at + d * 19, at - d * 11 + n * 14, at - d * 4, at - d * 11 - n * 14, Color(INK, 0.8))
	_dart(c, at + d * 14, at - d * 7 + n * 9, at - d * 2, at - d * 7 - n * 9, RED)


## Brown heritage boards over places everyone in Pune knows.
func _paint_landmarks(c: Control, size: Vector2) -> void:
	for l: Array in city.landmarks:
		var at: Vector2 = to_screen.call(Vector2(l[2], l[3]))
		if at.x < -60.0 or at.y < -40.0 or at.x > size.x + 60.0 or at.y > size.y + 40.0:
			continue
		var w := maxf(Game.font().get_string_size(l[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x, Game.font(false).get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x) + 26.0
		_box(c, Rect2(at.x - w * 0.5, at.y - 27, w, 54), Color(0.40, 0.22, 0.11, 0.90), Color("f1e2c0"), 5, 2)
		_text(c, at + Vector2(0, -2), l[1], 22, Color("fff6df"), 1)
		_text(c, at + Vector2(0, 17), l[0], 15, Color("f1dcb4"), 1, false)


## What the map knows about the buildings here, and what the Puneri painter has put up on the walls.
func _paint_names(c: Control, size: Vector2) -> void:
	if streets == null:
		return
	var used: Array[Rect2] = [Rect2(0, 0, 340, 170), Rect2(size.x - 290, 0, 290, 280), Rect2(0, size.y - 160, 340, 160)]
	var all := Rect2(Vector2(-200, -60), size + Vector2(400, 120))
	for l: Array in city.landmarks:
		var at: Vector2 = to_screen.call(Vector2(l[2], l[3]))
		if all.has_point(at):
			used.append(Rect2(at.x - 100, at.y - 30, 200, 60))
	for sq: Streets.Square in streets.squares():
		for n: Array in sq.names:
			var at: Vector2 = to_screen.call(n[0])
			if not all.has_point(at):
				continue
			var kind: int = n[1]
			if kind == PATYA:
				var rows := _wrap(n[2], 21)
				var w := 0.0
				for row in rows:
					w = maxf(w, _wide(row, 16))
				var r := Rect2(at.x - w * 0.5 - 10, at.y - rows.size() * 10 - 6, w + 20, rows.size() * 20 + 12)
				if _claim(used, r, all):
					var white := int(n[0].x) % 3 == 0
					c.draw_rect(Rect2(r.position + Vector2(3, 4), r.size), Color(0.05, 0.04, 0.1, 0.35))
					c.draw_rect(r, Color("f7f4ea") if white else Color("f6cf3a"))
					c.draw_rect(r.grow(-3), Color("2450a0") if white else Color("b02a1e"), false, 1.5)
					for i in rows.size():
						_text(c, Vector2(at.x, r.position.y + 21 + i * 20), rows[i], 16, Color("1d3f86") if white else Color("8c1a12"), 1)
				continue
			var w := _wide(n[2], 14, false)
			var r := Rect2(at.x - w * 0.5 - 14, at.y - 11, w + 24, 22)
			if _claim(used, r, all):
				_box(c, r, Color(0.09, 0.085, 0.11, 0.72), Color.TRANSPARENT, 6)
				c.draw_circle(Vector2(r.position.x + 9, at.y), 3.6, DOTS[clampi(kind, 0, 15)])
				_text(c, Vector2(r.position.x + 17, at.y + 5), n[2], 14, Color(CREAM, 0.95), 0, false)


func _paint_board(c: Control, size: Vector2) -> void:
	if _board.is_empty() or _board_age > 4.6:
		return
	var a := clampf(minf(_board_age * 5.0, (4.6 - _board_age) * 2.5), 0.0, 1.0)
	var top := 92.0 if _toast_age > 2.6 else 160.0
	var w := maxf(maxf(_wide(_board[1], 36), _wide(_board[0], 18)), _wide(_board[2], 20, false)) + 64.0
	var h := 118.0 if _board[2] != "" else 88.0
	var r := Rect2(size.x * 0.5 - w * 0.5, top - (1.0 - a) * 14.0, w, h)
	_box(c, r, Color(0.06, 0.30, 0.19, 0.95 * a), Color(0.93, 0.95, 0.90, a), 8, 3)
	_text(c, Vector2(size.x * 0.5, r.position.y + 43), _board[1], 36, Color(1, 1, 1, a), 1)
	_text(c, Vector2(size.x * 0.5, r.position.y + 68), _board[0], 18, Color(0.85, 0.94, 0.86, a), 1)
	if _board[2] != "":
		_text(c, Vector2(size.x * 0.5, r.position.y + 99), _board[2], 20, Color(1.0, 0.86, 0.42, a), 1, false)


func _paint_card(c: Control, size: Vector2) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, size), Color("14131a"))
	var mid := size * 0.5
	_text(c, mid + Vector2(0, -24), _card[0], 40, YELLOW, 1)
	_text(c, mid + Vector2(0, 26), _card[1], 26, CREAM, 1, false)


func _paint_bubbles(c: Control) -> void:
	var taken: Array[Rect2] = []
	var drawn: Array = []
	for b: Array in _bubbles:
		var at: Vector2 = to_screen.call(b[0].pos)
		var a := clampf(minf(b[2] * 10.0, (b[3] - b[2]) * 5.0), 0.0, 1.0)
		var rows: PackedStringArray = b[4]
		var w := 0.0
		for row in rows:
			w = maxf(w, _wide(row, 21))
		var h := 12.0 + rows.size() * 26.0
		var r := Rect2(at.x - w * 0.5 - 12, at.y - 30 - h, w + 24, h)
		r.position.x = clampf(r.position.x, 6.0, maxf(6.0, c.size.x - r.size.x - 6.0))
		if r.position.y < 276.0 and r.end.x > c.size.x - 276.0:
			r.position.x = c.size.x - 276.0 - r.size.x         # beside the little map, not under it
		if r.position.y < _quirk_bottom and r.position.x < _quirk_right:
			r.position.x = 332.0
		for again in 3:
			for other in taken:
				if other.intersects(r):
					r.position.y = other.position.y - r.size.y - 4.0
		taken.append(r)
		var fill := [Color(1, 0.99, 0.94, a), Color(1.0, 0.80, 0.26, a), Color(1.0, 0.66, 0.60, a)][b[5]] as Color
		# every tail goes down before any words do
		if r.end.y < at.y - 12.0:
			var tip := at + Vector2(0, -18) if at.y - r.end.y < 90.0 else Vector2(at.x, r.end.y + 14.0)
			c.draw_primitive(PackedVector2Array([Vector2(at.x - 7, r.end.y - 2), Vector2(at.x + 7, r.end.y - 2), tip]), PackedColorArray([fill, fill, fill]), PackedVector2Array())
		drawn.append([r, fill, rows, a])
	for d: Array in drawn:
		var r: Rect2 = d[0]
		_box(c, r, d[1], Color.TRANSPARENT, 9)
		for i in d[2].size():
			_text(c, Vector2(r.get_center().x, r.position.y + 25 + i * 26), d[2][i], 21, Color(INK, d[3]), 1)
	var stacked: Array[Rect2] = []
	for p: Array in _pops:
		var at: Vector2 = to_screen.call(p[0]) + Vector2(0, 66 - p[3] / p[4] * 24.0)
		var half := Game.font().get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 25).x * 0.5
		var box := Rect2(at.x - half, at.y - 26.0, half * 2.0, 32.0)
		var tries := 0
		while tries < 6 and stacked.any(func(t: Rect2) -> bool: return t.intersects(box)):
			box.position.y += 34.0             # two notes at once: one under the other, not on top
			tries += 1
		at.y = box.position.y + 26.0
		stacked.append(box)
		var a := clampf((p[4] - p[3]) * 2.5, 0.0, 1.0)
		_text(c, at + Vector2(2, 2), p[1], 25, Color(INK, a * 0.8), 1)
		_text(c, at, p[1], 25, Color(p[2], a), 1)


# --- menus -----------------------------------------------------------------------------------

func close_menu() -> void:
	if _menu:
		_menu.queue_free()
		_menu = null
	_picker = null
	picking = false
	_card = []


func _open_panel(width: float, left: bool) -> VBoxContainer:
	close_menu()
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.03, 0.06, 0.28 if left else 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(shade)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = YELLOW
	sb.set_border_width_all(0 if left else 3)
	sb.border_width_right = 6 if left else 3
	sb.set_corner_radius_all(0 if left else 16)
	sb.content_margin_left = 48
	sb.content_margin_right = 48
	sb.content_margin_top = 16 if left else 34
	sb.content_margin_bottom = 16 if left else 30
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size.x = width
	if left:
		panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		_menu.add_child(panel)
	else:
		var mid := CenterContainer.new()
		mid.set_anchors_preset(Control.PRESET_FULL_RECT)
		_menu.add_child(mid)
		mid.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	if left:
		box.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(box)
	return box


func _label(box: Container, s: String, px: int, color: Color, bold := true) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_override("font", Game.font(bold))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	box.add_child(l)
	return l


func _button(box: Container, s: String, what: String, arg := 0, note := "", tail := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size.y = 62 if note != "" else 44
	b.focus_mode = Control.FOCUS_ALL
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.bg_color = {"normal": Color("26242d"), "hover": Color("3a3325"), "pressed": Color("5a4a1e"), "focus": Color(0, 0, 0, 0)}[state]
		if state == "focus" or state == "hover":
			sb.border_color = YELLOW
			sb.set_border_width_all(2)
		b.add_theme_stylebox_override(state, sb)
	box.add_child(b)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 16
	row.offset_right = -16
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", -6)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	_label(words, s, 21, CREAM).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if note != "":
		_label(words, note, 15, Color(CREAM, 0.68), false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tail != "":
		var t := _label(row, tail, 19, YELLOW)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if what != "":
		b.pressed.connect(func() -> void: action.emit(what, arg))
	return b


func show_title(rows: Array) -> void:
	playing = false
	var box := _open_panel(610, true)
	_label(box, "मीटर डाउन", 60, YELLOW)
	_label(box, "METER DOWN  ·  six seats, three wheels, no rules", 18, CREAM, false)
	var fl := Game.flights()
	_label(box, "गल्ला ₹ %d%s" % [Game.cash(), ("      Longest flight: %s, %.1f m" % [fl[0][1], fl[0][0]]) if not fl.is_empty() else ""], 17, Color("ff9a5c"))
	_gap(box, 2)
	_button(box, "Pick your own ride   कुठे जायचं?", "pick", 0, "Any place to any other, Hinjewadi to Kharadi", "").grab_focus()
	_button(box, "Free ride", "free", 0, "No clock. Just Pune.")
	_gap(box, 2)
	_label(box, "READY-MADE RUNS", 15, YELLOW)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 7)
	scroll.add_child(list)
	for i in rows.size():
		var r: Dictionary = rows[i]
		_button(list, "%s   %s" % [r.name, r.mr], "start", i, "%s%s%s   %.1f km" % [r.from, Game.TO, r.to, r.km], r.best)
	_label(box, "W A S D or arrows  drive      Space  slide      Shift  josh burst      H  horn      Q  kick\nC  shout for passengers      X  spit pan masala (pick up pouches on the road)      Z  fire-crackers      V  hand signal\nStop by people waving: six fit, if two hang off the sides. Crash, swerve or fly a speed breaker\nand some fly out. Wait while they run back. Each pays at their stop.\nTab  map      O  map turns with you      N  place names      R  restart      M  music      F  full screen", 15, Color(CREAM, 0.8), false)
	_label(box, "Map © OpenStreetMap contributors (ODbL). Building outlines also from Microsoft (ODbL).", 12, Color(CREAM, 0.5), false)
	_label(box, "Hills: Copernicus DEM GLO-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the EU and ESA.\nLand cover: © ESA WorldCover project 2021, contains modified Copernicus Sentinel data (2021), CC BY 4.0.", 12, Color(CREAM, 0.5), false)
	if Game.web_fonts:
		_label(box, "Fonts: Inter and Tiro Devanagari Sanskrit, SIL Open Font License.", 12, Color(CREAM, 0.5), false)
	if not OS.has_feature("web"):
		var q := _button(box, "Quit", "quit")      # a browser tab is closed, not quit
		q.custom_minimum_size.y = 36


## Choose both ends of a ride on the map.
func show_picker(from: Array, to: Array) -> void:
	close_menu()
	playing = false
	picking = true
	_picker = Picker.new()
	_menu = _picker
	add_child(_picker)
	_picker.action.connect(func(what: String, arg: int) -> void: action.emit(what, arg))
	_picker.setup(self, from, to)


func measured(path: PackedVector2Array, km: float, gold: float, best: float) -> void:
	if _picker:
		_picker.measured(path, km, gold, best)


func show_loading(what: String, remark: String) -> void:
	close_menu()
	playing = false
	_card = [what, remark]


func _gap(box: Container, h: float) -> void:
	var g := Control.new()
	g.custom_minimum_size.y = h
	box.add_child(g)


func show_play() -> void:
	close_menu()
	playing = true


func show_pause(turning := false) -> void:
	var box := _open_panel(420, false)
	_label(box, "जरा थांबा", 44, YELLOW)
	_label(box, "Paused", 18, CREAM, false)
	_gap(box, 4)
	_button(box, "Carry on", "resume").grab_focus()
	_button(box, "Start this run again", "restart")
	_button(box, "Map: turns with you  (O)" if turning else "Map: north up  (O)", "turn_map")
	_button(box, "Back to the stand", "title")


func show_results(r: Dictionary) -> void:
	playing = false
	var box := _open_panel(560, false)
	_label(box, r.head, 46, YELLOW if r.ok else RED)
	_label(box, r.sub, 19, CREAM, false)
	_gap(box, 2)
	if r.ok:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		box.add_child(row)
		_label(row, clock(r.time), 58, CREAM)
		var t := _label(row, MEDAL_NAMES[r.medal] if r.medal >= 0 else "No medal", 28, MEDALS[r.medal] if r.medal >= 0 else Color(CREAM, 0.6))
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if r.prev > 0.0:
			_label(box, "New best! It was %s" % clock(r.prev) if r.time < r.prev else "Your best is %s" % clock(r.prev), 18, GREEN if r.time < r.prev else Color(CREAM, 0.75), false)
		_label(box, "Gold %s    Silver %s    Bronze %s" % [clock(r.goals[0]), clock(r.goals[1]), clock(r.goals[2])], 17, Color(CREAM, 0.7), false)
	_label(box, "%d near misses     %d bumps     %d off the footpath     top speed %d km/h" % [r.near, r.bumps, r.footpath, r.top], 17, CREAM, false)
	_label(box, r.extra, 17, CREAM, false)
	if r.mood != "":
		_label(box, r.mood, 17, Color("ffb08a"), false)
	if r.has("money"):
		_gap(box, 2)
		var parts := PackedStringArray()
		for m: Array in r.money:
			if m[1] != 0:
				parts.append(("%s ₹%d" % [m[0], m[1]]) if m[1] > 0 else "%s −₹%d" % [m[0], -m[1]])
		_label(box, "   ".join(parts) if not parts.is_empty() else "Not a rupee this time", 18, CREAM, false)
		var earned: int = r.earned
		var holds: String = ("It holds ₹%d" % r.galla) if r.galla >= 0 else "It is ₹%d short" % -r.galla
		_label(box, ("₹%d into the galla. %s" % [earned, holds]) if earned >= 0 else "₹%d out of the galla. %s" % [-earned, holds], 22, GREEN if earned > 0 else (RED if earned < 0 else CREAM))
	if r.get("flight", "") != "":
		_label(box, r.flight, 17, Color("ffb08a"), false)
	_gap(box, 4)
	if r.ok and r.more:
		_button(box, "Next run", "next").grab_focus()
		_button(box, "Run it again", "restart")
	else:
		_button(box, "Run it again", "restart").grab_focus()
		if r.own:
			_button(box, "Pick another ride", "pick")
	_button(box, "Back to the stand", "title")
	if r.has("paper"):
		# tomorrow's paper, beside the card
		var panel := box.get_parent()
		var mid := panel.get_parent()
		mid.remove_child(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 34)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		mid.add_child(row)
		row.add_child(panel)
		var paper := Control.new()
		paper.custom_minimum_size = Vector2(470, 660)
		paper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		paper.draw.connect(_paint_paper.bind(paper, r.paper))
		row.add_child(paper)


## The front page of the Pune Pipani: masthead, the big story with a photograph, and two smaller ones.
func _paint_paper(c: Control, p: Dictionary) -> void:
	var w := c.size.x
	var ink := Color("1e1b17")
	var red := Color("a8231c")
	var bold := Game.serif(true)
	var plain := Game.serif(false)
	# turned a little, as if dropped on the card
	_paper_t = Transform2D(deg_to_rad(1.4), Vector2(w * 0.5, c.size.y * 0.5)) * Transform2D(0.0, -c.size * 0.5)
	c.draw_set_transform_matrix(_paper_t)
	c.draw_rect(Rect2(Vector2(9, 11), c.size), Color(0, 0, 0, 0.4))
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color("f2ead6"))
	var x := 22.0
	var inner := w - 44.0
	c.draw_string(bold, Vector2(x, 66), "पुणे पिपाणी", HORIZONTAL_ALIGNMENT_CENTER, inner, 52, ink)
	c.draw_string(plain, Vector2(x, 92), "PUNE PIPANI  ·  Pune's loudest newspaper", HORIZONTAL_ALIGNMENT_CENTER, inner, 15, ink)
	c.draw_line(Vector2(x, 103), Vector2(w - x, 103), ink, 2.5)
	c.draw_string(plain, Vector2(x, 120), p.date, HORIZONTAL_ALIGNMENT_LEFT, inner, 13, ink)
	c.draw_string(plain, Vector2(x, 120), "₹ 2", HORIZONTAL_ALIGNMENT_RIGHT, inner, 13, ink)
	c.draw_line(Vector2(x, 128), Vector2(w - x, 128), ink, 1.0)
	c.draw_string(bold, Vector2(x, 156), p.kicker, HORIZONTAL_ALIGNMENT_LEFT, inner, 19, red)
	var y := 162.0
	var head_h := bold.get_multiline_string_size(p.head, HORIZONTAL_ALIGNMENT_LEFT, inner, 33).y
	c.draw_multiline_string(bold, Vector2(x, y + 30), p.head, HORIZONTAL_ALIGNMENT_LEFT, inner, 33, 4, ink)
	y += head_h + 6.0
	var deck_h := plain.get_multiline_string_size(p.deck, HORIZONTAL_ALIGNMENT_LEFT, inner, 17).y
	c.draw_multiline_string(plain, Vector2(x, y + 16), p.deck, HORIZONTAL_ALIGNMENT_LEFT, inner, 17, 3, ink)
	y += deck_h + 10.0
	_paint_photo(c, Rect2(x, y, inner, 168), p)
	y += 168.0 + 16.0
	c.draw_string(plain, Vector2(x, y), p.caption, HORIZONTAL_ALIGNMENT_LEFT, inner, 12, Color(ink, 0.8))
	y += 10.0
	for it: Array in p.items:
		if y > c.size.y - 60.0:
			break
		c.draw_line(Vector2(x, y), Vector2(w - x, y), ink, 1.0)
		var hh := bold.get_multiline_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, inner, 18).y
		c.draw_multiline_string(bold, Vector2(x, y + 22), it[0], HORIZONTAL_ALIGNMENT_LEFT, inner, 18, 2, ink)
		y += hh + 6.0
		var sh := plain.get_multiline_string_size(it[1], HORIZONTAL_ALIGNMENT_LEFT, inner, 14).y
		c.draw_multiline_string(plain, Vector2(x, y + 14), it[1], HORIZONTAL_ALIGNMENT_LEFT, inner, 14, 2, Color(ink, 0.9))
		y += sh + 12.0
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## The photograph: a road, the rickshaw, and whatever the story is about, printed in brown.
func _paint_photo(c: Control, r: Rect2, p: Dictionary) -> void:
	var tint := Color(0.78, 0.68, 0.55)
	c.draw_rect(r, Color("b9ab8f"))
	c.draw_rect(Rect2(r.position.x, r.position.y + 70, r.size.x, 74), Color("8f8574"))
	for k in 6:
		c.draw_rect(Rect2(r.position.x + 12 + k * 74, r.position.y + 105, 40, 4), Color("c8bda4"))
	var rick := Art.rickshaw(9)
	var at := r.position + Vector2(r.size.x * 0.36, 106)
	if p.photo == "tilt":
		# heeled over on two wheels: squashed across, its shadow left behind on the road
		var s := rick.get_size() / Art.SS
		c.draw_set_transform_matrix(_paper_t * Transform2D(-0.16, Vector2(4.6, 3.2), 0.0, at + Vector2(0, 14)))
		c.draw_texture_rect(rick, Rect2(-s * 0.5, s), false, Color(0.2, 0.18, 0.15, 0.35))
		c.draw_set_transform_matrix(_paper_t * Transform2D(-0.16, Vector2(4.6, 3.2), 0.0, at - Vector2(0, 6)))
		c.draw_texture_rect(rick, Rect2(-s * 0.5, s), false, tint)
		c.draw_set_transform_matrix(_paper_t)
	else:
		_print(c, rick, at, -0.08, 4.6, tint)
	match p.photo:
		"fly":
			var man: ImageTexture = p.look if p.look != null else Art.person("#b5473f", "", "#1f1715", 3)
			_print(c, man, r.position + Vector2(r.size.x * 0.74, 48), 0.9, 5.2, tint)
			for k in 3:
				var o := Vector2(-40 - k * 16, 26 + k * 9)
				c.draw_line(r.position + Vector2(r.size.x * 0.74, 48) + o, r.position + Vector2(r.size.x * 0.74, 48) + o + Vector2(-22, 6), Color("5a5040"), 2.0)
		"crowd":
			for side: float in [-1.0, 1.0]:
				_print(c, Art.person(["#b5473f", "#4c6b9a"][int(side > 0)], "", "#1f1715", 2), at + Vector2(-14, side * 50).rotated(-0.08), -0.08, 4.6, tint)
		"spit":
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			for k in 4:
				Spit.c_splat(c, r.position + Vector2(r.size.x * (0.6 + k * 0.09), 80 + rng.randf_range(0, 50)), rng.randf_range(10, 18), Color("6a2a20"), rng)
		"groom":
			_print(c, Art.person("#f3e2b0", "#c8342c", "#ff8a1c", 2), r.position + Vector2(r.size.x * 0.72, 92), -1.4, 6.0, tint)
		"onions":
			var rng := RandomNumberGenerator.new()
			rng.seed = 11
			for k in 16:
				Luggage.c_onion(c, r.position + Vector2(r.size.x * rng.randf_range(0.52, 0.96), rng.randf_range(60, 150)), rng.randf_range(2.6, 3.6))
		"chickens":
			var rng := RandomNumberGenerator.new()
			rng.seed = 5
			for k in 4:
				var at2 := r.position + Vector2(r.size.x * (0.6 + k * 0.1), 60 + rng.randf_range(0, 80))
				Luggage.c_chicken(c, Vector2.ZERO, rng.randf_range(0, TAU), k * 1.7, 1.0, _paper_t * Transform2D(0.0, Vector2(5.5, 5.5), 0.0, at2))
			c.draw_set_transform_matrix(_paper_t)
		"sofa":
			Luggage.c_sofa(c, _paper_t * Transform2D(0.22, Vector2(4.6, 4.6), 0.0, at + Vector2(-4, 0)), true)
			c.draw_set_transform_matrix(_paper_t)
		"tilt":
			for k in 3:
				c.draw_line(at + Vector2(-70 - k * 14, 34 - k * 4), at + Vector2(-100 - k * 14, 36 - k * 4), Color("5a5040"), 2.0)
		"push":
			for k in 3:
				_print(c, Art.person(["#b5473f", "#4c6b9a", "#27a37a"][k], "", "#1f1715", k % 2), at + Vector2(-78 - k * 4, -26 + k * 26), -0.08, 4.6, tint)
		"mama":
			_print(c, Art.mama(0), at + Vector2(4, -48), -0.08, 4.6, tint)
			_print(c, Art.person(Rules.KHAKI, "", Rules.CAP, 2), at + Vector2(66, -44), PI * 0.9, 4.6, tint)
			c.draw_rect(Rect2(at + Vector2(78, -66), Vector2(20, 14)), Color("e8e0cc"))
		"escape":
			# dust behind the rickshaw, and the mama a long way back
			for k in 4:
				c.draw_line(at + Vector2(-70 - k * 10, -14 + k * 9), at + Vector2(-120 - k * 16, -12 + k * 9), Color("5a5040"), 2.0)
			_print(c, Art.mama(1), r.position + Vector2(r.size.x * 0.12, r.size.y * 0.42), -0.08, 2.6, tint)
		"tow":
			_print(c, Art.tow(), at + Vector2(150, -10), -0.08, 4.0, tint)
			c.draw_line(at + Vector2(58, -2), at + Vector2(96, -6), Color("3a3228"), 3.0)
		"splash":
			_print(c, Art.person("#d9a441", "#b5305a", "#1f1715", 3), r.position + Vector2(r.size.x * 0.78, 52), 1.2, 5.0, tint)
			var rng := RandomNumberGenerator.new()
			rng.seed = 3
			for k in 26:
				var o := Vector2(rng.randf_range(20, 140), rng.randf_range(-70, -10))
				c.draw_circle(at + o, rng.randf_range(2.0, 4.6), Color("6f6656"))
		"dog":
			var dog_at := r.position + Vector2(r.size.x * 0.8, 120)
			_print(c, Art.dog(1), dog_at, 0.1, 6.0, tint)
			c.draw_colored_polygon(PackedVector2Array([dog_at + Vector2(30, -4), dog_at + Vector2(-30, -26), dog_at + Vector2(-80, -14), dog_at + Vector2(-82, 2), dog_at + Vector2(-30, -10), dog_at + Vector2(30, 4)]), Color("8a5a5a"))
		"cab":
			_print(c, Art.cab(), at + Vector2(10, -64), -0.08, 4.0, tint)
		"bus":
			_print(c, Art.bus(0), at + Vector2(60, -62), -0.08, 2.9, tint)
	# a halftone screen over the lot
	for yy in range(int(r.position.y) + 3, int(r.end.y), 6):
		c.draw_line(Vector2(r.position.x, yy), Vector2(r.end.x, yy), Color(1, 1, 1, 0.06), 2.0)
	c.draw_rect(r, Color("1e1b17"), false, 1.5)


func _print(c: Control, tex: ImageTexture, at: Vector2, angle: float, scale: float, tint: Color) -> void:
	var s := tex.get_size() / Art.SS
	c.draw_set_transform_matrix(_paper_t * Transform2D(angle, Vector2.ONE * scale, 0.0, at))
	c.draw_texture_rect(tex, Rect2(-s * 0.5, s), false, tint)
	c.draw_set_transform_matrix(_paper_t)

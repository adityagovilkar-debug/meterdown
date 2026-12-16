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
const MAP_SCALE := 40.0            ## world pixels per map pixel

# written by main.gd every frame
var city: City
var map_tex: Texture2D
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
var route := PackedVector2Array()
var goal := Vector2.INF
var count := ""
var fares := {"near": 0, "bumps": 0, "fines": 0}
var big_map := false
var fps_text := ""

var _face: Face
var _menu: Control
var _bubbles: Array = []           # [agent, text, age, life]
var _pops: Array = []              # [world point, text, colour, age]
var _toast := ""
var _toast_age := 99.0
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
			if list[i][3 if list == _pops else 2] > (1.1 if list == _pops else list[i][3]):
				list.remove_at(i)
	_toast_age += delta
	_street_age += delta
	if street != _shown_street and street[0] != "":
		_shown_street = street
		_street_age = 0.0
	_face.queue_redraw()


func clear_notes() -> void:
	_bubbles.clear()
	_pops.clear()
	_toast_age = 99.0


func say(agent: Agent, text: String) -> void:
	if _bubbles.size() >= 5:
		return
	for b: Array in _bubbles:
		if b[0] == agent or b[1] == text:
			return
	_bubbles.append([agent, text, 0.0, 1.5 + text.length() * 0.03])


func pop(at: Vector2, text: String, color: Color) -> void:
	_pops.append([at, text, color, 0.0])


func toast(text: String) -> void:
	_toast = text
	_toast_age = 0.0


static func clock(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


# --- painting --------------------------------------------------------------------------------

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
	if playing and to_screen.is_valid():
		_paint_landmarks(c, size)
		_paint_bubbles(c)
	if not playing:
		return
	if big_map:
		_paint_map(c, Rect2(Vector2(size.x * 0.5 - size.y * 0.46, size.y * 0.04), Vector2.ONE * size.y * 0.92), 0.0)
		return
	_paint_meter(c)
	_paint_dash(c, size)
	_paint_map(c, Rect2(size.x - 264, 20, 244, 244), 620.0)
	_paint_plate(c, size)
	if goal != Vector2.INF:
		_paint_pointer(c, size)
	if _toast_age < 2.6:
		var a := clampf(minf(_toast_age * 6.0, (2.6 - _toast_age) * 2.5), 0.0, 1.0)
		var f := Game.font()
		var w := f.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
		_box(c, Rect2(size.x * 0.5 - w * 0.5 - 26, 92, w + 52, 58), Color(PANEL, 0.88 * a), Color(YELLOW, a), 10)
		_text(c, Vector2(size.x * 0.5, 133), _toast, 34, Color(CREAM, a), 1)
	if count != "":
		_text(c, Vector2(size.x * 0.5 + 4, size.y * 0.42 + 4), count, 150, Color(INK, 0.7), 1)
		_text(c, Vector2(size.x * 0.5, size.y * 0.42), count, 150, YELLOW, 1)
	if fps_text != "":
		_text(c, Vector2(20, size.y - 12), fps_text, 16, CREAM, 0, false)


## The fare meter, top left.
func _paint_meter(c: Control) -> void:
	var r := Rect2(20, 20, 300, 132)
	_box(c, r, PANEL, YELLOW, 12, 3)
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


## Speed, josh and the state of the rickshaw, bottom left.
func _paint_dash(c: Control, size: Vector2) -> void:
	var r := Rect2(20, size.y - 138, 300, 118)
	_box(c, r, PANEL, YELLOW if not boosting else RED, 12, 3)
	_text(c, r.position + Vector2(104, 74), "%d" % roundi(absf(kmh)), 62, CREAM, 2)
	_text(c, r.position + Vector2(60, 102), "km/h", 18, YELLOW, 1, false)
	var x := r.position.x + 126
	for i in 2:
		var v := josh if i == 0 else condition
		var y := r.position.y + 24 + i * 46
		var col := YELLOW if i == 0 else (GREEN if condition > 0.4 else RED)
		_text(c, Vector2(x, y + 8), "JOSH" if i == 0 else "RICKSHAW", 15, CREAM)
		_box(c, Rect2(x, y + 14, 154, 14), Color("2c2a33"), Color.TRANSPARENT, 4)
		if v > 0.02:
			_box(c, Rect2(x, y + 14, 154 * clampf(v, 0.0, 1.0), 14), col, Color.TRANSPARENT, 4)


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


## half_span: world pixels from the middle to the edge, or 0 for the whole city.
func _paint_map(c: Control, r: Rect2, half_m: float) -> void:
	if map_tex == null:
		return
	var tex := map_tex.get_size()
	var src := Rect2(Vector2.ZERO, tex)
	if half_m > 0.0:
		var half := half_m * 10.0 / MAP_SCALE
		src = Rect2(me / MAP_SCALE - Vector2(half, half), Vector2(half, half) * 2.0)
	else:
		var k := minf(r.size.x / tex.x, r.size.y / tex.y)
		r = Rect2(r.get_center() - tex * k * 0.5, tex * k)
	_box(c, r.grow(4), INK, YELLOW, 8, 3)
	c.draw_texture_rect_region(map_tex, r, src)
	var zoom := r.size.x / src.size.x
	var put := func(p: Vector2) -> Vector2: return r.position + (p / MAP_SCALE - src.position) * zoom
	if route.size() > 1:
		var line := PackedVector2Array()
		for p in route:
			var q: Vector2 = put.call(p)
			if r.has_point(q):
				line.append(q)
			elif line.size() > 1:
				break
			else:
				line.clear()
		if line.size() > 1:
			c.draw_polyline(line, INK, 8.0, true)
			c.draw_polyline(line, YELLOW, 4.5, true)
	if half_m == 0.0:
		# names, skipping any that would land on top of one already written
		var used: Array[Rect2] = []
		for l: Array in city.landmarks:
			var p: Vector2 = put.call(Vector2(l[2], l[3]))
			c.draw_circle(p, 3.0, CREAM)
			var w := Game.font(false).get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			for at: Vector2 in [p + Vector2(7, 5), p + Vector2(-7 - w, 5), p + Vector2(-w * 0.5, -8), p + Vector2(-w * 0.5, 19)]:
				if _claim(used, Rect2(at.x, at.y - 13, w, 16), r):
					_text(c, at, l[0], 15, CREAM, 0, false)
					break
		for s: Array in city.suburbs:
			var p: Vector2 = put.call(Vector2(s[2], s[3]))
			var w := Game.font().get_string_size(s[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
			if _claim(used, Rect2(p.x - w * 0.5, p.y - 17, w, 22), r):
				_text(c, p, s[1], 19, Color(YELLOW, 0.75), 1)
	if goal != Vector2.INF:
		var g: Vector2 = put.call(goal)
		g = g.clamp(r.position + Vector2(9, 9), r.end - Vector2(9, 9))
		c.draw_circle(g, 9.0, INK)
		c.draw_circle(g, 6.5, RED)
	var m: Vector2 = put.call(me)
	var d := Vector2.from_angle(my_angle)
	var n := d.orthogonal()
	_dart(c, m + d * 13, m - d * 8 + n * 8.5, m - d * 4, m - d * 8 - n * 8.5, INK)
	_dart(c, m + d * 10, m - d * 6 + n * 6, m - d * 3, m - d * 6 - n * 6, Color.WHITE)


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
	var d := to.normalized()
	var at: Vector2 = to_screen.call(me) + d * size.y * 0.21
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


func _paint_bubbles(c: Control) -> void:
	var f := Game.font()
	for b: Array in _bubbles:
		var at: Vector2 = to_screen.call(b[0].pos)
		var a := clampf(minf(b[2] * 10.0, (b[3] - b[2]) * 5.0), 0.0, 1.0)
		var w := f.get_string_size(b[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
		var r := Rect2(at.x - w * 0.5 - 12, at.y - 66, w + 24, 36)
		c.draw_colored_polygon(PackedVector2Array([Vector2(at.x - 7, r.end.y - 2), Vector2(at.x + 7, r.end.y - 2), at + Vector2(0, -18)]), Color(1, 0.99, 0.94, a))
		_box(c, r, Color(1, 0.99, 0.94, a), Color.TRANSPARENT, 9)
		_text(c, Vector2(at.x, r.position.y + 25), b[1], 21, Color(INK, a), 1)
	for p: Array in _pops:
		var at: Vector2 = to_screen.call(p[0]) - Vector2(0, 40 + p[3] * 46)
		var a := clampf((1.1 - p[3]) * 2.5, 0.0, 1.0)
		_text(c, at + Vector2(2, 2), p[1], 25, Color(INK, a * 0.8), 1)
		_text(c, at, p[1], 25, Color(p[2], a), 1)


# --- menus -----------------------------------------------------------------------------------

func close_menu() -> void:
	if _menu:
		_menu.queue_free()
		_menu = null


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
	b.pressed.connect(func() -> void: action.emit(what, arg))
	return b


func show_title(rows: Array) -> void:
	playing = false
	var box := _open_panel(610, true)
	_label(box, "तीन चाकी", 66, YELLOW)
	_label(box, "TEEN CHAKI  ·  three wheels, one city, no rules", 18, CREAM, false)
	_gap(box, 4)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var b := _button(box, "%s   %s" % [r.name, r.mr], "start", i, "%s → %s   %.1f km" % [r.from, r.to, r.km], r.best)
		if i == 0:
			b.grab_focus()
	_button(box, "Free ride", "free", 0, "No clock. Just Pune.")
	_gap(box, 4)
	_label(box, "W A S D or arrows  drive       Space  slide       Shift  josh burst\nH  horn       Tab  city map       R  restart       M  music       F  full screen", 16, Color(CREAM, 0.8), false)
	_label(box, "Streets and buildings © OpenStreetMap contributors (ODbL)", 13, Color(CREAM, 0.5), false)
	var q := _button(box, "Quit", "quit")
	q.custom_minimum_size.y = 38


func _gap(box: Container, h: float) -> void:
	var g := Control.new()
	g.custom_minimum_size.y = h
	box.add_child(g)


func show_play() -> void:
	close_menu()
	playing = true


func show_pause() -> void:
	var box := _open_panel(420, false)
	_label(box, "जरा थांबा", 44, YELLOW)
	_label(box, "Paused", 18, CREAM, false)
	_gap(box, 4)
	_button(box, "Carry on", "resume").grab_focus()
	_button(box, "Start this run again", "restart")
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
	_label(box, "%d near misses     %d bumps     %d fines (+%d s)     top speed %d km/h" % [r.near, r.bumps, r.fines, r.fines * 3, r.top], 17, CREAM, false)
	_gap(box, 4)
	if r.ok and r.more:
		_button(box, "Next run", "next").grab_focus()
		_button(box, "Run it again", "restart")
	else:
		_button(box, "Run it again", "restart").grab_focus()
	_button(box, "Back to the stand", "title")

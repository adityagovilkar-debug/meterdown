class_name Picker
extends Control
## "Pick your own ride": choose where from and where to, on the map or from the list.

signal action(what: String, arg: int)

const STEP := 1.35

var hud: Hud
var ends: Array = [[], []]          ## from and to: [name, Marathi, area, edge, along, x, y]
var now := 0                        ## which of the two the next click sets
var route := PackedVector2Array()
var km := 0.0
var gold := 0.0
var best := 0.0

var _side: VBoxContainer
var _ends: Array[Button] = []
var _about: Label
var _go: Button
var _map: Control
var _mid := Vector2.ZERO            # centre of the map view, world pixels
var _span := 1.0                    # world pixels across the map view
var _drag := false
var _moved := 0.0
var _under := Vector2.INF
var _more := false


func setup(h: Hud, from: Array, to: Array) -> void:
	hud = h
	ends = [from, to]
	now = 1 if not from.is_empty() and to.is_empty() else 0
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color("14131a")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_map = Control.new()
	_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map.offset_left = 470
	_map.clip_contents = true
	_map.draw.connect(_paint)
	_map.gui_input.connect(_on_map_input)
	_map.mouse_exited.connect(func() -> void: _under = Vector2.INF)
	add_child(_map)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1b1a21")
	sb.border_color = Hud.YELLOW
	sb.border_width_right = 5
	sb.content_margin_left = 28
	sb.content_margin_right = 26
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.custom_minimum_size.x = 470
	add_child(panel)
	_side = VBoxContainer.new()
	_side.add_theme_constant_override("separation", 8)
	panel.add_child(_side)
	hud._label(_side, "कुठे जायचं?", 40, Hud.YELLOW)
	hud._label(_side, "Click two places on the map, or pick them from the list.", 15, Color(Hud.CREAM, 0.75), false)
	for i in 2:
		var b := hud._button(_side, "", "", 0, " ")
		b.pressed.connect(_choose_end.bind(i))
		_ends.append(b)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_side.add_child(row)
	for what: Array in [["Swap", _swap], ["Surprise me", _surprise]]:
		var b := hud._button(row, what[0], "")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(what[1])
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_side.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	var areas: Array[String] = []
	for p: Array in hud.city.places:
		if not areas.has(p[2]):
			areas.append(p[2])
	for a in areas:
		hud._label(list, a.to_upper(), 14, Hud.YELLOW)
		for p: Array in hud.city.places:
			if p[2] == a:
				var b := hud._button(list, p[0], "", 0, "", p[1])
				b.custom_minimum_size.y = 34
				b.pressed.connect(_choose.bind(p))
	_about = hud._label(_side, "", 18, Hud.CREAM, false)
	_about.custom_minimum_size.y = 46
	_go = hud._button(_side, "चला!   Go", "ride")
	_go.custom_minimum_size.y = 54
	var out := hud._button(_side, "Back to the stand", "title")
	out.custom_minimum_size.y = 36
	_mid = hud.city.size * 0.5
	_span = hud.city.size.x * 1.02
	_show_ends()
	_ask()


func _process(_delta: float) -> void:
	if _more:
		_more = false
		_map.queue_redraw()


func _choose_end(i: int) -> void:
	now = i
	_show_ends()


func _choose(p: Array) -> void:
	ends[now] = p
	now = 1 - now if ends[1 - now].is_empty() or now == 0 else now
	_show_ends()
	_ask()


func _swap() -> void:
	ends.reverse()
	_show_ends()
	_ask()


func _surprise() -> void:
	var all: Array = hud.city.places
	for guard in 60:
		ends = [all.pick_random(), all.pick_random()]
		var d := Vector2(ends[0][5], ends[0][6]).distance_to(Vector2(ends[1][5], ends[1][6]))
		if d > 18000.0 and d < 130000.0:
			break
	_show_ends()
	_ask()


func _show_ends() -> void:
	for i in 2:
		var words: Control = _ends[i].get_child(0).get_child(0)
		var top: Label = words.get_child(0)
		var low: Label = words.get_child(1)
		top.text = ("From: " if i == 0 else "To: ") + (ends[i][0] if not ends[i].is_empty() else "choose a place")
		low.text = ends[i][2] if not ends[i].is_empty() else ("next click sets this" if now == i else " ")
		var sb: StyleBoxFlat = _ends[i].get_theme_stylebox("normal")
		sb.border_color = Hud.YELLOW if now == i else Color(Hud.CREAM, 0.15)
		sb.set_border_width_all(2)
	_go.disabled = true
	_go.modulate.a = 0.4


func _ask() -> void:
	route.clear()
	km = 0.0
	if ends[0].is_empty() or ends[1].is_empty():
		_about.text = ""
	elif ends[0][3] == ends[1][3] and absf(ends[0][4] - ends[1][4]) < 900.0:
		_about.text = "That is right here. Walk."
	else:
		_about.text = "Asking somebody at the corner…"
		hud.pick_from = ends[0]
		hud.pick_to = ends[1]
		action.emit("measure", 0)
	_map.queue_redraw()


## main.gd calls this when the way has been found.
func measured(path: PackedVector2Array, how_far: float, gold_time: float, best_time: float) -> void:
	route = path
	km = how_far
	_about.text = "%.1f km.  Gold if you make it in %s" % [km, Hud.clock(gold_time)]
	if best_time > 0.0:
		_about.text += "\nYour best so far is %s" % Hud.clock(best_time)
	_go.disabled = false
	_go.modulate.a = 1.0
	_go.grab_focus()
	_map.queue_redraw()


# --- the map ---------------------------------------------------------------------------------

func _world() -> Rect2:
	var s := _map.size
	var span := Vector2(_span, _span * s.y / maxf(1.0, s.x))
	return Rect2(_mid - span * 0.5, span)


func _on_map_input(event: InputEvent) -> void:
	var w := _world()
	var k := w.size.x / maxf(1.0, _map.size.x)
	if event is InputEventMouseMotion:
		_under = w.position + event.position * k
		if _drag:
			_moved += event.relative.length()
			_mid -= event.relative * k
			_hold()
		_map.queue_redraw()
	elif event is InputEventMouseButton:
		var at: Vector2 = w.position + event.position * k
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom(1.0 / STEP, at)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom(STEP, at)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_drag = true
				_moved = 0.0
			else:
				_drag = false
				if _moved < 6.0:
					_pick(at, k)


func _zoom(f: float, at: Vector2) -> void:
	var was := _span
	_span = clampf(_span * f, 14000.0, hud.city.size.x * 1.02)
	_mid = at + (_mid - at) * (_span / was)
	_hold()
	_map.queue_redraw()


func _hold() -> void:
	_mid = _mid.clamp(Vector2.ZERO, hud.city.size)


func _nearest(at: Vector2, reach: float) -> Array:
	var best_p: Array = []
	var best_d := reach
	for p: Array in hud.city.places:
		var d := at.distance_to(Vector2(p[5], p[6]))
		if d < best_d:
			best_d = d
			best_p = p
	return best_p


## A named place if one is close to the click, or else the road that was clicked on.
func _pick(at: Vector2, k: float) -> void:
	var p := _nearest(at, 14.0 * k)
	if p.is_empty():
		var c := hud.city
		for ring: float in [0.0, 300.0, 700.0]:
			for a in 8:
				c.nearest(at + Vector2.from_angle(a * TAU / 8.0) * ring, true)
				if c.near_edge >= 0:
					break
			if c.near_edge >= 0:
				break
		if c.near_edge < 0:
			p = _nearest(at, 1e9)
		else:
			var e := c.near_edge
			var along := c.near_along
			c.locate(e * 2, along)
			var area := c.area_at(c.at_point)
			var n: Array = c.road_name(e)
			p = ["%s, %s" % [n[0], area[0]] if n[0] != "" else area[0], area[1], area[0], e, along, c.at_point.x, c.at_point.y]
	_choose(p)


func _paint() -> void:
	var r := Rect2(Vector2.ZERO, _map.size)
	var w := _world()
	hud.maps.paint(_map, r, w)
	var zoom := r.size.x / w.size.x
	var put := func(p: Vector2) -> Vector2: return (p - w.position) * zoom
	if route.size() > 1:
		var line := PackedVector2Array()
		for p in route:
			var q: Vector2 = put.call(p)
			if line.is_empty() or q.distance_squared_to(line[line.size() - 1]) > 9.0:
				line.append(q)
		if line.size() > 1:
			_map.draw_polyline(line, Hud.INK, 9.0, true)
			_map.draw_polyline(line, Hud.YELLOW, 5.0, true)
	var used: Array[Rect2] = []
	for i in 2:
		if not ends[i].is_empty():
			var q: Vector2 = put.call(Vector2(ends[i][5], ends[i][6]))
			_map.draw_circle(q, 10.0, Hud.INK)
			_map.draw_circle(q, 7.5, Hud.GREEN if i == 0 else Hud.RED)
			hud._tag(_map, used, q, ends[i][0], 18, Color.WHITE, r, true)
	var over := _nearest(_under, 14.0 / zoom) if _under != Vector2.INF else []
	if not over.is_empty():
		var q: Vector2 = put.call(Vector2(over[5], over[6]))
		_map.draw_circle(q, 7.0, Hud.YELLOW)
		hud._tag(_map, used, q, over[0], 18, Hud.YELLOW, r, true)
	for p: Array in hud.city.places:
		var q: Vector2 = put.call(Vector2(p[5], p[6]))
		if r.has_point(q):
			_map.draw_circle(q, 3.4, Hud.CREAM)
	for s: Array in hud.city.suburbs:
		if s[4] >= (0.95 if _span > 180000.0 else 0.0):
			var q: Vector2 = put.call(Vector2(s[2], s[3]))
			if r.has_point(q):
				hud._area_name(_map, used, q, s[0], 17, r)
	for p: Array in hud.city.places:
		var q: Vector2 = put.call(Vector2(p[5], p[6]))
		if r.has_point(q) and p != ends[0] and p != ends[1] and p != over:
			hud._tag(_map, used, q, p[0], 14, Color(Hud.CREAM, 0.9), r, false)
	hud._text(_map, Vector2(r.end.x - 14, r.end.y - 14), "Wheel to zoom, drag to move", 14, Color(Hud.CREAM, 0.6), 2, false)
	_more = hud.maps._loads > 0            # sharper tiles are still on their way: look again next frame

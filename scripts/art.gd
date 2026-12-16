class_name Art
extends RefCounted
## All artwork, drawn in code as small vector pictures (no image files). Everything faces right (+x)
## and is measured in game pixels; textures are made 4× larger and shrunk smoothly when drawn, which
## gives the soft pixel look when vehicles turn.

const SS := 4.0     ## how much larger than life each texture is made

static var _cache := {}


static func _tex(key: String, w: float, h: float, body: String) -> ImageTexture:
	var img := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s">%s</svg>' % [w, h, w, h, body]
	if img.load_svg_from_string(svg, SS) != OK:
		push_error("bad picture: " + key)
		return null
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


static func clear() -> void:
	_cache.clear()


static func _dark(c: String, f := 0.7) -> String:
	return "#" + Color(c).darkened(1.0 - f).to_html(false)


static func _light(c: String, f := 0.25) -> String:
	return "#" + Color(c).lightened(f).to_html(false)


# --- three wheels ----------------------------------------------------------------------------

## look: 0 plain, 1 CNG green band, 2 roof poster, 3 patched, 4 a rival from another stand, 9 the player's own.
static func rickshaw(look := 0) -> ImageTexture:
	var key := "rick%d" % look
	if _cache.has(key):
		return _cache[key]
	var hoods: Array[String] = ["#f0b422", "#eeb11c", "#f3bb31", "#d9a12a"]
	var hood := hoods[look] if look < 4 else ("#d23a2c" if look == 4 else "#ffbe1a")      # 4: a rival's red roof
	var s := '<rect x="4" y="0.8" width="6" height="2.4" rx="1" fill="#101013"/><rect x="4" y="13.8" width="6" height="2.4" rx="1" fill="#101013"/>'
	s += '<path d="M2 4 Q1 8.5 2 13 L17.5 14.6 Q25 13 27.6 8.5 Q25 4 17.5 2.4 Z" fill="#1b1a1e" stroke="#0c0c0e" stroke-width="0.7"/>'
	s += '<path d="M19 4.6 Q24 5.6 25.8 8.5 Q24 11.4 19 12.4 Z" fill="%s"/>' % ("#26262b" if look != 9 else "#2d5c3a")
	s += '<rect x="18.6" y="0.9" width="1.6" height="1.6" fill="#c9ccd0"/><rect x="18.6" y="14.5" width="1.6" height="1.6" fill="#c9ccd0"/>'
	s += '<path d="M17.6 3.2 L20.6 4.4 Q21.6 8.5 20.6 12.6 L17.6 13.8 Z" fill="#a8c6cf" stroke="#15151a" stroke-width="0.6"/>'
	s += '<rect x="2.2" y="2.4" width="16" height="12.2" rx="2.6" fill="%s" stroke="#17161a" stroke-width="0.7"/>' % hood
	s += '<rect x="2.8" y="12" width="14.8" height="2.1" rx="1" fill="%s"/>' % _dark(hood, 0.78)
	s += '<rect x="3" y="3" width="14.4" height="1.5" rx="0.7" fill="%s"/>' % _light(hood, 0.35)
	for x: float in [6.6, 10.8, 15.0]:
		s += '<rect x="%s" y="2.9" width="0.8" height="11.2" fill="%s"/>' % [x, _dark(hood, 0.82)]
	s += '<circle cx="26" cy="8.5" r="1.1" fill="#fff3c4"/>'
	match look:
		1:
			s += '<rect x="2.6" y="7.3" width="15.2" height="2.4" fill="#3c8a4a"/>'
		2:
			s += '<rect x="7.6" y="4.8" width="7" height="7.2" fill="#e9e3d2"/><rect x="8.4" y="5.6" width="5.4" height="2.4" fill="#c73b4a"/><rect x="8.4" y="9" width="5.4" height="1.2" fill="#37517c"/>'
		3:
			s += '<rect x="4" y="5.4" width="4.6" height="4" fill="#8a8f98"/><rect x="10.6" y="9" width="3.4" height="3" fill="#c98f1d"/>'
		4:
			# a rival stand's rickshaw: red roof, yellow racing stripes, and a saffron flag on the roof
			s += '<path d="M2.6 6.4 L17.8 6.4 L17.8 7.6 L2.6 7.6 Z M2.6 9.4 L17.8 9.4 L17.8 10.6 L2.6 10.6 Z" fill="#ffd23a"/>'
			s += '<path d="M14.2 3.2 L14.2 -0.4 L19.4 0.6 L14.2 1.8" fill="#ff8a1c" stroke="#5a3a1a" stroke-width="0.4"/>'
		9:
			s += '<rect x="2.6" y="4.6" width="15.2" height="1.5" fill="#c8362f"/><rect x="2.6" y="10.9" width="15.2" height="1.5" fill="#c8362f"/>'
			for k in 6:
				var a := k * TAU / 6.0
				var ex := 9.8 + cos(a) * 1.9
				var ey := 8.5 + sin(a) * 1.9
				s += '<ellipse cx="%s" cy="%s" rx="1.7" ry="1.05" fill="#e8508a" transform="rotate(%s %s %s)"/>' % [ex, ey, rad_to_deg(a), ex, ey]
			s += '<circle cx="9.8" cy="8.5" r="1.1" fill="#fff0b0"/>'
			for k in 6:
				var y := 3.9 + k * 1.84
				s += '<circle cx="%s" cy="%s" r="1.05" fill="%s"/>' % [21.3 + 0.8 * cos((y - 8.5) * 0.3), y, "#ff8a1c" if k % 2 else "#ffc229"]
	return _tex(key, 29, 17, s)


# --- two wheels ------------------------------------------------------------------------------

## rider: 0 bare head, 1 helmet, 2 face wrapped in a scarf, 3 a family of four (a child standing in front,
## the mother behind with the baby), 4 three college boys on one seat. pillion: shirt of someone behind,
## "box" and a colour for a delivery box, or "".
static func scooter(paint: String, shirt: String, rider: int, head: String, pillion := "") -> ImageTexture:
	var key := "scoot%s%s%d%s%s" % [paint, shirt, rider, head, pillion]
	if _cache.has(key):
		return _cache[key]
	var s := _scooter_body(paint)
	if pillion.begins_with("box"):
		var c := pillion.substr(3)
		s += '<rect x="0.6" y="1.2" width="6.6" height="7.6" rx="0.8" fill="%s" stroke="%s" stroke-width="0.6"/><rect x="1.8" y="4.1" width="4.2" height="1.8" fill="#fbf6ea"/><path d="M0.9 2.6 L7 2.6" stroke="%s" stroke-width="0.5"/>' % [c, _dark(c, 0.5), _light(c, 0.35)]
	elif pillion != "":
		s += '<ellipse cx="5.2" cy="5" rx="2" ry="3.1" fill="%s" stroke="#1a1718" stroke-width="0.4"/><circle cx="5.6" cy="5" r="1.7" fill="#241a18"/>' % pillion
	s += '<path d="M9.4 2.4 L14.2 1.6 M9.4 7.6 L14.2 8.4" stroke="%s" stroke-width="1.3" stroke-linecap="round"/>' % shirt
	s += '<ellipse cx="8.9" cy="5" rx="2.1" ry="3.3" fill="%s" stroke="#1a1718" stroke-width="0.4"/>' % shirt
	if rider == 3:
		s += '<ellipse cx="4.6" cy="5" rx="2.2" ry="3.3" fill="%s" stroke="#1a1718" stroke-width="0.4"/><circle cx="5" cy="5" r="1.7" fill="#241a18"/><circle cx="3.6" cy="6.6" r="1.1" fill="#2a1d1a"/>' % head
		s += '<circle cx="9.5" cy="5" r="1.8" fill="#1f1715"/><circle cx="12.6" cy="5" r="1.3" fill="#2a1d1a"/><circle cx="13.2" cy="5" r="0.6" fill="#a9734f"/>'
	elif rider == 4:
		for k in 3:
			s += '<ellipse cx="%s" cy="5" rx="1.9" ry="3.1" fill="%s" stroke="#1a1718" stroke-width="0.4"/><circle cx="%s" cy="5" r="1.6" fill="#1f1715"/>' % [3.4 + k * 2.8, [shirt, head, "#e8e4da"][k], 3.8 + k * 2.8]
	elif rider == 2:
		s += '<circle cx="9.5" cy="5" r="2.1" fill="%s"/><path d="M8 5 L5.6 3.9 L5.8 6.3 Z" fill="%s"/><rect x="10.5" y="4.1" width="0.9" height="1.8" fill="#2a1d1a"/>' % [head, _dark(head, 0.8)]
	elif rider == 1:
		s += '<circle cx="9.5" cy="5" r="2.1" fill="%s" stroke="#151518" stroke-width="0.3"/><path d="M10.6 3.6 Q11.8 5 10.6 6.4 Z" fill="#20242b"/><circle cx="8.9" cy="4.3" r="0.6" fill="%s"/>' % [head, _light(head, 0.5)]
	else:
		s += '<circle cx="9.5" cy="5" r="1.8" fill="#1f1715"/><circle cx="10.4" cy="5" r="1.1" fill="#a9734f"/>'
	return _tex(key, 20, 10, s)


static func _scooter_body(paint: String) -> String:
	return '<rect x="0.8" y="4.1" width="4" height="1.8" rx="0.9" fill="#111"/><rect x="15" y="4.1" width="4.2" height="1.8" rx="0.9" fill="#111"/>' \
		+ '<path d="M2.4 3.6 Q2 5 2.4 6.4 L11 7 L16.4 6 Q17.6 5 16.4 4 L11 3 Z" fill="%s" stroke="#141316" stroke-width="0.5"/>' % paint \
		+ '<rect x="4" y="3.9" width="7" height="2.2" rx="1" fill="#1d1b1e"/><rect x="14" y="1.2" width="0.9" height="7.6" rx="0.4" fill="#2a2a2e"/>' \
		+ '<circle cx="16.6" cy="5" r="0.7" fill="#fff2c0"/>'


static func parked(paint: String) -> ImageTexture:
	var key := "park" + paint
	return _cache[key] if _cache.has(key) else _tex(key, 20, 10, _scooter_body(paint))


static func fallen(paint: String) -> ImageTexture:
	var key := "fall" + paint
	if _cache.has(key):
		return _cache[key]
	var s := '<circle cx="3.6" cy="7" r="2.7" fill="#141416"/><circle cx="3.6" cy="7" r="1.1" fill="#9a9a9a"/><circle cx="16.4" cy="7" r="2.7" fill="#141416"/><circle cx="16.4" cy="7" r="1.1" fill="#9a9a9a"/>'
	s += '<path d="M2 5 L8 3.4 L9.6 5.6 L13 5.6 L14.2 1.4 L16 1.6 L16.6 6 L14.6 6.6 L13 8 L6 8 Z" fill="%s" stroke="#141316" stroke-width="0.5"/>' % paint
	return _tex(key, 20, 10, s)


static func cycle(shirt: String) -> ImageTexture:
	var key := "cyc" + shirt
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="0.6" y="4.5" width="5.6" height="1" fill="#161616"/><rect x="12" y="4.5" width="5.6" height="1" fill="#161616"/><rect x="5" y="4.6" width="9" height="0.8" fill="#37517c"/>'
	s += '<rect x="13" y="2" width="0.8" height="6" fill="#555"/><rect x="0.8" y="3" width="4.4" height="4" fill="#9c7a4a"/>'
	s += '<path d="M8.6 2.8 L13 2.4 M8.6 7.2 L13 7.6" stroke="#a9734f" stroke-width="1"/><ellipse cx="8" cy="5" rx="1.9" ry="3" fill="%s"/><circle cx="8.6" cy="5" r="1.7" fill="#eee8d8"/>' % shirt
	return _tex(key, 18, 10, s)


# --- four wheels and more --------------------------------------------------------------------

## kind: 0 hatchback, 1 saloon, 2 SUV, 3 hired cab with a roof carrier, 4 a school van full of children.
static func car(paint: String, kind := 0) -> ImageTexture:
	var key := "car%s%d" % [paint, kind]
	if _cache.has(key):
		return _cache[key]
	var widths: Array[float] = [38.0, 43.0, 45.0, 42.0, 40.0]
	var heights: Array[float] = [17.0, 18.0, 20.0, 18.0, 19.0]
	return _tex(key, widths[kind], heights[kind], _car_svg(paint, kind))


## An app cab: a shiny white hatchback with the company's magenta down its sides and its sign on the roof.
## The company is made up: SurgeCab.
static func cab() -> ImageTexture:
	if _cache.has("cab"):
		return _cache["cab"]
	var s := _car_svg("#f7f7f4", 0)
	s += '<rect x="4" y="1.5" width="28" height="1.1" fill="#c22a8c"/><rect x="4" y="14.4" width="28" height="1.1" fill="#c22a8c"/>'
	s += '<rect x="12.6" y="6.4" width="5.6" height="4.2" rx="0.9" fill="#c22a8c" stroke="#5a1040" stroke-width="0.4"/><rect x="13.6" y="7.5" width="3.6" height="2" rx="0.4" fill="#ffe2f4"/>'
	s += '<circle cx="31" cy="8.5" r="2.2" fill="#9ff0ff" opacity="0.18"/>'
	return _tex("cab", 38, 17, s)


static func _car_svg(paint: String, kind: int) -> String:
	var widths: Array[float] = [38.0, 43.0, 45.0, 42.0, 40.0]
	var heights: Array[float] = [17.0, 18.0, 20.0, 18.0, 19.0]
	var backs: Array[float] = [0.12, 0.22, 0.1, 0.2, 0.05]
	var w := widths[kind]
	var h := heights[kind]
	var s := '<rect x="%s" y="0.2" width="6" height="%s" rx="1" fill="#111"/><rect x="%s" y="0.2" width="6" height="%s" rx="1" fill="#111"/>' % [w * 0.14, h - 0.4, w * 0.72, h - 0.4]
	s += '<path d="M3 1.2 Q0.8 1.6 0.8 4 L0.8 %s Q0.8 %s 3 %s L%s %s Q%s %s %s %s Q%s %s %s 1.2 Z" fill="%s" stroke="%s" stroke-width="0.8"/>' % [
		h - 4, h - 1.6, h - 1.2, w - 7, h - 1.2, w - 1, h - 2.4, w - 0.8, h * 0.5, w - 1, 2.4, w - 7, paint, _dark(paint, 0.45)]
	var r0 := backs[kind] * w       # rear glass … windscreen
	var r1 := w * 0.66
	s += '<path d="M%s 2.8 L%s 2.4 L%s 3.6 L%s %s L%s %s L%s %s Z" fill="#26303a"/>' % [r0, r1, r1 + 5.5, r1 + 5.5, h - 3.6, r1, h - 2.4, r0, h - 2.8]
	s += '<rect x="%s" y="3.5" width="%s" height="%s" rx="1.4" fill="%s"/>' % [r0 + 3.2, r1 - r0 - 4.4, h - 7, _light(paint, 0.12)]
	s += '<path d="M%s 4.4 L%s 5 L%s %s L%s %s Z" fill="#7f9caa" opacity="0.8"/>' % [r1 + 0.6, r1 + 4.4, r1 + 4.4, h * 0.45, r1 + 0.6, h * 0.5]
	if kind == 2:
		s += '<rect x="%s" y="4" width="%s" height="0.9" fill="#44484d"/><rect x="%s" y="%s" width="%s" height="0.9" fill="#44484d"/>' % [r0 + 4, r1 - r0 - 7, r0 + 4, h - 4.9, r1 - r0 - 7]
	if kind == 4:
		for k in 6:
			for side: float in [3.6, h - 3.6]:
				s += '<circle cx="%s" cy="%s" r="1.25" fill="#1f1715"/>' % [r0 + 5.0 + k * 3.9, side]
		s += '<rect x="%s" y="%s" width="10" height="3" fill="#26262b"/>' % [r0 + 9.0, h * 0.5 - 1.5]
	if kind == 3:
		for k in 4:
			s += '<rect x="%s" y="4" width="0.9" height="%s" fill="#5b5f63"/>' % [r0 + 5.0 + k * 3.6, h - 8.0]
		s += '<rect x="%s" y="4" width="13" height="0.9" fill="#5b5f63"/><rect x="%s" y="%s" width="13" height="0.9" fill="#5b5f63"/><rect x="0.6" y="%s" width="1.5" height="5" fill="#f2c62a"/>' % [r0 + 4.4, r0 + 4.4, h - 4.9, h * 0.5 - 2.5]
	s += '<rect x="%s" y="2.2" width="1.8" height="2.6" rx="0.6" fill="#fff6d6"/><rect x="%s" y="%s" width="1.8" height="2.6" rx="0.6" fill="#fff6d6"/>' % [w - 3.4, w - 3.4, h - 4.8]
	s += '<rect x="0.9" y="2.4" width="1.3" height="2.8" fill="#d5362e"/><rect x="0.9" y="%s" width="1.3" height="2.8" fill="#d5362e"/>' % [h - 5.2]
	return s


static func bus(look := 0) -> ImageTexture:
	var key := "bus%d" % look
	if _cache.has(key):
		return _cache[key]
	# 0–2 city buses, 3 electric, 4 office coach, 5 school bus
	var mains: Array[String] = ["#c9342c", "#3f9aa8", "#c9342c", "#4fa870", "#f1f2f0", "#f2b92a"]
	var bands: Array[String] = ["#f0dfae", "#eef3ee", "#e8b33a", "#e6f1ea", "#dfe6ea", "#f6cf5a"]
	var main := mains[look]
	var band := bands[look]
	var s := '<rect x="20" y="0.3" width="11" height="26.4" rx="1.5" fill="#111"/><rect x="82" y="0.3" width="10" height="26.4" rx="1.5" fill="#111"/>'
	s += '<rect x="1" y="1.4" width="109" height="24.2" rx="3.4" fill="%s" stroke="%s" stroke-width="1"/>' % [main, _dark(main, 0.45)]
	s += '<rect x="4" y="4.6" width="98" height="17.8" rx="2" fill="%s"/>' % band
	s += '<rect x="6" y="6.6" width="94" height="13.8" rx="1.6" fill="%s"/>' % _light(band, 0.3)
	s += '<path d="M104 4 L108.6 5.6 L108.6 21.4 L104 23 Z" fill="#22303a"/><path d="M105 5.4 L107.6 6.4 L107.6 12 L105 12.6 Z" fill="#83a6b4"/>'
	for x: float in [18.0, 46.0, 74.0]:
		s += '<rect x="%s" y="9" width="11" height="9" rx="1" fill="%s" stroke="#8f8a7c" stroke-width="0.6"/>' % [x, _dark(band, 0.86)]
	s += '<rect x="33" y="8.6" width="9" height="9.8" fill="#8d9296"/><rect x="34.4" y="10" width="6.2" height="7" fill="#6b7074"/>'
	if look == 4:
		s += '<path d="M10 1.6 L30 1.6 L18 25.4 L2 25.4 Z" fill="#2f6fb0" opacity="0.85"/><path d="M34 1.6 L40 1.6 L28 25.4 L22 25.4 Z" fill="#2f6fb0" opacity="0.6"/>'
	elif look == 5:
		s += '<rect x="4" y="12.6" width="98" height="1.8" fill="#26262b"/><rect x="46" y="4.6" width="30" height="6" fill="#26262b"/><rect x="48" y="6.6" width="26" height="1.8" fill="#f6cf5a"/>'
	elif look == 3:
		s += '<path d="M50 13.5 q6 -9 16 -6 q-2 9 -16 6" fill="#3c8a4a"/>'
	s += '<rect x="1" y="4" width="1.6" height="4" fill="#ffb02e"/><rect x="1" y="19" width="1.6" height="4" fill="#ffb02e"/>'
	return _tex(key, 111, 27, s)


## Small goods carrier. load_kind: 0 crates, 1 tarpaulin, 2 gas cylinders, 3 sugarcane, 4 water jars,
## 5 somebody's entire household.
static func tempo(paint: String, load_kind := 0) -> ImageTexture:
	var key := "tempo%s%d" % [paint, load_kind]
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="5" y="0.3" width="6" height="16.4" rx="1" fill="#111"/><rect x="28" y="0.3" width="5.4" height="16.4" rx="1" fill="#111"/>'
	s += '<rect x="1" y="1.2" width="25" height="14.6" rx="1" fill="#57432f" stroke="#2c2118" stroke-width="0.8"/>'
	var crates: Array[String] = ["#c9924a", "#d8a65c", "#b97f3c", "#d06a3a"]
	match load_kind:
		0:
			for i in 4:
				for j in 2:
					s += '<rect x="%s" y="%s" width="5" height="5.6" fill="%s" stroke="#4a3520" stroke-width="0.5"/>' % [2.4 + i * 5.7, 2.6 + j * 6.2, crates[(i + j * 3) % 4]]
		1:
			s += '<path d="M1.6 2 L25 2 L25.4 15 L1.6 15 Z" fill="#3f78b0"/><path d="M4 2 L7 15 M11 2 L12 15 M19 2 L18 15" stroke="#2c5a88" stroke-width="0.9"/>'
		2:
			for i in 5:
				for j in 3:
					s += '<circle cx="%s" cy="%s" r="2.1" fill="#c8402e" stroke="#7c2118" stroke-width="0.4"/>' % [3.9 + i * 4.7, 3.9 + j * 4.6]
		3:
			for j in 8:
				s += '<rect x="0.2" y="%s" width="%s" height="1.4" fill="%s"/>' % [2 + j * 1.6, 24 + (j % 3), "#8aa04a" if j % 2 else "#a9b45c"]
		4:
			for i in 5:
				for j in 3:
					s += '<circle cx="%s" cy="%s" r="2.2" fill="#6fb8e0" stroke="#2f6f9a" stroke-width="0.5"/><circle cx="%s" cy="%s" r="0.8" fill="#e8f4fa"/>' % [3.9 + i * 4.7, 3.9 + j * 4.6, 3.9 + i * 4.7, 3.9 + j * 4.6]
		5:
			s += '<rect x="2" y="2" width="11" height="6" rx="1" fill="#a8404a" stroke="#5c1f26" stroke-width="0.6"/><rect x="3.4" y="4" width="8.2" height="3" fill="#c96470"/><rect x="14" y="2.2" width="10" height="8" fill="#8d9aa3" stroke="#4c565c" stroke-width="0.6"/><path d="M19 2.2 L19 10.2" stroke="#4c565c" stroke-width="0.6"/>'
			s += '<rect x="2" y="9" width="12" height="6" fill="#e8e0c8" stroke="#a89a78" stroke-width="0.5"/><path d="M5 9 L5 15 M8 9 L8 15 M11 9 L11 15" stroke="#6f8fb8" stroke-width="0.8"/><circle cx="18" cy="13" r="2" fill="#3c8a4a"/><circle cx="22.4" cy="12.8" r="1.8" fill="#d9a62e"/>'
	s += '<path d="M26.6 1.6 L34 1.6 Q37 2.4 37.2 8.5 Q37 14.6 34 15.4 L26.6 15.4 Z" fill="%s" stroke="%s" stroke-width="0.8"/>' % [paint, _dark(paint, 0.5)]
	s += '<path d="M32.4 3 L35 4 L35 13 L32.4 14 Z" fill="#25313a"/><rect x="36" y="2.6" width="1.2" height="2.4" fill="#fff1c0"/><rect x="36" y="12" width="1.2" height="2.4" fill="#fff1c0"/>'
	return _tex(key, 38, 17, s)


## look: 0 goods lorry, 1 water tanker, 2 cement mixer.
static func truck(look := 0) -> ImageTexture:
	var key := "truck%d" % look
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="8" y="0.3" width="14" height="24.4" rx="1.5" fill="#111"/><rect x="56" y="0.3" width="8" height="24.4" rx="1.5" fill="#111"/>'
	if look == 0:
		s += '<rect x="1" y="1.4" width="50" height="22.2" rx="1" fill="#8a4a24" stroke="#3f1f10" stroke-width="1"/><rect x="3.4" y="3.8" width="45.4" height="17.4" fill="#b99a66"/>'
		for i in 6:
			for j in 2:
				s += '<rect x="%s" y="%s" width="6.6" height="7.6" rx="2" fill="%s" stroke="#7c6238" stroke-width="0.5"/>' % [4.2 + i * 7.4, 4.6 + j * 8.2, "#d9c08a" if (i + j) % 2 else "#cbb079"]
	elif look == 2:
		s += '<rect x="1" y="4" width="50" height="17" fill="#2f3338"/><path d="M4 9 Q16 -1 34 2.4 Q46 5 50 9.6 L50 15.4 Q46 20 34 22.6 Q16 26 4 16 Z" fill="#e4e2da" stroke="#6b6a64" stroke-width="1"/><path d="M12 4.4 Q18 12.5 12 20.6 L18 22.4 Q25 12.5 18 2.6 Z M28 2.2 Q34 12.5 28 22.8 L34 22.2 Q40 12.5 34 2.6 Z" fill="#d8503a"/><rect x="0.4" y="9.6" width="6" height="5.8" fill="#7d8288"/>'
	else:
		s += '<rect x="1" y="4" width="50" height="17" fill="#2f3338"/><rect x="1" y="1.8" width="50" height="21.4" rx="9" fill="#3d8f6b" stroke="#1f4c38" stroke-width="1"/><rect x="5" y="5" width="42" height="4" rx="2" fill="#79bd9c"/><circle cx="26" cy="12.5" r="3.4" fill="#2a6b4e"/><circle cx="26" cy="12.5" r="2" fill="#5aa684"/><rect x="13" y="2.4" width="1.6" height="20" fill="#2a6b4e"/><rect x="38" y="2.4" width="1.6" height="20" fill="#2a6b4e"/>'
	s += '<path d="M52 1.6 L63 1.6 Q68 2.6 68.4 12.5 Q68 22.4 63 23.4 L52 23.4 Z" fill="#e2762b" stroke="#6d3210" stroke-width="1"/><rect x="53.4" y="4" width="6" height="17" fill="#f1b13c"/><path d="M61 4 L65 5.4 L65 19.6 L61 21 Z" fill="#26323b"/><rect x="66.6" y="3.4" width="1.6" height="3.4" fill="#fff1c0"/><rect x="66.6" y="18.2" width="1.6" height="3.4" fill="#fff1c0"/><rect x="59.6" y="4" width="1" height="17" fill="#3c8a4a"/>'
	return _tex(key, 69, 25, s)


# --- living things ---------------------------------------------------------------------------

static func cow(look := 0) -> ImageTexture:
	var key := "cow%d" % look
	if _cache.has(key):
		return _cache[key]
	var hides: Array[String] = ["#ece5d8", "#9c6a43", "#d8c7ab"]
	var marks: Array[String] = ["#4a3a34", "#e8dcc8", "#8a6647"]
	var hide := hides[look]
	var mark := marks[look]
	var s := '<path d="M3 6.5 Q0.6 5 0.4 9" stroke="%s" stroke-width="1" fill="none"/>' % mark
	s += '<ellipse cx="10.5" cy="6.5" rx="8" ry="4.6" fill="%s" stroke="#3c302b" stroke-width="0.6"/><ellipse cx="7" cy="5" rx="2.8" ry="2" fill="%s"/><ellipse cx="13" cy="8.6" rx="2.2" ry="1.4" fill="%s"/><ellipse cx="14" cy="6.5" rx="2.2" ry="2.6" fill="%s"/>' % [hide, mark, mark, _light(hide, 0.3)]
	s += '<path d="M19.4 4.4 Q21 1.2 22.6 2.2 M19.4 8.6 Q21 11.8 22.6 10.8" stroke="#6f6255" stroke-width="1" fill="none"/>'
	s += '<ellipse cx="20" cy="6.5" rx="3.2" ry="2.2" fill="%s" stroke="#3c302b" stroke-width="0.5"/><circle cx="22.6" cy="6.5" r="1" fill="#6b4a44"/><path d="M16.6 3.4 Q18.6 6.5 16.6 9.6" stroke="#ff8a1c" stroke-width="1.1" fill="none"/>' % hide
	return _tex(key, 24, 13, s)


static func dog(look := 0) -> ImageTexture:
	var key := "dog%d" % look
	if _cache.has(key):
		return _cache[key]
	var coats: Array[String] = ["#b98650", "#3d342f", "#d9cdb9"]
	var c := coats[look]
	return _tex(key, 12, 6, '<path d="M2 3 L0.4 1.4" stroke="%s" stroke-width="1"/><ellipse cx="5.2" cy="3" rx="3.6" ry="1.6" fill="%s" stroke="#2c2320" stroke-width="0.4"/><circle cx="9.6" cy="3" r="1.5" fill="%s"/><path d="M8.9 1.4 L9.6 2 M8.9 4.6 L9.6 4" stroke="#2c2320" stroke-width="0.7"/>' % [c, c, c])


## pose: 0 and 1 are walking steps, 2 has a hand out ("stop!"), 3 is mid-leap.
## second: colour of a sari end or dupatta, or "". pack: colour of a backpack, or "".
static func person(cloth: String, second: String, hair: String, pose: int, pack := "", skin := "#a9734f") -> ImageTexture:
	var key := "man%s%s%s%d%s%s" % [cloth, second, hair, pose, pack, skin]
	if _cache.has(key):
		return _cache[key]
	var s := ""
	match pose:
		0:
			s += '<ellipse cx="8" cy="4.6" rx="2" ry="1" fill="#2d2523"/><ellipse cx="4.4" cy="7.4" rx="2" ry="1" fill="#2d2523"/><ellipse cx="4.6" cy="2.2" rx="1.6" ry="0.9" fill="%s"/><ellipse cx="7.6" cy="9.8" rx="1.6" ry="0.9" fill="%s"/>' % [skin, skin]
		1:
			s += '<ellipse cx="4.4" cy="4.6" rx="2" ry="1" fill="#2d2523"/><ellipse cx="8" cy="7.4" rx="2" ry="1" fill="#2d2523"/><ellipse cx="7.6" cy="2.2" rx="1.6" ry="0.9" fill="%s"/><ellipse cx="4.6" cy="9.8" rx="1.6" ry="0.9" fill="%s"/>' % [skin, skin]
		2:
			s += '<ellipse cx="6" cy="4.6" rx="2" ry="1" fill="#2d2523"/><ellipse cx="6" cy="7.4" rx="2" ry="1" fill="#2d2523"/><path d="M6 2.4 L6.4 0.5 M6 9.6 L10.6 11.2" stroke="%s" stroke-width="1.5" stroke-linecap="round"/>' % skin
		3:
			s += '<path d="M6 3 L2 0.8 M6 9 L2 11.2 M6 3 L10.4 1 M6 9 L10.4 11" stroke="%s" stroke-width="1.5" stroke-linecap="round"/>' % skin
	s += '<ellipse cx="6" cy="6" rx="2.2" ry="4" fill="%s" stroke="#1e1818" stroke-width="0.45"/>' % cloth
	if second != "":
		s += '<path d="M4.4 2.8 Q8 5 6.6 9.6 L5 9.8 Q6.2 6 3.9 4 Z" fill="%s"/>' % second
	if pack != "":
		s += '<rect x="2.2" y="3.6" width="2.9" height="4.8" rx="1" fill="%s" stroke="#1e1818" stroke-width="0.4"/><path d="M7.4 4.2 L8.4 6 L7.4 7.8" stroke="#e8f0f6" stroke-width="0.6" fill="none"/>' % pack
	s += '<circle cx="6.3" cy="6" r="1.9" fill="%s"/>' % hair
	if second != "":
		s += '<circle cx="4.5" cy="6" r="1" fill="%s"/>' % _dark(hair, 0.7)
	return _tex(key, 12, 12, s)


# --- street furniture ------------------------------------------------------------------------

## kind: 1 fruit cart, 2 tea stall, 3 bus stop, 5 bin, 6 transformer, 7 hedge, 9 police barricade,
## 10 cone, 11 sand heap, 12 snack van, 13 flower seller, 14 rubbish.
static func prop(kind: int, look := 0) -> ImageTexture:
	var key := "prop%d_%d" % [kind, look]
	if _cache.has(key):
		return _cache[key]
	match kind:
		1:
			var s := '<circle cx="4" cy="1.6" r="1.6" fill="#222"/><circle cx="16" cy="1.6" r="1.6" fill="#222"/><circle cx="4" cy="12.4" r="1.6" fill="#222"/><circle cx="16" cy="12.4" r="1.6" fill="#222"/><rect x="1" y="1.6" width="18" height="10.8" fill="#8f6a3f" stroke="#4a3219" stroke-width="0.7"/>'
			var fruit: Array = [["#f2cf3a", "#e0b52a"], ["#e0662c", "#f08a3a"], ["#8fb348", "#a8c65c"], ["#c73b3b", "#dc5a4a"]][look % 4]
			for i in 6:
				for j in 3:
					s += '<circle cx="%s" cy="%s" r="1.5" fill="%s"/>' % [3.4 + i * 2.7, 4 + j * 3, fruit[(i + j) % 2]]
			return _tex(key, 20, 14, s)
		2:
			return _tex(key, 18, 14, '<rect x="1" y="3" width="16" height="10" fill="#3b6ea0" stroke="#1c3a58" stroke-width="0.8"/><rect x="2.4" y="4.4" width="13.2" height="5" fill="#b9bec2"/><circle cx="5" cy="6.8" r="1.6" fill="#555"/><circle cx="5" cy="6.8" r="1" fill="#b5763f"/><circle cx="9" cy="6.8" r="1.3" fill="#777"/><rect x="11.4" y="5.4" width="3.4" height="2.8" fill="#d8473a"/><rect x="2.4" y="10.4" width="13.2" height="1.6" fill="#e8b33a"/>')
		3:
			return _tex(key, 44, 12, '<rect x="0.6" y="0.6" width="42.8" height="10.8" rx="1" fill="#8ea3ab" stroke="#4a5a60" stroke-width="0.8"/><rect x="2" y="2" width="40" height="3" fill="#b7c8ce"/><rect x="2" y="8" width="40" height="2" fill="#c9342c"/><rect x="14" y="0.6" width="0.8" height="10.8" fill="#5f7178"/><rect x="29" y="0.6" width="0.8" height="10.8" fill="#5f7178"/>')
		5:
			return _tex(key, 8, 7, '<rect x="0.6" y="0.6" width="6.8" height="5.8" rx="1" fill="#3f7d4c" stroke="#1f4527" stroke-width="0.7"/><rect x="2" y="2" width="4" height="3" fill="#2a5534"/>')
		7:
			var s := ""
			var greens: Array[String] = ["#3f6a30", "#4f7d3a", "#628f45"]
			for i in 9:
				s += '<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % [3 + i * 2.5, 4.6 + ((i * 7 + look) % 3 - 1) * 0.9, 2.7 - (i % 3) * 0.3, greens[(i + look) % 3]]
			if look % 2:
				for i in 5:
					s += '<circle cx="%s" cy="%s" r="0.9" fill="%s"/>' % [4.4 + i * 4, 3.6 + (i % 2) * 2, ["#e0508a", "#f2b92a"][look / 2]]
			return _tex(key, 26, 9, s)
		9:
			var s := '<rect x="1" y="3" width="26" height="3.4" fill="#f2c62a" stroke="#26262b" stroke-width="0.5"/>'
			for i in 5:
				s += '<path d="M%s 3 l2.6 0 l-1.6 3.4 l-2.6 0 Z" fill="#c9342c"/>' % [4 + i * 5]
			return _tex(key, 28, 10, s + '<rect x="3" y="0.8" width="1.4" height="8" fill="#55585c"/><rect x="23.6" y="0.8" width="1.4" height="8" fill="#55585c"/>')
		10:
			return _tex(key, 8, 8, '<rect x="1" y="1" width="6" height="6" rx="1" fill="#b8431c"/><circle cx="4" cy="4" r="2.6" fill="#f26a2a"/><circle cx="4" cy="4" r="1.6" fill="#fbf0e0"/><circle cx="4" cy="4" r="0.9" fill="#f26a2a"/>')
		11:
			var c: Array = [["#b99a6a", "#d3b684"], ["#7d7a78", "#9a9794"], ["#a4553a", "#bd6c4c"], ["#b99a6a", "#d8bf90"]][look % 4]
			return _tex(key, 24, 18, '<path d="M2 10 Q3 2 12 2 Q22 3 22 10 Q21 16.6 12 16.6 Q3 16 2 10 Z" fill="%s"/><path d="M6 8 Q9 3.6 13 4 Q18 5 18 9 Q15 12 11 12 Q7 11.4 6 8 Z" fill="%s"/>' % c)
		12:
			var c: String = ["#e0662c", "#2f8a6a", "#c73b4a", "#e0b02a"][look % 4]
			return _tex(key, 34, 17, '<rect x="4" y="0.4" width="6" height="16" fill="#111"/><rect x="23" y="0.4" width="5" height="16" fill="#111"/><rect x="1" y="1.4" width="32" height="14" rx="2" fill="%s" stroke="%s" stroke-width="0.8"/><rect x="3" y="3" width="20" height="10.8" fill="%s"/><rect x="4.4" y="4.6" width="17" height="3" fill="#fbf3dc"/><rect x="4.4" y="10" width="17" height="2" fill="#3a2a20"/><circle cx="7" cy="11" r="0.9" fill="#e8b33a"/><circle cx="10" cy="11" r="0.9" fill="#e8b33a"/><circle cx="13" cy="11" r="0.9" fill="#e8b33a"/><path d="M28 3 L31.4 4 L31.4 12.8 L28 13.8 Z" fill="#25313a"/>' % [c, _dark(c, 0.5), _light(c, 0.2)])
		13:
			var s := '<rect x="1" y="2" width="16" height="10" fill="#5c4630"/>'
			var blooms: Array[String] = ["#ff8a1c", "#ffc229", "#f4f0e2", "#d8305a", "#ff9a2c"]
			for i in 6:
				for j in 4:
					s += '<circle cx="%s" cy="%s" r="1.25" fill="%s"/>' % [2.8 + i * 2.5, 3.4 + j * 2.4, blooms[(j + look) % 5]]
			return _tex(key, 18, 14, s)
		14:
			var s := ""
			var bits: Array[String] = ["#e8e4da", "#3f78b0", "#26262b", "#c9b98a", "#d8503a", "#8a8f94"]
			for i in 11:
				s += '<rect x="%s" y="%s" width="%s" height="1.6" fill="%s" transform="rotate(%d 8 6)"/>' % [3 + (i * 5 + look) % 9, 2.4 + (i * 3) % 7, 1.8 + i % 3, bits[(i + look) % 6], i * 33]
			return _tex(key, 16, 12, '<ellipse cx="8" cy="6" rx="6.6" ry="4.6" fill="#6e5f4c" opacity="0.7"/>' + s)
		15:
			var s := '<ellipse cx="9.4" cy="9.6" rx="7" ry="6.2" fill="#1c1a2a" opacity="0.3"/>'
			var greens: Array = [["#36582a", "#4b7337", "#6b9447"], ["#45602c", "#61803a", "#88a44e"], ["#2f5436", "#427046", "#5f9159"], ["#4d5f2e", "#74863e", "#9aa650"]][look % 4]
			for ring in 3:
				for i in [6, 5, 3][ring]:
					var v: Vector2 = Vector2.from_angle(i * TAU / [6, 5, 3][ring] + ring) * [4.0, 2.6, 1.2][ring]
					s += '<circle cx="%.1f" cy="%.1f" r="%s" fill="%s"/>' % [8 + v.x - ring * 0.4, 8 + v.y - ring * 0.4, [2.7, 2.1, 1.4][ring], greens[ring]]
			for i in (6 if look > 1 else 0):
				var v: Vector2 = Vector2.from_angle(i * 1.9) * (1.5 + i * 0.7)
				s += '<circle cx="%.1f" cy="%.1f" r="0.8" fill="%s"/>' % [8 + v.x, 8 + v.y, "#f0608a" if look == 2 else "#f7d04a"]
			return _tex(key, 16, 16, s)
		16:
			var s := '<rect x="1" y="1" width="26" height="9" rx="1.4" fill="#6b4a32" stroke="#b9ae9c" stroke-width="1"/>'
			var b: Array = [["#ff8a1c", "#ffc229"], ["#e0406a", "#f7a6bc"], ["#f4f0e2", "#f2c62a"], ["#b04ac0", "#e89ae0"]][look % 4]
			for i in 18:
				s += '<circle cx="%.1f" cy="%.1f" r="1.5" fill="#4b7337"/>' % [3.2 + (i % 9) * 2.7, 3.6 + (i / 9) * 3.8]
				s += '<circle cx="%.1f" cy="%.1f" r="1" fill="%s"/>' % [3.2 + (i % 9) * 2.7, 3.3 + (i / 9) * 3.8, b[(i * 5 / 3) % 2]]
			return _tex(key, 28, 11, s)
		17:
			var s := '<circle cx="1.6" cy="6" r="1.4" fill="#5a4a3a"/><circle cx="38.4" cy="6" r="1.4" fill="#5a4a3a"/><rect x="1.6" y="5.7" width="37" height="0.6" fill="#ece6d6"/>'
			var cloth: Array[String] = ["#e8405a", "#f4f1e8", "#3c78b8", "#f2b92a", "#5f9e58", "#d88ac0", "#f4f1e8", "#8a5ab0"]
			var x := 3.4
			var i := look
			while x < 34.0:
				var w: float = [3.2, 8.4, 2.4, 4.2, 6.0][i % 5]
				s += '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s"/>' % [x, 4.4 - (i % 3) * 0.6, minf(w, 37.0 - x), 3.2 + (i % 3) * 1.4, cloth[(i * 3 + look) % 8]]
				x += w + 0.7
				i += 1
			return _tex(key, 40, 12, s)
		18:
			var s := ""
			if look % 2:
				for i in 4:
					for j in 2:
						s += '<rect x="%s" y="%s" width="4.6" height="6" rx="1.4" fill="%s" stroke="#77736a" stroke-width="0.4"/>' % [1 + i * 4.8 - j, 1 + j * 6.2, "#b9b4a6" if (i + j) % 2 else "#cbc6b8"]
			else:
				for i in 8:
					for j in 5:
						s += '<rect x="%s" y="%s" width="2.2" height="2.2" fill="%s"/>' % [1 + i * 2.4, 1 + j * 2.5, ["#a8472c", "#bb5535", "#98402a"][(i * 3 + j) % 3]]
			return _tex(key, 20, 14, s)
		19:
			var s := '<circle cx="15.5" cy="15.5" r="13" fill="#1c1a2a" opacity="0.3"/>'
			for i in 5:
				s += '<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % [14 - i * 0.4, 14 - i * 0.4, 12.6 - i * 2.5, ["#a8823c", "#bd9648", "#cfa955", "#dfbd68", "#ecd084"][i]]
			for i in 18:
				var v := Vector2.from_angle(i * TAU / 18.0)
				s += '<path d="M%.1f %.1f L%.1f %.1f" stroke="#8f6d30" stroke-width="0.5"/>' % [13 + v.x * 4, 13 + v.y * 4, 14 + v.x * 12, 14 + v.y * 12]
			return _tex(key, 30, 30, s)
		20:
			var s := '<rect x="1" y="1" width="20" height="11" fill="#d9c79c" stroke="#6b4a2c" stroke-width="1.2"/>'
			for i in 9:
				s += '<path d="M%s 1.6 L%s 11.4" stroke="#b59c68" stroke-width="0.5"/>' % [2.4 + i * 2.2, 4.0 + i * 2]
			s += '<rect x="2" y="2.6" width="4" height="7.8" rx="1" fill="#f4f1e8"/><rect x="7.4" y="1.6" width="12" height="9.8" fill="%s" opacity="0.95"/>' % ["#b8342c", "#3c6ea8", "#4f8a50", "#8a5ab0"][look % 4]
			s += '<rect x="9" y="1.6" width="1.2" height="9.8" fill="#f2c62a"/><rect x="16.6" y="1.6" width="1.2" height="9.8" fill="#f2c62a"/>'
			return _tex(key, 22, 13, s)
		21:
			var s := '<rect x="4" y="14" width="76" height="13" rx="3" fill="#b98f5c" opacity="0.75"/><rect x="12" y="13" width="0.8" height="15" fill="#f4f1e8"/><rect x="71" y="13" width="0.8" height="15" fill="#f4f1e8"/>'
			for i in 3:
				s += '<rect x="8" y="%s" width="1.4" height="1.4" fill="#e8c27a"/>' % (18.2 + i * 2)
			s += '<rect x="74" y="17.4" width="4.6" height="6.2" fill="#a8472c"/><rect x="14.5" y="16" width="5.4" height="1.5" fill="#e6c98a"/><circle cx="40" cy="21" r="1" fill="#c8e04a"/>'
			var boys := [[16, 19, "#3c78b8"], [66, 24, "#e8405a"], [30, 6, "#f2b92a"], [52, 35, "#f4f1e8"], [78, 10, "#5f9e58"], [22, 34, "#8a5ab0"]]
			for b: Array in boys:
				s += '<ellipse cx="%s" cy="%s" rx="2.9" ry="2.1" fill="%s"/><circle cx="%s" cy="%s" r="1.5" fill="#2a1c14"/>' % [b[0], b[1], b[2], b[0], b[1]]
			return _tex(key, 84, 40, s)
		22:
			var s := '<rect x="1" y="1" width="10" height="10" fill="#c8654a" stroke="#7a3424" stroke-width="0.8"/><rect x="2.6" y="2.6" width="6.8" height="6.8" fill="#f0e2c4"/><rect x="3.6" y="3.6" width="4.8" height="4.8" fill="#6b4a32"/>'
			return _tex(key, 12, 12, s + '<circle cx="6" cy="6" r="2.3" fill="#3f6a30"/><circle cx="5.3" cy="5.4" r="1.3" fill="#6f9645"/><circle cx="1.8" cy="10.2" r="0.8" fill="#ffc229"/>')
		23:
			var s := ""
			var paint: Array[String] = ["#2f6fb0", "#2f6fb0", "#26262b", "#3f8fa0", "#d8dadb"]
			for i in 5:
				var p := Vector2(4 + (i % 3) * 5.6, 4 + (i / 3) * 5.8 + (i % 2))
				s += '<circle cx="%.1f" cy="%.1f" r="2.8" fill="%s" stroke="#16222e" stroke-width="0.5"/><circle cx="%.1f" cy="%.1f" r="1.9" fill="%s"/>' % [p.x, p.y, paint[(i + look) % 5], p.x, p.y, "#8fc4d8" if (i + look) % 3 == 0 else _light(paint[(i + look) % 5], 0.2)]
			return _tex(key, 19, 14, s)
		24:
			var s := '<rect x="1" y="1" width="46" height="34" rx="4" fill="#d9c48c"/><rect x="5" y="5" width="8" height="8" fill="#c73b3b"/><rect x="13" y="6.4" width="17" height="5" fill="#f2b92a"/><rect x="13" y="7.4" width="17" height="3" fill="#ffd769"/><rect x="2.6" y="7" width="2.4" height="4" fill="#3c78b8"/>'
			s += '<rect x="8" y="21" width="24" height="1.4" fill="#3c78b8"/><rect x="8" y="17" width="1.2" height="10" fill="#2a5580"/><rect x="31" y="17" width="1.2" height="10" fill="#2a5580"/><rect x="13" y="24" width="4.6" height="2.2" fill="#c73b3b"/><rect x="23" y="18" width="4.6" height="2.2" fill="#5f9e58"/>'
			s += '<circle cx="39.6" cy="25" r="5.4" fill="#5f9e58"/><path d="M39.6 19.6 V30.4 M34.2 25 H45" stroke="#f4f1e8" stroke-width="1"/><circle cx="39.6" cy="25" r="1.4" fill="#c73b3b"/>'
			return _tex(key, 48, 36, s)
		25:
			var s := ""
			var c: Array = [["#f7f2e6", "#e8405a", "#ffc229"], ["#f7f2e6", "#3c78b8", "#f7a6bc"], ["#ffc229", "#e0662c", "#f7f2e6"], ["#f7f2e6", "#5f9e58", "#b04ac0"]][look % 4]
			for i in 8:
				var v := Vector2.from_angle(i * TAU / 8.0)
				s += '<ellipse cx="%.2f" cy="%.2f" rx="2.5" ry="1.3" fill="%s" transform="rotate(%d %.2f %.2f)"/>' % [8 + v.x * 3.7, 8 + v.y * 3.7, c[1 + i % 2], i * 45, 8 + v.x * 3.7, 8 + v.y * 3.7]
				s += '<circle cx="%.2f" cy="%.2f" r="0.7" fill="%s"/>' % [8 + v.rotated(0.39).x * 6.8, 8 + v.rotated(0.39).y * 6.8, c[0]]
			return _tex(key, 16, 16, s + '<circle cx="8" cy="8" r="7.4" fill="none" stroke="%s" stroke-width="0.5"/><circle cx="8" cy="8" r="1.5" fill="%s"/>' % [c[0], c[0]])
		26:
			var s := '<rect x="7.4" y="7.4" width="11.2" height="11.2" fill="#7a4a24"/><rect x="8.8" y="8.8" width="8.4" height="8.4" fill="#e6c98a"/><circle cx="13" cy="13" r="1.8" fill="none" stroke="#a8472c" stroke-width="0.5"/>'
			for q: Array in [[9.4, 9.4], [16.6, 9.4], [9.4, 16.6], [16.6, 16.6]]:
				s += '<circle cx="%s" cy="%s" r="0.7" fill="#26262b"/>' % q
			for i in 4:
				var v := Vector2.from_angle(i * TAU / 4.0) * 9.0
				s += '<rect x="%.1f" y="%.1f" width="5" height="5" rx="1" fill="%s"/>' % [10.5 + v.x, 10.5 + v.y, ["#c73b3b", "#3c78b8"][look % 2]]
				s += '<ellipse cx="%.1f" cy="%.1f" rx="2.5" ry="2.5" fill="%s"/><circle cx="%.1f" cy="%.1f" r="1.5" fill="%s"/>' % [13 + v.x, 13 + v.y, ["#f2efe6", "#8fb0c8", "#e8d8b8", "#c9d0d8"][i], 13 + v.x, 13 + v.y, "#2a1c14" if i != look else "#d8d4cc"]
			return _tex(key, 26, 26, s)
		27:
			var s := '<ellipse cx="13" cy="13" rx="9" ry="8" fill="#1c1a2a" opacity="0.25"/>'
			for i in 7:
				s += '<path d="M12 12 Q16 8.6 23 11.4 Q16 14.4 12 12 Z" fill="%s" transform="rotate(%d 12 12)"/>' % [["#5c8f42", "#74a650", "#4c7d38"][i % 3], i * 51 + look * 13]
			return _tex(key, 24, 24, s + ('<circle cx="12" cy="12" r="2" fill="#e8c23a"/>' if look % 2 else '<circle cx="12" cy="12" r="1.4" fill="#8a6a3a"/>'))
		28:
			var c: Array = [["#2f6fb0", "#4f8fd0"], ["#e8b33a", "#f7d06a"], ["#d8503a", "#f2e6cc"], ["#3f8a5a", "#e8e4da"]][look % 4]
			var s := '<rect x="0.6" y="13" width="26.8" height="6.4" fill="#6b4a32"/>'
			for i in 12:
				s += '<circle cx="%.1f" cy="%.1f" r="1.5" fill="%s"/>' % [2.4 + (i % 6) * 4.4 + (i / 6), 15 + (i / 6) * 2.6, ["#d8473a", "#5f9e3a", "#e0662c", "#f2cf3a", "#7a3a6a", "#8fb348"][(i / 2 + look) % 6]]
			for i in 7:
				s += '<rect x="%s" y="0.6" width="4.05" height="13.4" fill="%s"/>' % [0.4 + i * 3.9, c[i % 2]]
			return _tex(key, 28, 20, s + '<rect x="0.4" y="13" width="27.4" height="1" fill="#000" opacity="0.25"/>')
		29:
			var s := ""
			for i in 10:
				s += '<rect x="%s" y="2" width="9" height="56" fill="%s"/>' % [1 + i * 8.8, ["#c8283a", "#f7ecd0"][i % 2] if look % 2 else ["#f28a1c", "#f7ecd0"][i % 2]]
			s += '<path d="M1 30 H89" stroke="#8a1a28" stroke-width="1" opacity="0.5"/><rect x="1" y="2" width="88" height="56" fill="none" stroke="#f2c62a" stroke-width="2"/>'
			for i in 22:
				s += '<circle cx="%.1f" cy="1.8" r="1.3" fill="%s"/><circle cx="%.1f" cy="58.2" r="1.3" fill="%s"/>' % [2 + i * 4.1, ["#ff8a1c", "#ffc229"][i % 2], 2 + i * 4.1, ["#ffc229", "#ff8a1c"][i % 2]]
			return _tex(key, 90, 60, s + '<circle cx="45" cy="30" r="7" fill="#ffc229"/><circle cx="45" cy="30" r="4.6" fill="#c8283a"/><circle cx="45" cy="30" r="2" fill="#ffe9a0"/>')
		30:
			return _tex(key, 18, 18, '<rect x="1" y="1" width="16" height="16" rx="1.5" fill="#c9c5bb" stroke="#8d897e" stroke-width="0.8"/><rect x="3" y="3" width="12" height="12" fill="#5a4432"/><circle cx="9" cy="9" r="5.4" fill="#3f6a30"/><circle cx="8" cy="8" r="3.8" fill="#5f8438"/><circle cx="7.2" cy="7.2" r="2" fill="%s"/>' % ["#8fb056", "#e0508a", "#8fb056", "#f2b92a"][look % 4])
		31:
			var s := ""
			for i in 24:
				s += '<circle cx="%.1f" cy="%.1f" r="1.5" fill="%s"/>' % [2.4 + (i % 6) * 3.8 + (i / 6 % 2), 2.4 + (i / 6) * 3.8, ["#5f4a30", "#6f5838", "#55422a"][(i * 5 + look) % 3]]
			return _tex(key, 26, 17, s)
		32:
			var c: String = ["#b9bdc0", "#8f9aa4", "#c4bba6", "#7f8f86"][look % 4]
			return _tex(key, 43, 20, '<rect x="1" y="1" width="41" height="18" rx="5" fill="%s" stroke="%s" stroke-width="0.8"/><rect x="11" y="3" width="19" height="14" rx="3" fill="%s"/><path d="M5 2 Q8 10 5 18 M36 2 Q33 10 36 18 M12 1.6 V18.4 M29 1.6 V18.4" stroke="%s" stroke-width="0.7" fill="none"/>' % [c, _dark(c, 0.35), _light(c, 0.18), _dark(c, 0.18)])
		33:
			var c: String = ["#c8342c", "#2f6fb0", "#3f8a3a", "#c8342c"][look % 4]
			return _tex(key, 36, 22, '<rect x="3" y="0.6" width="13" height="5" rx="1.5" fill="#1d1d20"/><rect x="3" y="16.4" width="13" height="5" rx="1.5" fill="#1d1d20"/><rect x="26" y="3" width="6.4" height="3" rx="1" fill="#1d1d20"/><rect x="26" y="16" width="6.4" height="3" rx="1" fill="#1d1d20"/><rect x="5" y="6" width="11" height="10" fill="%s"/><rect x="15" y="7.4" width="19" height="7.2" rx="1.4" fill="%s" stroke="%s" stroke-width="0.6"/><rect x="7" y="8.6" width="4.6" height="4.8" rx="1" fill="#26262b"/><circle cx="14.4" cy="11" r="2" fill="none" stroke="#26262b" stroke-width="0.8"/><circle cx="24" cy="9" r="0.9" fill="#26262b"/>' % [c, _light(c, 0.12), _dark(c, 0.4)])
		34:
			return _tex(key, 20, 8, '<rect x="1" y="1" width="18" height="6" fill="#8d8a82" stroke="#55524b" stroke-width="0.6"/><rect x="1" y="3" width="18" height="0.6" fill="#6f6c65"/><rect x="1" y="5" width="18" height="0.6" fill="#6f6c65"/>')
	return _tex(key, 16, 16, '<rect x="0.8" y="0.8" width="14.4" height="14.4" fill="none" stroke="#8d8f88" stroke-width="1"/><rect x="4" y="4" width="8" height="8" fill="#7d8a86" stroke="#47514e" stroke-width="0.7"/><rect x="5" y="2.8" width="1.4" height="10.4" fill="#59635f"/><rect x="9.6" y="2.8" width="1.4" height="10.4" fill="#59635f"/><circle cx="8" cy="8" r="1.4" fill="#d8b03a"/>')


## Garden umbrella over a cart or tea stall.
static func umbrella(look: int) -> ImageTexture:
	var key := "umb%d" % (look % 4)
	if _cache.has(key):
		return _cache[key]
	var pair: Array = [["#d9482f", "#f2e6cc"], ["#2f6fb0", "#f2e6cc"], ["#3c8a4a", "#f0c23a"], ["#e58a22", "#b8342c"]][look % 4]
	var s := ""
	for k in 8:
		var a := k * TAU / 8.0
		var b := (k + 1) * TAU / 8.0
		s += '<path d="M12 12 L%s %s L%s %s Z" fill="%s"/>' % [12 + cos(a) * 11.4, 12 + sin(a) * 11.4, 12 + cos(b) * 11.4, 12 + sin(b) * 11.4, pair[k % 2]]
	return _tex(key, 24, 24, s + '<circle cx="12" cy="12" r="1.2" fill="#333"/>')


## Tree crowns on one sheet, side by side: rain tree, neem, gulmohar in flower, banyan, coconut palm,
## jacaranda in flower.
static func crowns() -> ImageTexture:
	if _cache.has("crowns"):
		return _cache["crowns"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var sets := [["#3c5a2b", "#527a36", "#6f9645", "#8fb056"], ["#44612f", "#5f8438", "#7fa44a", "#a0bd5e"],
		["#4a5a2c", "#6d7d38", "#c4502a", "#e8743a"], ["#2c4a2c", "#3b6036", "#4f7841", "#69904f"],
		["#3f6a34", "#5c8f42", "#7fb356", "#a3cc6c"], ["#4c5a4a", "#7a6fa0", "#9a84c4", "#b9a2dc"]]
	var counts: Array[int] = [15, 17, 15, 10]
	var dists: Array[float] = [15.0, 11.5, 8.0, 5.0]
	var radii: Array[float] = [6.6, 5.4, 3.9, 2.4]
	var s := ""
	for k in 6:
		var cx := 24.0 + k * 48.0
		if k == 4:
			for i in 11:
				var a := i * TAU / 11.0 + rng.randf() * 0.25
				var tip := Vector2.from_angle(a + 0.16) * rng.randf_range(18.0, 22.0)
				var mid := Vector2.from_angle(a) * 11.0
				var w := Vector2.from_angle(a + PI / 2.0) * 3.4
				s += '<path d="M%.1f 24 Q%.1f %.1f %.1f %.1f Q%.1f %.1f %.1f 24 Z" fill="%s"/>' % [cx, cx + mid.x + w.x, 24 + mid.y + w.y, cx + tip.x, 24 + tip.y, cx + mid.x - w.x, 24 + mid.y - w.y, cx, sets[k][i % 3]]
				s += '<path d="M%.1f 24 Q%.1f %.1f %.1f %.1f" stroke="%s" stroke-width="0.7" fill="none"/>' % [cx, cx + mid.x, 24 + mid.y, cx + tip.x, 24 + tip.y, sets[k][3]]
			for i in 4:
				s += '<circle cx="%.1f" cy="%.1f" r="1.7" fill="#8a6a3a"/>' % [cx + cos(i * 1.6) * 2.4, 24 + sin(i * 1.6) * 2.4]
			continue
		for ring in 4:
			for i in counts[ring]:
				var a := i * TAU / counts[ring] + rng.randf() * 0.5
				var d := dists[ring] * rng.randf_range(0.75, 1.12)
				var off := ring * -1.3
				s += '<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % [cx + cos(a) * d + off, 24 + sin(a) * d + off, radii[ring] * rng.randf_range(0.8, 1.2), sets[k][ring]]
			if ring == 0:
				s += '<circle cx="%s" cy="24" r="15" fill="%s"/>' % [cx, sets[k][0]]
	return _tex("crowns", 288, 48, s)


## r: fine grain, g: large soft blotches, b: medium blotches. Tiles every 256 pixels.
static func noise() -> ImageTexture:
	if _cache.has("noise"):
		return _cache["noise"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var soft := FastNoiseLite.new()
	soft.seed = 5
	soft.frequency = 0.018
	var mid := FastNoiseLite.new()
	mid.seed = 9
	mid.frequency = 0.06
	var g := soft.get_seamless_image(256, 256)
	var b := mid.get_seamless_image(256, 256)
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			img.set_pixel(x, y, Color(rng.randf(), g.get_pixel(x, y).r, b.get_pixel(x, y).r, 1.0))
	_cache["noise"] = ImageTexture.create_from_image(img)
	return _cache["noise"]


# --- more traffic ----------------------------------------------------------------------------

## Bullock cart. load_kind: 0 sugarcane, 1 hay, 2 empty with the farmer's family.
static func cart(load_kind := 0) -> ImageTexture:
	var key := "cart%d" % load_kind
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="9" y="0.2" width="9" height="2.2" rx="1" fill="#3a2a1c"/><rect x="9" y="17.6" width="9" height="2.2" rx="1" fill="#3a2a1c"/>'
	s += '<rect x="1" y="2.4" width="27" height="15.2" rx="1" fill="#8a5a32" stroke="#4a2e16" stroke-width="0.8"/>'
	match load_kind:
		0:
			for j in 9:
				s += '<rect x="0.2" y="%s" width="%s" height="1.3" fill="%s"/>' % [3 + j * 1.6, 28 + (j % 3) * 1.4, "#7f9a3f" if j % 2 else "#a3b45a"]
		1:
			s += '<ellipse cx="14.5" cy="10" rx="13.6" ry="7.6" fill="#d9b85a"/><path d="M3 7 Q14 3 26 7 M3 13 Q14 17 26 13 M8 5 L10 15 M18 5 L17 15" stroke="#b8963a" stroke-width="0.8" fill="none"/>'
		2:
			s += '<circle cx="8" cy="7" r="2" fill="#1f1715"/><circle cx="8" cy="13" r="2" fill="#b5305a"/><circle cx="14" cy="10" r="1.6" fill="#1f1715"/><rect x="18" y="5" width="8" height="10" fill="#c9a870"/>'
	s += '<path d="M28 9 L34 9 M28 11 L34 11" stroke="#5a3a1c" stroke-width="1.2"/><rect x="33" y="1.6" width="1.6" height="16.8" fill="#5a3a1c"/>'
	for y: float in [5.2, 14.8]:
		s += '<ellipse cx="42" cy="%s" rx="7.6" ry="3.3" fill="#ece5d8" stroke="#5a4a3c" stroke-width="0.6"/><ellipse cx="48.6" cy="%s" rx="2.8" ry="2.1" fill="#e0d6c4"/>' % [y, y]
		s += '<path d="M48.6 %s Q51 %s 52.4 %s M48.6 %s Q51 %s 52.4 %s" stroke="#8a6a3a" stroke-width="0.9" fill="none"/>' % [y - 1.8, y - 3.6, y - 3.2, y + 1.8, y + 3.6, y + 3.2]
		s += '<ellipse cx="39" cy="%s" rx="2.4" ry="1.6" fill="#d8cdb8"/>' % y
	return _tex(key, 54, 20, s)


## Tractor and trolley. load_kind: 0 sugarcane, 1 bricks, 2 sand.
static func tractor(load_kind := 0) -> ImageTexture:
	var key := "trac%d" % load_kind
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="12" y="0.3" width="11" height="2.6" rx="1" fill="#141414"/><rect x="12" y="19.1" width="11" height="2.6" rx="1" fill="#141414"/>'
	s += '<rect x="1" y="2.6" width="36" height="16.8" rx="1" fill="#5a6a7a" stroke="#2c343c" stroke-width="0.8"/>'
	match load_kind:
		0:
			for j in 10:
				s += '<rect x="0.4" y="%s" width="%s" height="1.3" fill="%s"/>' % [3.2 + j * 1.6, 37 + (j % 3) * 1.6, "#7f9a3f" if j % 2 else "#a3b45a"]
		1:
			for i in 7:
				for j in 4:
					s += '<rect x="%s" y="%s" width="4.4" height="3.3" fill="%s" stroke="#7a3a22" stroke-width="0.4"/>' % [2.4 + i * 4.9, 3.8 + j * 3.6, "#b5563a" if (i + j) % 2 else "#c4673f"]
		2:
			s += '<ellipse cx="19" cy="11" rx="16.6" ry="7.4" fill="#d8c08a"/><ellipse cx="17" cy="9.4" rx="9" ry="3.6" fill="#e6d29e"/>'
	s += '<rect x="37" y="10" width="7" height="2" fill="#2c2c30"/>'
	s += '<rect x="45" y="0.2" width="11" height="4.2" rx="1.2" fill="#121214"/><rect x="45" y="17.6" width="11" height="4.2" rx="1.2" fill="#121214"/>'
	s += '<rect x="67" y="2.6" width="6" height="2.2" rx="0.8" fill="#121214"/><rect x="67" y="17.2" width="6" height="2.2" rx="0.8" fill="#121214"/>'
	s += '<path d="M44 5 L60 5 L74 7.6 Q76 11 74 14.4 L60 17 L44 17 Z" fill="#c8362f" stroke="#6d1a16" stroke-width="0.8"/>'
	s += '<rect x="60" y="7.4" width="13" height="7.2" rx="1" fill="#a82a24"/><rect x="62" y="5.6" width="1.4" height="2" fill="#2c2c30"/>'
	s += '<rect x="47" y="7" width="7" height="8" rx="1.6" fill="#2b2b30"/><circle cx="50.4" cy="11" r="2.1" fill="#1f1715"/><circle cx="51.4" cy="11" r="1.2" fill="#a9734f"/>'
	return _tex(key, 76, 22, s)


## A vendor pushing a handcart. look: 0 bananas, 1 vegetables, 2 oranges, 3 coconuts.
static func handcart(look := 0) -> ImageTexture:
	var key := "hcart%d" % look
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="11" y="0.2" width="6" height="1.8" rx="0.8" fill="#222"/><rect x="11" y="13.8" width="6" height="1.8" rx="0.8" fill="#222"/>'
	s += '<path d="M4 3 L9 3 M4 13 L9 13" stroke="#6a4a2a" stroke-width="1"/>'
	s += '<rect x="8" y="1.6" width="23" height="12.6" fill="#8f6a3f" stroke="#4a3219" stroke-width="0.7"/>'
	match look:
		0:
			for i in 5:
				s += '<path d="M%s 3.6 Q%s 8 %s 12.4" stroke="#f2cf3a" stroke-width="2.4" fill="none" stroke-linecap="round"/>' % [10 + i * 4.2, 12.4 + i * 4.2, 10 + i * 4.2]
		1:
			var veg: Array[String] = ["#3f8a3a", "#c73b3b", "#7a3f8a", "#e0b23a", "#5aa040"]
			for i in 7:
				for j in 3:
					s += '<circle cx="%s" cy="%s" r="1.6" fill="%s"/>' % [10 + i * 3, 4.4 + j * 3.4, veg[(i * 2 + j) % 5]]
		2:
			for i in 7:
				for j in 3:
					s += '<circle cx="%s" cy="%s" r="1.5" fill="%s"/>' % [10 + i * 3, 4.4 + j * 3.4, "#f0902a" if (i + j) % 2 else "#e07a1c"]
		3:
			for i in 5:
				for j in 2:
					s += '<circle cx="%s" cy="%s" r="2.3" fill="#6f8a3a" stroke="#3f5a1c" stroke-width="0.5"/>' % [11 + i * 4.2, 5.4 + j * 5]
	s += '<ellipse cx="3.6" cy="8" rx="2.2" ry="3.6" fill="#e8e2d2" stroke="#1e1818" stroke-width="0.45"/><circle cx="3.9" cy="8" r="1.8" fill="#1f1715"/>'
	s += '<path d="M3.6 4.6 L5.4 3 M3.6 11.4 L5.4 13" stroke="#a9734f" stroke-width="1.2" stroke-linecap="round"/>'
	return _tex(key, 32, 16, s)


## Ambulance. frame flips which light is lit.
static func ambulance(frame := 0) -> ImageTexture:
	var key := "amb%d" % frame
	if _cache.has(key):
		return _cache[key]
	var s := '<rect x="7" y="0.2" width="6" height="18.6" rx="1" fill="#111"/><rect x="33" y="0.2" width="6" height="18.6" rx="1" fill="#111"/>'
	s += '<path d="M2 1.2 L36 1.2 Q44 2 45.4 9.5 Q44 17 36 17.8 L2 17.8 Q1 17.8 1 16 L1 3 Q1 1.2 2 1.2 Z" fill="#f4f4f0" stroke="#7a7d80" stroke-width="0.8"/>'
	s += '<path d="M37 3 L43 4.6 L43 14.4 L37 16 Z" fill="#26303a"/>'
	s += '<rect x="1.4" y="7.6" width="34" height="3.8" fill="#d8342c"/><rect x="14" y="4.6" width="3" height="9.8" fill="#d8342c"/><rect x="10.6" y="8" width="9.8" height="3" fill="#d8342c"/>'
	var lit: Array = ["#ff3a2e", "#3a7aff"] if frame == 0 else ["#5a1a18", "#1a2a5a"]
	var other: Array = ["#5a1a18", "#1a2a5a"] if frame == 0 else ["#ff3a2e", "#3a7aff"]
	s += '<rect x="30" y="3" width="4" height="6.4" rx="1" fill="%s"/><rect x="30" y="9.6" width="4" height="6.4" rx="1" fill="%s"/>' % [lit[0], other[1]]
	if frame == 0:
		s += '<circle cx="32" cy="6.2" r="6" fill="#ff3a2e" opacity="0.25"/>'
	else:
		s += '<circle cx="32" cy="12.8" r="6" fill="#3a7aff" opacity="0.25"/>'
	s += '<rect x="44" y="3" width="1.4" height="2.6" fill="#fff6d6"/><rect x="44" y="13.4" width="1.4" height="2.6" fill="#fff6d6"/>'
	return _tex(key, 46, 19, s)


## The traffic mama on his white bike: khaki, a white cap, and the red and blue going round at the back.
## frame 0 / 1: which light is lit.
static func mama(frame := 0) -> ImageTexture:
	var key := "mama%d" % frame
	if _cache.has(key):
		return _cache[key]
	var s := _scooter_body("#eeeeea")
	var red := "#ff3a2e" if frame == 0 else "#5a1a18"
	var blue := "#1a2a5a" if frame == 0 else "#3a7aff"
	s += '<rect x="2" y="1.2" width="1.8" height="3.6" rx="0.5" fill="%s"/><rect x="2" y="5.2" width="1.8" height="3.6" rx="0.5" fill="%s"/>' % [red, blue]
	s += '<circle cx="2.9" cy="%s" r="3.4" fill="%s" opacity="0.3"/>' % ["3" if frame == 0 else "7", "#ff3a2e" if frame == 0 else "#3a7aff"]
	s += _mama_man()
	return _tex(key, 20, 10, s)


static func _mama_man() -> String:
	var s := '<path d="M9.4 2.4 L14.2 1.6 M9.4 7.6 L14.2 8.4" stroke="#c4a464" stroke-width="1.3" stroke-linecap="round"/>'
	s += '<ellipse cx="8.9" cy="5" rx="2.2" ry="3.4" fill="#c4a464" stroke="#1a1718" stroke-width="0.4"/><path d="M7.4 2.3 L10.2 7.7" stroke="#f1efe8" stroke-width="0.5"/>'
	s += '<circle cx="9.4" cy="5" r="2" fill="#f1efe8" stroke="#8a8a84" stroke-width="0.3"/><path d="M10.8 3.6 Q12.2 5 10.8 6.4 Z" fill="#26262b"/>'
	return s


## His bike on its stand while he stands at the signal: lights off.
static func mama_bike() -> ImageTexture:
	if _cache.has("mamab"):
		return _cache["mamab"]
	var s := _scooter_body("#eeeeea")
	s += '<rect x="2" y="1.2" width="1.8" height="3.6" rx="0.5" fill="#7a2a26"/><rect x="2" y="5.2" width="1.8" height="3.6" rx="0.5" fill="#2a3a6a"/>'
	return _tex("mamab", 20, 10, s)


## Off his bike, on the road, cap and all.
static func mama_down() -> ImageTexture:
	if _cache.has("mamad"):
		return _cache["mamad"]
	var s := '<circle cx="3.6" cy="8" r="2.4" fill="#141416"/><circle cx="16.4" cy="8" r="2.4" fill="#141416"/>'
	s += '<path d="M2 6.4 L8 4.8 L9.6 7 L13 7 L14.2 3.6 L16 3.8 L16.6 7.4 L14.6 8 L13 9.4 L6 9.4 Z" fill="#eeeeea" stroke="#141316" stroke-width="0.5"/>'
	s += '<rect x="2" y="3" width="1.8" height="3" rx="0.5" fill="#7a2a26"/>'
	s += '<ellipse cx="9" cy="2.2" rx="3.6" ry="1.7" fill="#c4a464" stroke="#1a1718" stroke-width="0.4"/><path d="M5.6 2 L3.6 0.6 M12.4 2 L14.8 0.8" stroke="#c4a464" stroke-width="1.1" stroke-linecap="round"/>'
	s += '<circle cx="17.6" cy="1.8" r="1.5" fill="#f1efe8" stroke="#8a8a84" stroke-width="0.3"/><circle cx="13" cy="2.2" r="1.5" fill="#1f1715"/>'
	return _tex("mamad", 20, 10, s)


## The towing van: a small truck with a crane on its back and black-and-yellow on its tail.
static func tow() -> ImageTexture:
	if _cache.has("tow"):
		return _cache["tow"]
	var s := '<rect x="6" y="0.3" width="7" height="19.4" rx="1" fill="#111"/><rect x="34" y="0.3" width="6.4" height="19.4" rx="1" fill="#111"/>'
	s += '<rect x="1" y="1.4" width="31.6" height="17.2" rx="1" fill="#e8e6df" stroke="#6a6a64" stroke-width="0.8"/>'
	s += '<rect x="5" y="1.6" width="27" height="2.2" fill="#2f5fa8"/><rect x="5" y="16.2" width="27" height="2.2" fill="#2f5fa8"/>'
	for k in 5:
		s += '<rect x="1" y="%s" width="3" height="3.44" fill="%s"/>' % [1.4 + k * 3.44, "#f2c21e" if k % 2 == 0 else "#1c1b1e"]
	s += '<rect x="4" y="8" width="24" height="4" rx="1" fill="#3a3a3e"/><rect x="5" y="8.8" width="22" height="2.4" fill="#f2b61e"/><circle cx="26.4" cy="10" r="3" fill="#2a2a2e" stroke="#111" stroke-width="0.5"/>'
	s += '<path d="M33 1.8 L41 1.8 Q46 2.6 46.4 10 Q46 17.4 41 18.2 L33 18.2 Z" fill="#e8e6df" stroke="#6a6a64" stroke-width="0.8"/>'
	s += '<path d="M40 3.2 L44.2 4.6 L44.2 15.4 L40 16.8 Z" fill="#25313a"/>'
	s += '<rect x="45.2" y="3.4" width="1.3" height="2.6" fill="#fff6d6"/><rect x="45.2" y="14" width="1.3" height="2.6" fill="#fff6d6"/>'
	return _tex("tow", 48, 20, s)


## The municipal garbage tempo that plays a tune so everyone runs out with their bins.
static func garbage() -> ImageTexture:
	if _cache.has("garbage"):
		return _cache["garbage"]
	var s := '<rect x="5" y="0.3" width="6" height="16.4" rx="1" fill="#111"/><rect x="28" y="0.3" width="5.4" height="16.4" rx="1" fill="#111"/>'
	s += '<rect x="1" y="1.2" width="25" height="14.6" rx="1" fill="#3a7a4a" stroke="#1c3f26" stroke-width="0.8"/>'
	s += '<rect x="2.4" y="2.6" width="10.6" height="11.8" fill="#2f6fb0"/><rect x="13.8" y="2.6" width="10.6" height="11.8" fill="#4aa05a"/>'
	s += '<circle cx="6" cy="6" r="1.6" fill="#d8d4c8"/><rect x="8" y="9" width="3" height="2.4" fill="#c9924a"/><circle cx="17" cy="7" r="1.8" fill="#8a6a3a"/><rect x="19" y="10" width="3.4" height="2" fill="#e8e0c8"/>'
	s += '<path d="M26.6 1.6 L34 1.6 Q37 2.4 37.2 8.5 Q37 14.6 34 15.4 L26.6 15.4 Z" fill="#e8e6df" stroke="#6a6a64" stroke-width="0.8"/>'
	s += '<path d="M32.4 3 L35 4 L35 13 L32.4 14 Z" fill="#25313a"/><circle cx="29.4" cy="8.5" r="1.6" fill="#e8b33a" stroke="#8a6a1c" stroke-width="0.5"/>'
	return _tex("garbage", 38, 17, s)


static func buffalo(look := 0) -> ImageTexture:
	var key := "buf%d" % look
	if _cache.has(key):
		return _cache[key]
	var hide: String = ["#2a2626", "#3a3432", "#24201f"][look % 3]
	var s := '<path d="M3 6.5 Q0.6 5 0.4 9" stroke="#1a1716" stroke-width="1" fill="none"/>'
	s += '<ellipse cx="11" cy="6.5" rx="8.6" ry="5" fill="%s" stroke="#121010" stroke-width="0.6"/><ellipse cx="9" cy="5" rx="3" ry="1.6" fill="%s"/>' % [hide, _light(hide, 0.18)]
	s += '<ellipse cx="20.6" cy="6.5" rx="3.4" ry="2.4" fill="%s" stroke="#121010" stroke-width="0.5"/><circle cx="23.2" cy="6.5" r="1" fill="#4a3f3c"/>' % hide
	s += '<path d="M19.6 4.4 Q17.4 1 15 2 M19.6 8.6 Q17.4 12 15 11" stroke="#6f6a60" stroke-width="1.3" fill="none" stroke-linecap="round"/>'
	return _tex(key, 25, 13, s)


## A procession taking up the road. look: 0 a wedding (band, dancers, the groom on a white horse),
## 1 a dhol-tasha troupe with its flag. frame: 0 or 1, to make them dance.
static func procession(look: int, frame: int) -> ImageTexture:
	var key := "proc%d%d" % [look, frame]
	if _cache.has(key):
		return _cache[key]
	var s := ""
	var bob := 1.0 if frame else -1.0
	if look == 0:
		# the groom on his horse at the back, under a parasol
		s += '<ellipse cx="11" cy="15" rx="9" ry="3.6" fill="#f0ece2" stroke="#8a857a" stroke-width="0.6"/><ellipse cx="20.6" cy="15" rx="3" ry="2" fill="#ece6da"/><path d="M2.4 15 Q0.6 13.6 0.4 17" stroke="#d8d0c0" stroke-width="1.2" fill="none"/>'
		s += '<ellipse cx="10" cy="15" rx="2.4" ry="3.2" fill="#f2e6c4"/><circle cx="10.4" cy="15" r="1.9" fill="#d8342c"/><circle cx="10" cy="15" r="7.4" fill="#d9a62e" opacity="0.55"/>'
		# the band, in rows, in red with brass
		for i in 4:
			for j in 3:
				var x := 30.0 + i * 8.0
				var y := 6.0 + j * 9.0 + (bob if (i + j) % 2 else -bob) * 0.6
				s += '<ellipse cx="%s" cy="%s" rx="2.1" ry="3.4" fill="#b5242a" stroke="#4a1012" stroke-width="0.4"/><circle cx="%s" cy="%s" r="1.7" fill="#f2e6c4"/><circle cx="%s" cy="%s" r="1.3" fill="#e0b23a"/>' % [x, y, x + 0.4, y, x + 3.0, y + bob * 0.8]
		# dancers in front and alongside, arms up
		var cloth: Array[String] = ["#e8508a", "#3c8a4a", "#f0902a", "#4a4fa0", "#e8d27a", "#c23b34", "#2f7f9a"]
		for k in 9:
			var x := 66.0 + (k % 3) * 8.0 + (bob if k % 2 else -bob) * 1.2
			var y := 4.0 + floori(k / 3.0) * 10.0 + (bob if k % 2 else -bob) * 0.8
			s += '<path d="M%s %s L%s %s M%s %s L%s %s" stroke="#a9734f" stroke-width="1.1" stroke-linecap="round"/>' % [x, y, x + 3.0 + bob, y - 3.4, x, y, x + 3.0 - bob, y + 3.4]
			s += '<ellipse cx="%s" cy="%s" rx="2" ry="3.2" fill="%s" stroke="#1e1818" stroke-width="0.4"/><circle cx="%s" cy="%s" r="1.6" fill="#1f1715"/>' % [x, y, cloth[k % 7], x + 0.3, y]
	else:
		# a flag on a tall pole, and rows of drummers in white with saffron turbans
		s += '<path d="M6 3 L6 27" stroke="#6a4a2a" stroke-width="1.2"/><path d="M6 3 L%s 6 L6 9 Z" fill="#f07a1c"/>' % (16 + bob * 2)
		for i in 6:
			for j in 3:
				var x := 16.0 + i * 11.0
				var y := 6.0 + j * 9.0
				var big := j != 1
				s += '<ellipse cx="%s" cy="%s" rx="2.2" ry="3.4" fill="#f4f2ea" stroke="#5a5650" stroke-width="0.4"/><circle cx="%s" cy="%s" r="1.8" fill="#f07a1c"/>' % [x, y, x + 0.4, y]
				if big:
					s += '<ellipse cx="%s" cy="%s" rx="2.6" ry="2" fill="#8a5a32" stroke="#3a2210" stroke-width="0.5"/><path d="M%s %s L%s %s" stroke="#e8d8b0" stroke-width="0.8"/>' % [x + 3.6, y, x + 4.6, y - 3 + bob * 1.4, x + 6.0, y - 4.6 + bob * 1.6]
				else:
					s += '<circle cx="%s" cy="%s" r="1.5" fill="#c9ccd0" stroke="#6a6d70" stroke-width="0.4"/>' % [x + 3.2, y + bob * 0.6]
	return _tex(key, 92, 30, s)


# --- stops beside the road -------------------------------------------------------------------

## kind: 0 a tea stall (amruttulya), 1 a vada pav cart, 2 a public urinal. The front faces down (+y).
static func stall(kind: int, look := 0) -> ImageTexture:
	var key := "stall%d_%d" % [kind, look]
	if _cache.has(key):
		return _cache[key]
	var s := ""
	match kind:
		0:
			var roof: String = ["#2f6fb0", "#3c8a4a", "#b5473f", "#d9a62e"][look % 4]
			s += '<rect x="1" y="1" width="24" height="13" fill="%s" stroke="%s" stroke-width="0.8"/>' % [roof, _dark(roof, 0.5)]
			for x in 6:
				s += '<rect x="%s" y="1" width="0.8" height="13" fill="%s"/>' % [3.4 + x * 3.8, _dark(roof, 0.8)]
			s += '<rect x="1" y="14" width="24" height="4.6" fill="#c9b48a" stroke="#6a5a3a" stroke-width="0.6"/>'
			for i in 5:
				s += '<circle cx="%s" cy="16.3" r="1" fill="#f2e0b0" stroke="#8a6a3a" stroke-width="0.4"/>' % (4 + i * 2.6)
			s += '<circle cx="19.6" cy="16.3" r="1.9" fill="#8d9296" stroke="#3c3f42" stroke-width="0.5"/>'
			s += '<rect x="3" y="20.4" width="20" height="2.4" rx="0.6" fill="#7a5a3a"/>'
			return _tex(key, 26, 23, s)
		1:
			s += '<circle cx="4" cy="1.6" r="1.6" fill="#222"/><circle cx="20" cy="1.6" r="1.6" fill="#222"/><circle cx="4" cy="14.4" r="1.6" fill="#222"/><circle cx="20" cy="14.4" r="1.6" fill="#222"/>'
			s += '<rect x="1" y="1.6" width="22" height="12.8" fill="#d8402e" stroke="#6d1a16" stroke-width="0.7"/><rect x="2.4" y="3" width="19.2" height="10" fill="#e8e0c8"/>'
			s += '<circle cx="8" cy="8" r="4" fill="#1f1d1c"/><circle cx="8" cy="8" r="3.2" fill="#c98a2a"/>'
			for k in 4:
				s += '<circle cx="%s" cy="%s" r="1" fill="#e8b84a"/>' % [8 + cos(k * 1.6) * 1.6, 8 + sin(k * 1.6) * 1.6]
			for i in 3:
				for j in 2:
					s += '<ellipse cx="%s" cy="%s" rx="1.5" ry="1.2" fill="#d9a85a" stroke="#8a5a2a" stroke-width="0.4"/>' % [14.4 + i * 2.8, 6 + j * 3.6]
			s += '<rect x="1" y="16" width="22" height="2" fill="#3c8a4a"/>'
			return _tex(key, 24, 19, s)
	# 2: a public urinal, white tiles and a green municipal board
	s += '<rect x="1" y="1" width="28" height="14" fill="#d8dcd8" stroke="#6a706a" stroke-width="1"/>'
	s += '<rect x="2.6" y="2.6" width="24.8" height="9.6" fill="#9fc6c9"/>'
	for x in 4:
		s += '<rect x="%s" y="2.6" width="0.9" height="9.6" fill="#6a706a"/>' % (8.6 + x * 5.2)
	s += '<rect x="1" y="12.4" width="28" height="2.6" fill="#c9cdc8"/><rect x="9" y="15" width="12" height="3" fill="#2f7f4a" stroke="#f2f0e0" stroke-width="0.5"/>'
	s += '<path d="M4 18 Q8 20 13 18.6" stroke="#c9b43a" stroke-width="1" fill="none" opacity="0.7"/>'
	return _tex(key, 30, 20, s)


# --- things to pick up -----------------------------------------------------------------------

## kind: 0 lemon and chillies, 1 pressure horn, 2 CNG cylinder, 3 jugaad (wire and tape), 4 the 1-to-4 nap.
static func power(kind: int) -> ImageTexture:
	var key := "pow%d" % kind
	if _cache.has(key):
		return _cache[key]
	var s := ""
	match kind:
		0:
			s += '<path d="M8 0.6 L8 11" stroke="#e8e0c8" stroke-width="0.6"/>'
			for k in 5:
				s += '<path d="M8 %s Q%s %s %s %s" stroke="#2f8a2a" stroke-width="1.6" fill="none" stroke-linecap="round"/>' % [2.2 + k * 1.6, 8 + (4.4 if k % 2 else -4.4), 2.6 + k * 1.6, 8 + (5.4 if k % 2 else -5.4), 4.4 + k * 1.6]
			s += '<rect x="6.6" y="1" width="2.8" height="1.8" fill="#2a2626"/><ellipse cx="8" cy="12.6" rx="2.9" ry="2.4" fill="#f2d82a" stroke="#a8941c" stroke-width="0.5"/>'
		1:
			s += '<path d="M2 6.2 L9 4 L15 1.4 L15 14.6 L9 12 L2 9.8 Z" fill="#d8dce0" stroke="#6a6e72" stroke-width="0.7"/><ellipse cx="15" cy="8" rx="1.2" ry="6.6" fill="#f4f6f8"/><circle cx="2" cy="8" r="2" fill="#d8342c"/>'
		2:
			s += '<rect x="4" y="2" width="8" height="13" rx="3.4" fill="#2f8a4a" stroke="#174a26" stroke-width="0.7"/><rect x="6.4" y="0.4" width="3.2" height="2.4" fill="#8d9296"/><rect x="4" y="7" width="8" height="2.6" fill="#f2f0e0"/>'
		3:
			s += '<path d="M2.4 13.6 L11 5 M11 5 L13.6 2.4 L15 4 L12.6 6.4 Z" stroke="#9aa0a6" stroke-width="2" fill="#9aa0a6" stroke-linecap="round"/><circle cx="5.6" cy="5.6" r="3.6" fill="none" stroke="#e8d8b0" stroke-width="2"/>'
			s += '<path d="M9 13 Q11 9 13 13 Q15 16 16 11" stroke="#d8742c" stroke-width="1" fill="none"/>'
		4:
			s += '<path d="M10 1.4 A6.6 6.6 0 1 0 15 11 A5 5 0 1 1 10 1.4 Z" fill="#f4e6b0"/><path d="M1 2 L5 2 L1 6 L5 6" stroke="#cfe0f7" stroke-width="1.1" fill="none"/>'
		5:
			# a pouch of pan masala: foil, a red band, a betel leaf
			s += '<path d="M3 2.2 L13 2.2 L13.6 13.8 L2.4 13.8 Z" fill="#d8dce0" stroke="#6a6e72" stroke-width="0.6"/>'
			s += '<path d="M3 2.2 L13 2.2 L13.1 4 L2.9 4 Z" fill="#9aa0a6"/><rect x="2.7" y="6.2" width="10.6" height="4.4" fill="#c8302c"/>'
			s += '<path d="M8 7 Q11.2 7.4 10.6 9.2 Q9 10.2 8 9.9 Q7 10.2 5.4 9.2 Q4.8 7.4 8 7 Z" fill="#3f9a3a"/><path d="M8 7.2 L8 9.8" stroke="#2a6a28" stroke-width="0.4"/>'
		6:
			# a string of red fire-crackers on a fuse, the end of it lit
			s += '<path d="M2 14 Q6 10 8 8 Q10 6 14 2" stroke="#3a2a1a" stroke-width="0.8" fill="none"/>'
			for k in 6:
				var x := 3.2 + k * 1.95
				var y := 12.8 - k * 1.95
				var d := 2.4 if k % 2 else -2.4
				s += '<path d="M%s %s L%s %s" stroke="#d8302a" stroke-width="1.5" stroke-linecap="round"/>' % [x, y, x + d * 0.7, y + d * 0.7]
			s += '<circle cx="14" cy="2" r="1.6" fill="#ffe07a"/><circle cx="14" cy="2" r="0.7" fill="#ffffff"/>'
		7:
			# a dhol, side on, with its sticks
			s += '<rect x="2.4" y="4" width="11.2" height="8" rx="1" fill="#c8862c" stroke="#6a3f12" stroke-width="0.6"/>'
			s += '<ellipse cx="2.4" cy="8" rx="1.4" ry="4" fill="#f0e2c0" stroke="#6a3f12" stroke-width="0.5"/><ellipse cx="13.6" cy="8" rx="1.4" ry="4" fill="#f0e2c0" stroke="#6a3f12" stroke-width="0.5"/>'
			s += '<path d="M3.6 4.4 L12.4 11.6 M3.6 11.6 L12.4 4.4" stroke="#7a2a1a" stroke-width="0.6"/><path d="M5 1 L9 5 M11 1 L8.2 4.6" stroke="#e8d8b0" stroke-width="0.9" stroke-linecap="round"/>'
		8:
			# a red beacon light, glowing
			s += '<circle cx="8" cy="8.4" r="7.4" fill="#ff3a3a" fill-opacity="0.22"/><path d="M3.6 12 L4.4 6 Q8 1.6 11.6 6 L12.4 12 Z" fill="#e8302a" stroke="#8a1a14" stroke-width="0.6"/>'
			s += '<rect x="2.6" y="12" width="10.8" height="2.4" rx="0.6" fill="#2a2a30"/><path d="M6 5.4 Q7 4 8.4 4.2" stroke="#ffc0b8" stroke-width="0.9" fill="none"/>'
		9:
			# a bundle of grass, tied in the middle
			for k in 7:
				var x := 2.4 + k * 1.9
				s += '<path d="M8 14.6 Q%s 8 %s 1.6" stroke="%s" stroke-width="1.1" fill="none"/>' % [(x + 8.0) * 0.5, x, "#6fae3a" if k % 2 else "#a8c84a"]
			s += '<rect x="5" y="9" width="6" height="1.8" rx="0.6" fill="#8a5a2a"/>'
	return _tex(key, 16, 16, s)


## The driver's leg, out to the side for a kick: khaki trouser, bare heel, chappal.
static func leg() -> ImageTexture:
	if _cache.has("leg"):
		return _cache["leg"]
	return _tex("leg", 12, 5, '<rect x="0" y="0.8" width="8.4" height="3.4" rx="1.4" fill="#b8a46a" stroke="#5a4a2a" stroke-width="0.5"/><ellipse cx="9.8" cy="2.5" rx="2" ry="2.3" fill="#6a3f2a"/><ellipse cx="9.6" cy="2.5" rx="1.2" ry="1.5" fill="#a9734f"/>')

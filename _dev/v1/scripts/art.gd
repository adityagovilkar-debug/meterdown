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

## look: 0 plain, 1 CNG green band, 2 roof poster, 3 patched, 9 the player's own.
static func rickshaw(look := 0) -> ImageTexture:
	var key := "rick%d" % look
	if _cache.has(key):
		return _cache[key]
	var hoods: Array[String] = ["#f0b422", "#eeb11c", "#f3bb31", "#d9a12a"]
	var hood := hoods[look] if look < 4 else "#ffbe1a"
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

## rider: 0 bare head, 1 helmet, 2 face wrapped in a scarf. pillion: shirt of someone behind, or "".
static func scooter(paint: String, shirt: String, rider: int, head: String, pillion := "") -> ImageTexture:
	var key := "scoot%s%s%d%s%s" % [paint, shirt, rider, head, pillion]
	if _cache.has(key):
		return _cache[key]
	var s := _scooter_body(paint)
	if pillion != "":
		s += '<ellipse cx="5.2" cy="5" rx="2" ry="3.1" fill="%s" stroke="#1a1718" stroke-width="0.4"/><circle cx="5.6" cy="5" r="1.7" fill="#241a18"/>' % pillion
	s += '<path d="M9.4 2.4 L14.2 1.6 M9.4 7.6 L14.2 8.4" stroke="%s" stroke-width="1.3" stroke-linecap="round"/>' % shirt
	s += '<ellipse cx="8.9" cy="5" rx="2.1" ry="3.3" fill="%s" stroke="#1a1718" stroke-width="0.4"/>' % shirt
	if rider == 2:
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

## kind: 0 hatchback, 1 saloon, 2 SUV.
static func car(paint: String, kind := 0) -> ImageTexture:
	var key := "car%s%d" % [paint, kind]
	if _cache.has(key):
		return _cache[key]
	var widths: Array[float] = [38.0, 43.0, 45.0]
	var heights: Array[float] = [17.0, 18.0, 20.0]
	var backs: Array[float] = [0.12, 0.22, 0.1]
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
	s += '<rect x="%s" y="2.2" width="1.8" height="2.6" rx="0.6" fill="#fff6d6"/><rect x="%s" y="%s" width="1.8" height="2.6" rx="0.6" fill="#fff6d6"/>' % [w - 3.4, w - 3.4, h - 4.8]
	s += '<rect x="0.9" y="2.4" width="1.3" height="2.8" fill="#d5362e"/><rect x="0.9" y="%s" width="1.3" height="2.8" fill="#d5362e"/>' % [h - 5.2]
	return _tex(key, w, h, s)


static func bus(look := 0) -> ImageTexture:
	var key := "bus%d" % look
	if _cache.has(key):
		return _cache[key]
	var mains: Array[String] = ["#c9342c", "#3f9aa8", "#c9342c"]
	var bands: Array[String] = ["#f0dfae", "#eef3ee", "#e8b33a"]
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
	s += '<rect x="1" y="4" width="1.6" height="4" fill="#ffb02e"/><rect x="1" y="19" width="1.6" height="4" fill="#ffb02e"/>'
	return _tex(key, 111, 27, s)


## Small goods carrier. load_kind: 0 crates, 1 tarpaulin, 2 gas cylinders, 3 sugarcane.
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
	s += '<path d="M26.6 1.6 L34 1.6 Q37 2.4 37.2 8.5 Q37 14.6 34 15.4 L26.6 15.4 Z" fill="%s" stroke="%s" stroke-width="0.8"/>' % [paint, _dark(paint, 0.5)]
	s += '<path d="M32.4 3 L35 4 L35 13 L32.4 14 Z" fill="#25313a"/><rect x="36" y="2.6" width="1.2" height="2.4" fill="#fff1c0"/><rect x="36" y="12" width="1.2" height="2.4" fill="#fff1c0"/>'
	return _tex(key, 38, 17, s)


## look: 0 goods lorry, 1 water tanker.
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
## second: colour of a sari end or dupatta, or "".
static func person(cloth: String, second: String, hair: String, pose: int) -> ImageTexture:
	var key := "man%s%s%s%d" % [cloth, second, hair, pose]
	if _cache.has(key):
		return _cache[key]
	var skin := "#a9734f"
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
	s += '<circle cx="6.3" cy="6" r="1.9" fill="%s"/>' % hair
	if second != "":
		s += '<circle cx="4.5" cy="6" r="1" fill="%s"/>' % _dark(hair, 0.7)
	return _tex(key, 12, 12, s)


# --- street furniture ------------------------------------------------------------------------

## kind: 1 fruit cart, 2 tea stall, 3 bus stop, 5 bin, 6 transformer.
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


## Tree crowns on one sheet, 4 kinds side by side: rain tree, neem, gulmohar in flower, banyan.
static func crowns() -> ImageTexture:
	if _cache.has("crowns"):
		return _cache["crowns"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var sets := [["#3c5a2b", "#527a36", "#6f9645", "#8fb056"], ["#44612f", "#5f8438", "#7fa44a", "#a0bd5e"],
		["#4a5a2c", "#6d7d38", "#c4502a", "#e8743a"], ["#2c4a2c", "#3b6036", "#4f7841", "#69904f"]]
	var counts: Array[int] = [15, 17, 15, 10]
	var dists: Array[float] = [15.0, 11.5, 8.0, 5.0]
	var radii: Array[float] = [6.6, 5.4, 3.9, 2.4]
	var s := ""
	for k in 4:
		var cx := 24.0 + k * 48.0
		for ring in 4:
			for i in counts[ring]:
				var a := i * TAU / counts[ring] + rng.randf() * 0.5
				var d := dists[ring] * rng.randf_range(0.75, 1.12)
				var off := ring * -1.3
				s += '<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>' % [cx + cos(a) * d + off, 24 + sin(a) * d + off, radii[ring] * rng.randf_range(0.8, 1.2), sets[k][ring]]
			if ring == 0:
				s += '<circle cx="%s" cy="24" r="15" fill="%s"/>' % [cx, sets[k][0]]
	return _tex("crowns", 192, 48, s)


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

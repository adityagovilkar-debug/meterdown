class_name Game
extends RefCounted
## Shared services, all static: controls, save data, fonts, and sounds made in code (no audio files).
## main.gd calls Game.setup(self) once at start; the sound players live under that node.
## (A static class rather than an autoload so `godot-cli check` can load every script alone.)

static var save_path := "user://save.cfg"
## Earlier names of the game: [Godot's folder for it, the save file in there]. The first time the game
## runs under a new name, the newest of these is copied across, so best times are never lost.
const OLD_SAVES := [["Teen Chaki", "teen_chaki_save.cfg"]]
const RATE := 22050

static var _host: Node
static var _save: ConfigFile
static var _sounds := {}
static var _players: Array[AudioStreamPlayer] = []
static var _next := 0
static var _engine: AudioStreamPlayer
static var _horn: AudioStreamPlayer
static var _street: AudioStreamPlayer
static var _music: AudioStreamPlayer
static var _rain: AudioStreamPlayer
static var _last_horn := 0
static var _fonts := {}
static var _hushed := false            # after hush(): no sound starts again


## Bring the save over from the game's old name, once. Only the real game calls this, never a test run.
static func adopt_old_save() -> void:
	if FileAccess.file_exists(save_path):
		return
	var home := OS.get_user_data_dir().get_base_dir()
	for old: Array in OLD_SAVES:
		var p := home.path_join(old[0]).path_join(old[1])
		if FileAccess.file_exists(p):
			DirAccess.copy_absolute(p, ProjectSettings.globalize_path(save_path))
			return


static func setup(host: Node) -> void:
	if _host != null:
		return
	_host = host
	_setup_input()
	_save = ConfigFile.new()
	_save.load(save_path)  # no file yet is fine
	_make_sounds()
	for i in 12:
		var p := AudioStreamPlayer.new()
		host.add_child(p)
		_players.append(p)
	_engine = _loop_player(_engine_loop(), -60.0)
	_horn = _loop_player(_horn_wave([392.0, 494.0], 0.25, 0.5, true), -9.0)
	_horn.stop()
	_street = _loop_player(_street_loop(), -21.0)
	_music = _loop_player(_dhol_tasha(), -13.0)
	_rain = _loop_player(_rain_loop(), -60.0)
	_rain.stop()
	if not music_on():
		_music.stop()


static func _loop_player(stream: AudioStreamWAV, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = stream.data.size() / 2
	p.stream = stream
	p.volume_db = db
	_host.add_child(p)
	p.play()
	return p


## Silence every sound, keeping them (test runs, just before they quit: a sound still playing then is
## reported as leaked, which would hide a real leak).
static func hush() -> void:
	_hushed = true
	for p in _players + [_engine, _horn, _street, _music, _rain]:
		if p:
			p.stop()


## Drop everything this class holds (called when the main scene leaves the tree).
static func shutdown() -> void:
	for p in _players + [_engine, _horn, _street, _music, _rain]:
		if p:
			p.stop()
			p.stream = null
	_players.clear()
	_sounds.clear()
	_fonts.clear()
	_hushed = false
	_engine = null
	_horn = null
	_street = null
	_music = null
	_rain = null
	_save = null
	_host = null
	Art.clear()


# --- controls --------------------------------------------------------------------------------

static func _setup_input() -> void:
	_keys("accelerate", [KEY_W, KEY_UP])
	_keys("brake", [KEY_S, KEY_DOWN])
	_keys("left", [KEY_A, KEY_LEFT])
	_keys("right", [KEY_D, KEY_RIGHT])
	_keys("slide", [KEY_SPACE])
	_keys("josh", [KEY_SHIFT])
	_keys("horn", [KEY_H, KEY_E])
	_keys("kick", [KEY_Q, KEY_K])
	_keys("spit", [KEY_X, KEY_J])
	_keys("shout", [KEY_C, KEY_G])
	_keys("crackers", [KEY_Z])
	_keys("signal", [KEY_V])
	_keys("restart", [KEY_R])
	_keys("map", [KEY_TAB])
	_keys("names", [KEY_N])
	_keys("turn_map", [KEY_O])
	_keys("pause", [KEY_ESCAPE, KEY_P])
	_keys("music", [KEY_M])
	_keys("fullscreen", [KEY_F11, KEY_F])
	_axis("left", JOY_AXIS_LEFT_X, -1.0)
	_axis("right", JOY_AXIS_LEFT_X, 1.0)
	_axis("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_button("slide", JOY_BUTTON_A)
	_button("josh", JOY_BUTTON_X)
	_button("horn", JOY_BUTTON_LEFT_STICK)
	_button("horn", JOY_BUTTON_B)
	_button("map", JOY_BUTTON_Y)
	_button("kick", JOY_BUTTON_RIGHT_SHOULDER)
	_button("spit", JOY_BUTTON_LEFT_SHOULDER)
	_button("shout", JOY_BUTTON_DPAD_UP)
	_button("crackers", JOY_BUTTON_DPAD_DOWN)
	_button("signal", JOY_BUTTON_DPAD_RIGHT)
	_button("turn_map", JOY_BUTTON_DPAD_LEFT)
	_button("pause", JOY_BUTTON_START)
	_button("restart", JOY_BUTTON_BACK)


static func _action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)


static func _keys(action: String, keys: Array) -> void:
	_action(action)
	for k: Key in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)


static func _axis(action: String, axis: JoyAxis, value: float) -> void:
	_action(action)
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	InputMap.action_add_event(action, e)


static func _button(action: String, button: JoyButton) -> void:
	_action(action)
	var e := InputEventJoypadButton.new()
	e.button_index = button
	InputMap.action_add_event(action, e)


# --- fonts -----------------------------------------------------------------------------------

## In a browser there are no system fonts: the game brings its own (fonts/, both under the SIL Open Font
## Licence). `--webfonts` uses them on the desktop too, to see how the web version looks.
static var web_fonts := OS.has_feature("web") or "--webfonts" in OS.get_cmdline_user_args()
## Symbols those fonts lack, with plain stand-ins there.
static var TO := " » " if web_fonts else " → "
static var STAR := "*" if web_fonts else "★"
static var UPHILL := "↑" if web_fonts else "↗"
static var DOWNHILL := "↓" if web_fonts else "↘"
static var BEAR := "›" if web_fonts else "↗"
static var DOT := "•" if web_fonts else "●"


static func _bundled(file: String, embolden: float, fallback: Font = null) -> Font:
	var v := FontVariation.new()
	v.base_font = load("res://fonts/" + file)
	v.variation_embolden = embolden
	if fallback != null:
		v.fallbacks = [fallback]
	return v


## Windows fonts, with a Devanagari face behind each so Marathi always shows.
static func font(bold := true) -> Font:
	if _fonts.has(bold):
		return _fonts[bold]
	if web_fonts:
		var d := _bundled("tiro-devanagari-sanskrit-devanagari-400-normal.woff2", 0.6 if bold else 0.0)
		_fonts[bold] = _bundled("inter-latin-700-normal.woff2" if bold else "inter-latin-400-normal.woff2", 0.0, d)
		return _fonts[bold]
	var deva := SystemFont.new()
	deva.font_names = PackedStringArray(["Nirmala UI", "Mangal", "Noto Sans Devanagari"])
	deva.font_weight = 700 if bold else 400
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Noto Sans", "Arial"])
	f.font_weight = 700 if bold else 400
	f.fallbacks = [deva]
	_fonts[bold] = f
	return f


## A newspaper face, with the same Devanagari behind it.
static func serif(bold := true) -> Font:
	var key := "serif" if bold else "serif_light"
	if _fonts.has(key):
		return _fonts[key]
	if web_fonts:
		var d := _bundled("tiro-devanagari-sanskrit-devanagari-400-normal.woff2", 0.7 if bold else 0.0)
		_fonts[key] = _bundled("tiro-devanagari-sanskrit-latin-400-normal.woff2", 0.8 if bold else 0.0, d)
		return _fonts[key]
	var deva := SystemFont.new()
	deva.font_names = PackedStringArray(["Nirmala UI", "Mangal", "Noto Serif Devanagari"])
	deva.font_weight = 700 if bold else 400
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Georgia", "Cambria", "Times New Roman", "Noto Serif"])
	f.font_weight = 700 if bold else 400
	f.fallbacks = [deva]
	_fonts[key] = f
	return f


# --- save data -------------------------------------------------------------------------------

## Best time for a ride, by its key: the number of a ready-made run, or "from > to" for your own.
static func best(key: String) -> float:
	return _save.get_value("best", key, 0.0)


## Keep the time if it beats the old one. Returns the previous best (0 if none).
static func record(key: String, t: float) -> float:
	var old := best(key)
	if old == 0.0 or t < old:
		_save.set_value("best", key, t)
		_save.save(save_path)
	return old


## The last ride you picked yourself, as [from, to], or empty.
static func last_ride() -> Array:
	return _save.get_value("settings", "last_ride", [])


static func remember_ride(from: String, to: String) -> void:
	_save.set_value("settings", "last_ride", [from, to])
	_save.save(save_path)


## The galla: every rupee ever earned, kept in the cash box under the seat.
static func cash() -> int:
	return _save.get_value("money", "galla", 0)


static func add_cash(n: int) -> void:
	_save.set_value("money", "galla", cash() + n)
	_save.save(save_path)


## The longest flights by a passenger, best first: [metres, who, street].
static func flights() -> Array:
	return _save.get_value("records", "flights", [])


## Where this flight comes in the list (0 the new record), or -1 if it does not make the top five.
## keep: false for test runs, which see the list but never write it.
static func record_flight(m: float, who: String, street: String, keep := true) -> int:
	var list := flights()
	var at := list.size()
	for i in list.size():
		if m > float(list[i][0]):
			at = i
			break
	if at >= 5:
		return -1
	if keep:
		list.insert(at, [snappedf(m, 0.1), who, street])
		_save.set_value("records", "flights", list.slice(0, 5))
		_save.save(save_path)
	return at


## The map turning with the rickshaw (true) or north always up (false, the first time).
static func turn_map_on() -> bool:
	return _save.get_value("settings", "turn_map", false)


static func set_turn_map(on: bool) -> void:
	_save.set_value("settings", "turn_map", on)
	_save.save(save_path)


static func music_on() -> bool:
	return _save.get_value("settings", "music", true)


static func set_music(on: bool) -> void:
	_save.set_value("settings", "music", on)
	_save.save(save_path)
	if on:
		_music.play()
	else:
		_music.stop()


# --- sound -----------------------------------------------------------------------------------

static func play(sound: String, pitch := 1.0, db := 0.0) -> void:
	if _hushed or _players.is_empty() or not _sounds.has(sound):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[sound]
	p.pitch_scale = pitch
	p.volume_db = db
	p.play()


## Someone else's horn, quieter with distance. Never more than one every tenth of a second.
static func other_horn(kind: String, distance: float, pitch: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_horn < 110 or distance > 900.0:
		return
	_last_horn = now
	play(kind, pitch, -13.0 - distance / 42.0)


static func engine(pitch: float, db: float) -> void:
	if _engine:
		_engine.pitch_scale = pitch
		_engine.volume_db = db


## Rain on the hood: 0 silent … 1 pouring.
static func rain(level: float) -> void:
	if _rain == null or _hushed:
		return
	if level < 0.02:
		if _rain.playing:
			_rain.stop()
		return
	if not _rain.playing:
		_rain.play()
	_rain.volume_db = linear_to_db(level) - 9.0


## Dhol-tasha on the roof: the music, loud, whether music is on or not; then back as it was.
static func dhol(on: bool) -> void:
	if _music == null or _hushed:
		return
	_music.volume_db = 0.0 if on else -13.0
	_music.pitch_scale = 1.06 if on else 1.0
	if on and not _music.playing:
		_music.play()
	elif not on and not music_on():
		_music.stop()


static func horn(on: bool) -> void:
	if _horn and on != _horn.playing and not _hushed:
		if on:
			_horn.play()
		else:
			_horn.stop()


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.0
	for v in samples:
		peak = maxf(peak, absf(v))
	var gain := 0.95 / peak if peak > 0.95 else 1.0
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(samples[i] * gain * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	return w


static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


static func _mix(into: PackedFloat32Array, part: PackedFloat32Array, at: float, gain: float) -> void:
	var start := int(at * RATE)
	var n := into.size()
	for i in part.size():
		var k := (start + i) % n         # wraps, so loops join without a gap
		into[k] += part[i] * gain


## A buzzy electric horn: a few pitches, each rich in overtones.
static func _horn_wave(freqs: Array, seconds: float, gain: float, loop := false) -> AudioStreamWAV:
	var b := _buf(seconds)
	for i in b.size():
		var t := float(i) / RATE
		var v := 0.0
		for f: float in freqs:
			if loop:
				f = roundf(f * seconds) / seconds
			v += signf(sin(TAU * f * t)) * 0.3 + sin(TAU * f * 2.0 * t) * 0.3 + sin(TAU * f * 3.0 * t) * 0.25
		var env := 1.0 if loop else minf(1.0, minf(t * 60.0, (seconds - t) * 30.0))
		b[i] = v / freqs.size() * gain * env
	return _wav(b)


static func _thud(seconds: float, f0: float, f1: float, noise: float, decay: float) -> PackedFloat32Array:
	var b := _buf(seconds)
	var phase := 0.0
	var low := 0.0
	for i in b.size():
		var t := float(i) / RATE
		phase += TAU * lerpf(f0, f1, minf(1.0, t * 14.0)) / RATE
		low = lerpf(low, randf_range(-1.0, 1.0), 0.45)
		b[i] = (sin(phase) * (1.0 - noise) + low * noise) * exp(-t * decay) * minf(1.0, t * 900.0)
	return b


static func _clank(seconds: float, freqs: Array, decay: float, gain: float) -> PackedFloat32Array:
	var b := _buf(seconds)
	for i in b.size():
		var t := float(i) / RATE
		var v := randf_range(-0.3, 0.3) * exp(-t * 60.0)
		for k in freqs.size():
			v += sin(TAU * float(freqs[k]) * t) * exp(-t * decay * (1.0 + k * 0.5)) / freqs.size()
		b[i] = v * gain
	return b


static func _make_sounds() -> void:
	_sounds["crash"] = _wav(_thud(0.5, 160.0, 45.0, 0.62, 9.0))
	_sounds["bump"] = _wav(_thud(0.22, 190.0, 70.0, 0.4, 20.0))
	_sounds["jolt"] = _wav(_thud(0.18, 110.0, 55.0, 0.25, 22.0))
	_sounds["clank"] = _wav(_clank(0.3, [820.0, 1370.0, 2210.0], 16.0, 0.6))
	_sounds["tick"] = _wav(_clank(0.12, [880.0], 22.0, 0.5))
	_sounds["go"] = _wav(_clank(0.6, [1318.0, 1760.0], 5.0, 0.6))
	_sounds["bell"] = _wav(_clank(1.6, [1046.0, 2093.0, 2793.0], 2.6, 0.6))
	_sounds["horn_scooter"] = _horn_wave([587.0], 0.14, 0.4)
	_sounds["horn_car"] = _horn_wave([415.0, 523.0], 0.3, 0.45)
	_sounds["horn_bus"] = _horn_wave([233.0, 294.0, 349.0], 0.6, 0.5)
	_sounds["horn_rickshaw"] = _horn_wave([370.0, 440.0], 0.2, 0.45)
	# near miss: a quick rush of air
	var w := _buf(0.32)
	var low := 0.0
	for i in w.size():
		var t := float(i) / w.size()
		low = lerpf(low, randf_range(-1.0, 1.0), 0.08 + 0.3 * t)
		w[i] = low * sin(PI * t) * 1.1
	_sounds["whoosh"] = _wav(w)
	# traffic policeman's whistle
	w = _buf(0.5)
	for i in w.size():
		var t := float(i) / RATE
		w[i] = sin(TAU * (2300.0 + 90.0 * sin(TAU * 34.0 * t)) * t) * 0.3 * minf(1.0, minf(t * 40.0, (0.5 - t) * 12.0))
	_sounds["whistle"] = _wav(w)
	# burst of josh
	w = _buf(0.45)
	var phase := 0.0
	for i in w.size():
		var t := float(i) / w.size()
		phase += TAU * lerpf(180.0, 620.0, t * t) / RATE
		w[i] = (sin(phase) * 0.5 + signf(sin(phase * 0.5)) * 0.2) * sin(PI * t) * 0.6
	_sounds["josh"] = _wav(w)
	# the ambulance: a rising and falling wail
	w = _buf(1.25)
	phase = 0.0
	for i in w.size():
		var t := float(i) / RATE
		phase += TAU * (720.0 + 520.0 * sin(PI * t / 1.25)) / RATE
		w[i] = (sin(phase) * 0.6 + sin(phase * 2.0) * 0.2 + signf(sin(phase)) * 0.12) * minf(1.0, minf(t * 30.0, (1.25 - t) * 30.0)) * 0.7
	_sounds["siren"] = _wav(w)
	# a wedding band: brass on a bouncing figure, and a drum
	var beat := 0.21
	w = _buf(beat * 12)
	var tune: Array[float] = [392.0, 392.0, 440.0, 392.0, 523.0, 494.0, 392.0, 392.0, 440.0, 392.0, 587.0, 523.0]
	for k in tune.size():
		var note := _buf(beat * 0.95)
		for i in note.size():
			var t := float(i) / RATE
			var p := fposmod(t * tune[k], 1.0)
			note[i] = ((p * 2.0 - 1.0) * 0.4 + sin(TAU * tune[k] * 2.0 * t) * 0.2) * minf(1.0, minf(t * 80.0, (note.size() - i) / 400.0))
		_mix(w, note, k * beat, 0.6)
		_mix(w, _thud(0.18, 140.0, 60.0, 0.2, 18.0), k * beat, 0.7 if k % 2 == 0 else 0.35)
	_sounds["band"] = _wav(w)
	# the garbage tempo's little tune, on bells
	w = _buf(2.6)
	var bells: Array[float] = [784.0, 659.0, 784.0, 880.0, 784.0, 659.0, 523.0, 587.0, 659.0, 523.0]
	for k in bells.size():
		_mix(w, _clank(0.5, [bells[k], bells[k] * 2.01], 7.0, 0.7), k * 0.24, 0.55)
	_sounds["ghanta"] = _wav(w)
	# a kick: a foot meeting tin
	var kick := _thud(0.22, 170.0, 60.0, 0.5, 16.0)
	_mix(kick, _clank(0.18, [610.0, 1130.0], 24.0, 0.5), 0.0, 0.5)
	_sounds["kick"] = _wav(kick)
	# something picked up: a bright run of notes
	w = _buf(0.5)
	for k in 4:
		_mix(w, _clank(0.3, [[880.0, 1108.0, 1318.0, 1760.0][k]], 9.0, 0.6), k * 0.06, 0.6)
	_sounds["pickup"] = _wav(w)
	# a stall: a spoon on a glass
	_sounds["ting"] = _wav(_clank(0.5, [2637.0, 3951.0], 10.0, 0.5))
	# pan masala leaving the driver: a puff of breath with a wet click on the end
	w = _buf(0.24)
	low = 0.0
	for i in w.size():
		var t := float(i) / w.size()
		low = lerpf(low, randf_range(-1.0, 1.0), 0.35 - 0.25 * t)
		w[i] = low * (1.0 - t) * minf(1.0, t * 30.0) * 0.9
	_mix(w, _thud(0.05, 900.0, 300.0, 0.6, 60.0), 0.17, 0.5)
	_sounds["spit"] = _wav(w)
	# and arriving on somebody's door
	_sounds["splat"] = _wav(_thud(0.2, 260.0, 90.0, 0.85, 22.0))
	# a passenger meeting the road
	_sounds["land"] = _wav(_thud(0.3, 120.0, 50.0, 0.5, 14.0))
	# a hand on a scooter rider's helmet
	_sounds["slap"] = _wav(_thud(0.09, 1400.0, 500.0, 0.95, 50.0))
	# somebody leaving the rickshaw through the side: a falling wail
	w = _buf(0.75)
	phase = 0.0
	for i in w.size():
		var t := float(i) / w.size()
		phase += TAU * (lerpf(560.0, 260.0, t) + 18.0 * sin(TAU * 7.0 * t * 0.75)) / RATE
		var saw := fposmod(phase / TAU, 1.0) * 2.0 - 1.0
		w[i] = (saw * 0.35 + sin(phase) * 0.4 + sin(phase * 3.0) * 0.12) * minf(1.0, minf(t * 25.0, (1.0 - t) * 6.0)) * 0.55
	_sounds["wail"] = _wav(w)
	# coins in the driver's palm
	w = _buf(0.5)
	for k in 3:
		_mix(w, _clank(0.25, [[2793.0, 3520.0, 3136.0][k], [4186.0, 4699.0, 4435.0][k]], 14.0, 0.5), k * 0.085, 0.5)
	_sounds["coins"] = _wav(w)
	# one fire-cracker: a sharp crack of noise and a thump under it
	w = _buf(0.22)
	low = 0.0
	for i in w.size():
		var t := float(i) / RATE
		low = lerpf(low, randf_range(-1.0, 1.0), 0.75)
		w[i] = low * exp(-t * 38.0) * 1.2
	_mix(w, _thud(0.12, 220.0, 70.0, 0.5, 30.0), 0.0, 0.6)
	_sounds["cracker"] = _wav(w)
	# a fuse catching: a short fizz
	w = _buf(0.5)
	for i in w.size():
		var t := float(i) / w.size()
		w[i] = randf_range(-1.0, 1.0) * 0.35 * minf(1.0, t * 12.0) * (1.0 - t) * (0.7 + 0.3 * sin(TAU * 31.0 * t))
	_sounds["fuse"] = _wav(w)
	# a cow: a low moo, sliding up and back down
	w = _buf(1.1)
	phase = 0.0
	for i in w.size():
		var t := float(i) / w.size()
		phase += TAU * (118.0 + 34.0 * sin(PI * t)) / RATE
		var saw := fposmod(phase / TAU, 1.0) * 2.0 - 1.0
		w[i] = (saw * 0.3 + sin(phase) * 0.5 + sin(phase * 2.0) * 0.2) * minf(1.0, minf(t * 8.0, (1.0 - t) * 5.0)) * 0.7
	_sounds["moo"] = _wav(w)
	# the fake VIP's hooter: two notes, up and down, twice
	w = _buf(0.9)
	phase = 0.0
	for i in w.size():
		var t := float(i) / RATE
		phase += TAU * (660.0 if fmod(t, 0.225) < 0.1125 else 880.0) / RATE
		w[i] = (signf(sin(phase)) * 0.25 + sin(phase) * 0.35) * minf(1.0, minf(t * 50.0, (0.9 - t) * 20.0))
	_sounds["vip"] = _wav(w)
	# out of CNG: the engine coughs, coughs, and stops
	w = _buf(1.4)
	for k in 5:
		_mix(w, _thud(0.16, 95.0 - k * 8.0, 50.0, 0.45, 24.0), [0.0, 0.18, 0.33, 0.62, 1.05][k], [0.8, 0.7, 0.6, 0.45, 0.3][k])
	_sounds["sputter"] = _wav(w)
	# CNG going in: a long hiss
	w = _buf(1.6)
	low = 0.0
	for i in w.size():
		var t := float(i) / w.size()
		low = lerpf(low, randf_range(-1.0, 1.0), 0.6)
		w[i] = low * 0.4 * minf(1.0, minf(t * 10.0, (1.0 - t) * 6.0))
	_sounds["pump"] = _wav(w)
	# tyres, scrubbing round in a handbrake turn
	w = _buf(0.7)
	phase = 0.0
	low = 0.0
	for i in w.size():
		var t := float(i) / w.size()
		phase += TAU * (1250.0 + 140.0 * sin(TAU * 9.0 * t)) / RATE
		low = lerpf(low, randf_range(-1.0, 1.0), 0.3)
		w[i] = (sin(phase) * 0.3 + low * 0.25) * minf(1.0, minf(t * 20.0, (1.0 - t) * 5.0))
	_sounds["screech"] = _wav(w)
	# a street dog: two sharp barks, rough at the edges
	w = _buf(0.42)
	phase = 0.0
	low = 0.0
	for i in w.size():
		var t := float(i) / RATE
		var b := 0 if t < 0.2 else 1
		var u := (t - b * 0.21) / 0.13
		if u < 0.0 or u > 1.0:
			w[i] = 0.0
			continue
		phase += TAU * lerpf(560.0, 330.0, u) * (1.0 - 0.06 * b) / RATE
		low = lerpf(low, randf_range(-1.0, 1.0), 0.5)
		var tone := sin(phase) + 0.55 * sin(phase * 2.0) + 0.3 * sin(phase * 3.0)
		w[i] = (tone * 0.32 + low * 0.22) * minf(1.0, u * 25.0) * pow(1.0 - u, 1.4)
	_sounds["bark"] = _wav(w)
	# a puddle, hit fast: a slap of water and the spray coming down
	w = _buf(0.6)
	low = 0.0
	var mid := 0.0
	for i in w.size():
		var t := float(i) / w.size()
		var n := randf_range(-1.0, 1.0)
		low = lerpf(low, n, 0.18)
		mid = lerpf(mid, n, 0.55)
		var slap := exp(-t * 26.0)
		var hiss := exp(-t * 4.5) * 0.5
		w[i] = (low * slap * 0.9 + (mid - low) * hiss * 0.5) * minf(1.0, t * 200.0)
	_sounds["splash"] = _wav(w)


## Rain: hiss with drops in it. Four seconds, looped.
static func _rain_loop() -> AudioStreamWAV:
	var b := _buf(4.0)
	var hp := 0.0
	var n := b.size()
	for i in n:
		var r := randf_range(-1.0, 1.0)
		hp = lerpf(hp, r, 0.35)
		b[i] = (r - hp) * 0.35
	for k in 260:
		var drop := _clank(0.05, [randf_range(1800.0, 4200.0)], 70.0, 1.0)
		_mix(b, drop, randf() * 4.0, randf_range(0.05, 0.22))
	for i in 1500:
		b[n - 1 - i] = lerpf(b[0], b[n - 1 - i], i / 1500.0)
	return _wav(b)


## The single-cylinder put-put-put. One second at a slow tick-over; pitch does the rest.
static func _engine_loop() -> AudioStreamWAV:
	var b := _buf(1.0)
	var pulse := _buf(0.07)
	for i in pulse.size():
		var t := float(i) / RATE
		pulse[i] = (sin(TAU * 82.0 * t) * 0.8 + sin(TAU * 171.0 * t) * 0.4 + randf_range(-0.22, 0.22)) * exp(-t * 46.0)
	for k in 22:
		_mix(b, pulse, k / 22.0, 0.75 if k % 2 == 0 else 0.6)
	return _wav(b)


## Distant city: rumble, with faint horns somewhere in it.
static func _street_loop() -> AudioStreamWAV:
	var b := _buf(6.0)
	var low := 0.0
	var mid := 0.0
	var n := b.size()
	for i in n:
		var r := randf_range(-1.0, 1.0)
		low = lerpf(low, r, 0.015)
		mid = lerpf(mid, r, 0.12)
		b[i] = low * 3.0 + mid * 0.22
	for i in 2000:      # soften the join
		b[n - 1 - i] = lerpf(b[0], b[n - 1 - i], i / 2000.0)
	for k in 13:
		var f: float = [430.0, 520.0, 610.0, 350.0][k % 4]
		var toot := _buf(0.12 + 0.2 * randf())
		for i in toot.size():
			var t := float(i) / RATE
			toot[i] = (signf(sin(TAU * f * t)) * 0.5 + sin(TAU * f * 2.0 * t) * 0.5) * minf(1.0, (toot.size() - i) / 900.0)
		_mix(b, toot, randf() * 6.0, randf_range(0.03, 0.09))
	return _wav(b)


## Dhol-tasha, as on Laxmi Road in Ganpati week: big low drums, a rattling tasha, cymbals.
static func _dhol_tasha() -> AudioStreamWAV:
	var step := 60.0 / 116.0 / 4.0
	var b := _buf(step * 64)
	var dhol := _thud(0.34, 120.0, 52.0, 0.06, 8.0)
	var rim := _thud(0.16, 260.0, 150.0, 0.12, 20.0)
	var tasha := _buf(0.09)
	var hp := 0.0
	for i in tasha.size():
		var t := float(i) / RATE
		var r := randf_range(-1.0, 1.0)
		hp = lerpf(hp, r, 0.5)
		tasha[i] = ((r - hp) * 0.7 + sin(TAU * 920.0 * t) * 0.45) * exp(-t * 52.0)
	var zanj := _buf(0.3)
	for i in zanj.size():
		var t := float(i) / RATE
		zanj[i] = (sin(TAU * 4100.0 * t) + sin(TAU * 5230.0 * t) + sin(TAU * 6710.0 * t) + randf_range(-1.0, 1.0)) * 0.2 * exp(-t * 13.0)
	var lows: Array = [[0, 3, 6, 8, 11, 14], [0, 3, 6, 8, 10, 12, 14]]
	for bar in 4:
		for s: int in lows[1 if bar == 3 else 0]:
			_mix(b, dhol, (bar * 16 + s) * step, 0.85 if s == 0 or s == 8 else 0.62)
		for s: int in [4, 12, 13]:
			_mix(b, rim, (bar * 16 + s) * step, 0.4)
		for s in 16:
			var accent := 0.42 if s % 4 == 0 else (0.30 if s % 4 == 3 else 0.17)
			_mix(b, tasha, (bar * 16 + s) * step, accent)
			if bar % 2 == 1 and s >= 12:
				_mix(b, tasha, (bar * 16 + s + 0.5) * step, 0.26)
		for s: int in [2, 6, 10, 14]:
			_mix(b, zanj, (bar * 16 + s) * step, 0.22)
	return _wav(b)

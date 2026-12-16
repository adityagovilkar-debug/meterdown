class_name Game
extends RefCounted
## Shared services, all static: controls, save data, fonts, and sounds made in code (no audio files).
## main.gd calls Game.setup(self) once at start; the sound players live under that node.
## (A static class rather than an autoload so `godot-cli check` can load every script alone.)

static var save_path := "user://teen_chaki_save.cfg"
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
static var _last_horn := 0
static var _fonts := {}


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


## Drop everything this class holds (called when the main scene leaves the tree).
static func shutdown() -> void:
	for p in _players + [_engine, _horn, _street, _music]:
		if p:
			p.stop()
			p.stream = null
	_players.clear()
	_sounds.clear()
	_fonts.clear()
	_engine = null
	_horn = null
	_street = null
	_music = null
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
	_keys("restart", [KEY_R])
	_keys("map", [KEY_TAB])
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

## Windows fonts, with a Devanagari face behind each so Marathi always shows.
static func font(bold := true) -> Font:
	if _fonts.has(bold):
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


# --- save data -------------------------------------------------------------------------------

static func best(run: int) -> float:
	return _save.get_value("best", str(run), 0.0)


## Keep the time if it beats the old one. Returns the previous best (0 if none).
static func record(run: int, t: float) -> float:
	var old := best(run)
	if old == 0.0 or t < old:
		_save.set_value("best", str(run), t)
		_save.save(save_path)
	return old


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
	if _players.is_empty() or not _sounds.has(sound):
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


static func horn(on: bool) -> void:
	if _horn and on != _horn.playing:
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

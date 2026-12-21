extends Node3D
## Last Light: an endless still sea, a dying star that takes half the sky, a watch that says how long is left. There is
## nothing else out here. Everything is built in code: no models, no pictures; the sounds come from sound/real.py.
## User args: --life=<seconds until the end> (default 240) · --left=<start with this many seconds> (tests, clips).
## --end=blast|hole is the first end (default hole); they take turns after that.
## Keys: 1 2 go to 17 seconds before that end. WASD / arrows walk on the water, Shift run, mouse look, F or right button the watch, Esc lets the mouse go.

enum End { BLAST, HOLE }
const LASTS: Array[float] = [15.0, 50.0]  # how long each end takes, then the loop begins again
# --- the last minutes, shot by shot. Seconds before the end:
const STIR: float = 60.0        # the clouds begin to drift toward the star
const LAST: float = 14.0        # the world goes dark, only the star is left; the eye narrows on it
const FALL: float = 5.4         # it falls in, behind the clouds; at PAUSE it is a point, and nothing happens for that long
const PAUSE: float = 1.9
# --- seconds after it:
const ARRIVES: float = 2.2      # the light comes first; then the wind that tears the clouds open, and the sound
const FRONT: float = 5.5        # the blast: the wave of light stands on the horizon
const TURNS: float = 3.2        # the hole: still growing, still white, the blast already begins to run back into the middle
const DIES: float = 15.2       # it has drained the whole sky; and it is seen whole, growing
const FAR_OFF: float = 15.2    # the quiet: only its black grows
const CUT: float = 20.4 # everything stops: black
const SLAM: float = 20.75 # and it is over you
const EYE: float = 1.65
const SUN: Vector3 = Vector3(0.0, 0.26, -1.0)

var life: float = 240.0
var left: float = 240.0
var sun_dir: Vector3 = SUN.normalized()
var pos: Vector3 = Vector3.ZERO
var vel: Vector3 = Vector3.ZERO
var yaw: float = 0.05
var pitch: float = 0.02
var look: Vector2 = Vector2(0.05, 0.02)  # the smoothed yaw / pitch the camera shows
var watch_up: bool = false
var loops: int = 0
var end: End = End.HOLE

var _t: float = 0.0
var _rough: float = 1.0
var _step: float = 0.0
var _rings: PackedVector4Array = PackedVector4Array()
var _ring: int = 0
var _raise: float = 0.0
var _raise_v: float = 0.0
var _sway: Vector2 = Vector2.ZERO
var _shake: float = 0.0
var _sky: ShaderMaterial = ShaderMaterial.new()
var _sea: ShaderMaterial = ShaderMaterial.new()
var _dial: ShaderMaterial = ShaderMaterial.new()
var _sea_node: MeshInstance3D = MeshInstance3D.new()
var _sun: DirectionalLight3D = DirectionalLight3D.new()
var _cam: Camera3D = Camera3D.new()
var _env: Environment = Environment.new()
var _watch: Node3D = Node3D.new()
var _digits: Label3D = Label3D.new()
var _voice: Dictionary[String, AudioStreamPlayer] = {}
var _draw: float = 0.0          # how far the clouds have gone toward what is in the sky, m
var _pull: float = 0.0          # and how fast, m/s
var _lens: float = 72.0
var _air: FastNoiseLite = FastNoiseLite.new()
var _veil: ColorRect = ColorRect.new()
var _hint: Label = Label.new()
var _bumps: NoiseTexture2D = null


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--life="):
			life = maxf(10.0, float(a.get_slice("=", 1)))
	left = life
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--left="):
			left = clampf(float(a.get_slice("=", 1)), 0.1, life)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--end="):
			end = maxi(0, ["blast", "hole"].find(a.get_slice("=", 1))) as End
	add_to_group("pane")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_rings.resize(12)
	_rings.fill(Vector4(0, 0, -100, 0))
	_bumps = _noise(0.018, true)
	var air3: NoiseTexture3D = NoiseTexture3D.new()
	var grain: FastNoiseLite = FastNoiseLite.new()
	grain.seed = 8
	grain.frequency = 0.034
	grain.fractal_octaves = 5
	grain.fractal_gain = 0.52
	air3.width = 96
	air3.height = 96
	air3.depth = 96
	air3.seamless = true
	air3.noise = grain
	_build_sky()
	_build_sea()
	_build_sound()
	for m: ShaderMaterial in [_sky, _sea]:
		m.set_shader_parameter("puffs", air3)
	_build_watch()
	_build_screen()
	add_child(_cam)
	var ceiling: AudioEffectHardLimiter = AudioEffectHardLimiter.new()
	ceiling.ceiling_db = -4.0
	AudioServer.add_bus_effect(0, ceiling)
	_cam.fov = _lens
	_cam.near = 0.03
	_cam.far = 60000.0
	_cam.current = true
	_show()


## What an agent may ask for instead of reading it off the picture (addons/pane).
func pane_state() -> Dictionary:
	return {"left": snappedf(left, 0.1), "life": life, "stage": "end" if left <= 0.0 else ("last" if left < LAST else "calm"),
		"pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1), snappedf(pos.z, 0.1)], "yaw_deg": snappedf(rad_to_deg(yaw), 0.1),
		"pitch_deg": snappedf(rad_to_deg(pitch), 0.1), "watch": watch_up, "end": ["blast", "hole"][end],
		"sound": AudioServer.get_driver_name(), "loud_db": snappedf(AudioServer.get_bus_peak_volume_left_db(0, 0), 0.1), "loops": loops}


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var m: Vector2 = (event as InputEventMouseMotion).relative
		yaw -= m.x * 0.0024
		pitch = clampf(pitch - m.y * 0.0024, -1.45, 1.45)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			watch_up = not watch_up
		elif event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F:
			watch_up = not watch_up
		elif event.physical_keycode in [KEY_1, KEY_2]:
			_again()
			end = (event.physical_keycode - KEY_1) as End
			left = minf(17.0, life)
		elif event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	_t += delta
	left -= delta
	if left < -LASTS[end]:
		_again()
		end = ((end + 1) % 2) as End
	_walk(delta)
	_show()


func _again() -> void:
	loops += 1
	left = life
	pos = Vector3.ZERO
	vel = Vector3.ZERO
	yaw = 0.05
	pitch = 0.02
	look = Vector2(yaw, pitch)
	_raise = 0.0
	_rough = 1.0
	_rings.fill(Vector4(0, 0, -100, 0))
	watch_up = false
	_lens = 72.0


func _key(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0


func _walk(delta: float) -> void:
	var want: Vector3 = Vector3(_key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT), 0.0, _key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP))
	want = want.limit_length(1.0).rotated(Vector3.UP, yaw)
	var speed: float = 3.0 * (2.4 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	vel = vel.lerp(want * speed, 1.0 - exp(-7.0 * delta))
	pos += vel * delta
	var nova: float = -left
	if end == End.HOLE and nova > SLAM + 6.0:  # it pulls
		pos.z -= delta * 0.10 * exp((nova - SLAM - 6.0) * 0.14)
	var was: float = _step
	_step += vel.length() * delta * 1.9
	if floorf(was / PI) != floorf(_step / PI):  # a foot comes down: a ring runs out from it
		var side: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, yaw) * (0.13 if fposmod(_step, TAU) < PI else -0.13)
		_drop(pos + side + vel * 0.08, clampf(vel.length() / 4.0, 0.35, 1.2))


func _drop(at: Vector3, strength: float) -> void:
	_rings[_ring] = Vector4(at.x, at.z, _t, strength)
	_ring = (_ring + 1) % _rings.size()


## Everything that follows from `left`: the star, the light, the sea, the watch, the picture's edges.
func _show() -> void:
	var delta: float = get_process_delta_time()
	var nova: float = -left if left <= 0.0 else -1.0
	var age: float = pow(clampf(1.0 - left / life, 0.0, 1.0), 1.6)
	var eye: Vector3 = pos + Vector3(0, EYE, 0)
	var focus: float = smoothstep(LAST, FALL + 1.0, left)
	var k: float = clampf((FALL - left) / (FALL - PAUSE), 0.0, 1.0)
	var waking: float = clampf(1.0 - left / STIR, 0.0, 1.0)
	var beat: float = 1.0 + (0.10 * waking + 0.10 * focus) * (_air.get_noise_1d(_t * 90.0) + _air.get_noise_1d(_t * 210.0 + 500.0))
	var hole: bool = end == End.HOLE
	# the star
	var red: Color = Color(1.0, 0.42, 0.19).lerp(Color(1.0, 0.13, 0.045), maxf(age, focus))
	var blue: Color = Color(0.34, 0.60, 1.0)
	var heat: float = smoothstep(0.88, 1.0, k)
	var size: float = lerpf(lerpf(0.46, 0.56, age), 0.030, k * k * k)
	var now: Dictionary[String, Variant] = {"age": maxf(age, focus), "dark": focus, "heat": heat, "size": size, "glare": (1.0 - 0.10 * focus) * beat,
		"boom": -1.0, "dying": 0.0, "sink": 0.0, "wall": 0.0, "far": 1e4, "laid": 0.0, "flicker": 1.0, "ringed": 0.0, "strain": 1.0, "clear_r": maxf(asin(size) * 1.12, 0.24), "heavy": 0.45 + 0.45 * waking}
	var lamp: Color = red.lerp(blue, heat)
	var power: float = lerpf(0.62, 0.20, focus) * lerpf(1.0, 0.75, k) * beat
	var edge: float = asin(size)
	var water: float = lerpf(0.62, 0.05, focus)
	var stir: float = lerpf(1.0, 0.45, focus)
	var lens: float = lerpf(72.0, 50.0, focus)
	_pull = 26.0 * waking * waking + 170.0 * focus * focus * (1.0 - 0.9 * smoothstep(0.7, 1.0, k))
	var tone: float = 0.0
	var hush: float = 0.55
	if nova >= 0.0:
		# no stage waits for the one before it to end: each begins inside it, at zero speed. The only cut is CUT
		var lit: float = smoothstep(0.0, 0.16, nova)
		var back: float = clampf((nova - TURNS) / (DIES - TURNS), 0.0, 1.0) if hole else 0.0     # how much has gone down
		var burn: float = lerpf(1.0, 0.42, smoothstep(2.6, 8.0, nova)) * (1.0 - 0.75 * smoothstep(0.55, 1.0, back)) if hole else 1.0
		now["dark"] = 1.0
		now["boom"] = nova if not hole or nova < 2.5 else 2.5 + 2.2 * (1.0 - exp(-(nova - 2.5) / 2.2))   # it loses its speed, it is not stopped
		now["dying"] = 1.0 if hole else 0.0
		now["size"] = 0.030 if nova < 0.8 else 0.0                              # the point it was burns away in the flash
		now["glare"] = 0.9 * exp(-nova * 9.0)
		lamp = lamp.lerp(Color(0.86, 0.90, 1.0), lit).lerp(Color(1.0, 0.16, 0.05), smoothstep(2.8, 8.0, nova) if hole else 0.0)
		power = lerpf(power, (0.85 + 3.2 * exp(-nova * 2.2)) * burn, lit)
		tone = lit
		hush = 0.55 * (1.0 - lit)
		edge = 3.6 * (1.0 - exp(-now["boom"] * 0.135)) * 0.95
		now["clear_r"] = 0.24 + edge * 1.05                                  # it opens the sky as it grows
		water = lerpf(water, (0.45 + 1.8 * exp(-nova * 1.6)) * burn + 0.02, lit)
		stir = 0.6 + 2.4 * smoothstep(ARRIVES - 0.8, ARRIVES + 0.6, nova) * (1.0 - 0.8 * smoothstep(ARRIVES + 0.6, DIES + 1.0, nova) if hole else 1.0)
		lens = lerpf(50.0, 80.0, 1.0 - exp(-nova * 3.2))                     # the eye is thrown open
		_pull = -2600.0 * exp(-pow((nova - ARRIVES - 0.25) / 0.55, 2.0))     # the wind: the clouds are blown out over your head
		now["heavy"] = lerpf(0.9, -0.25, smoothstep(ARRIVES - 0.2, ARRIVES + 0.9, nova))
		if back > 0.0:
			# the same hole as at the end: a point that grows with what it eats. The sky goes down into it as heavily as
			# the clouds will: slowly, all of it, and no faster than something that size can move
			now["sink"] = 2.10 * pow(back, 1.8)
			now["far"] = 1.0 / lerpf(1.0 / 8900.0, 1.0 / 21.0, (1.0 - pow(1.0 - back, 1.6)) * smoothstep(0.0, 0.2, back))
			now["laid"] = lerpf(3.0, 6.0, smoothstep(0.03, 0.45, back))
			now["flicker"] = lerpf(1.0, _flicker(nova), smoothstep(0.1, 0.6, back))
			var own: float = smoothstep(0.55, 1.0, back)                          # by now the light is the hole's
			lamp = lamp.lerp(Color(1.0, 0.78, 0.72), own)
			power = lerpf(power, 1.15 * now["flicker"], own)
			now["ringed"] = own
			var ring: float = asin(minf(2.6 / now["far"], 1.0)) * 1.35
			now["clear_r"] = lerpf(0.24 + edge * 1.05, 0.34, pow(back, 1.4))         # the clouds close in behind it
			edge = lerpf(edge, ring, pow(back, 1.4))
			now["heavy"] = lerpf(-0.25, 1.0, smoothstep(0.15, 1.0, back))
			_pull = lerpf(_pull, 170.0, smoothstep(0.0, 0.6, back))
			lens = lerpf(lens, 62.0, smoothstep(0.0, 1.0, back))
			stir = lerpf(stir, 0.5, smoothstep(0.0, 0.7, back))
			water = lerpf(water, 0.02 + 0.0575 * now["flicker"], smoothstep(0.0, 1.0, back))
			tone = 1.0 - smoothstep(0.2, 1.0, back)
			hush = 0.85 * smoothstep(0.05, 0.5, back)
		if not hole:
			now["wall"] = 0.004 * (exp((nova - FRONT) * 0.80) - 1.0) if nova > FRONT else 0.0
		elif nova > DIES:
			tone = 0.0
			hush = 0.85
			# it has eaten the sky and nothing hides it any more: with nothing left to burn its light goes down, and the black
			# itself keeps coming, faster and faster, and the cut still doubles it
			var near: float = clampf((nova - DIES) / (CUT - DIES), 0.0, 1.0)
			var starved: float = 1.0 - 0.86 * smoothstep(0.0, 0.85, near)
			now["far"] = 21.0 - 1.6 * near - 5.4 * near * near
			now["boom"] = -1.0
			now["sink"] = 0.0
			now["ringed"] = 1.0
			now["clear_r"] = maxf(0.34, asin(2.6 / now["far"]) * 1.75)
			now["flicker"] = _flicker(nova) * (starved if nova < SLAM else 1.0)
			now["laid"] = 6.0
			now["heavy"] = 1.0
			lamp = Color(1.0, 0.78, 0.72)
			power = 1.15 * now["flicker"]
			water = 0.02 + 0.05 * power
			stir = 0.42
			lens = lerpf(62.0, 60.0, smoothstep(DIES, CUT, nova))
			_pull = 170.0
			if nova >= SLAM:
				now["clear_r"] = 0.0
				var a: float = nova - SLAM
				now["far"] = 1.30 + 3.45 * exp(-pow(a / 17.0, 2.0))               # at once too big for the frame
				now["laid"] = 5.9
				now["strain"] = 1.0 + 0.16 * a
				var swallowed: float = smoothstep(2.6, 1.7, now["far"])          # bright until it leaves the frame, then nothing
				power = lerpf(0.72, 1.25, smoothstep(0.0, 16.0, a)) * now["flicker"] * (1.0 - swallowed)
				now["flicker"] = now["flicker"] * lerpf(1.0, 1.6, smoothstep(0.0, 16.0, a))
				water = 0.17 * now["flicker"] * (1.0 - swallowed)
				stir = 2.2
				lens = lerpf(84.0, 66.0, smoothstep(0.0, 22.0, a))                  # and then it comes closer by itself
				_pull = 170.0 + 26.0 * a + 1.6 * a * a
			edge = asin(minf(2.6 / now["far"], 1.0)) * 1.35
	_draw += _pull * delta
	now["draw"] = _draw
	now["lamp"] = Vector3(lamp.r, lamp.g, lamp.b) * power
	now["lamp_r"] = edge
	for m: ShaderMaterial in [_sky, _sea]:
		for n: String in now:
			m.set_shader_parameter(n, now[n])
	_sea.set_shader_parameter("t", _t)
	_sea.set_shader_parameter("tone", tone)
	_sea.set_shader_parameter("hush", hush)
	_sea.set_shader_parameter("front", 26000.0 * exp(-(nova - FRONT) * 1.05) if now["wall"] > 0.0 else 1e6)
	_sea.set_shader_parameter("shine", Vector3(lamp.r, lamp.g, lamp.b) * water)
	_sun.light_color = lamp
	_sun.light_energy = 0.25 + 1.9 * minf(power, 2.0)
	_env.ambient_light_energy = 0.5 + 0.5 * minf(power, 1.0)
	_lens = lerpf(_lens, lens, 1.0 - exp(-delta * 9.0)) if absf(nova - SLAM) > 0.1 or not hole else lens
	_rough = lerpf(_rough, stir, 1.0 - exp(-delta * 1.5))
	_sea.set_shader_parameter("rough", _rough)
	_cam.fov = _lens
	_sea.set_shader_parameter("rings", _rings)
	_sea_node.position = Vector3(pos.x, 0.0, pos.z)


	# the eye
	look = look.lerp(Vector2(yaw, pitch), 1.0 - exp(-26.0 * delta))
	_shake = lerpf(_shake, 0.0012 * focus * k if nova < 0.0 else ((0.006 + 0.034 * exp(-(nova - SLAM) * 1.5)) if hole and nova > SLAM else 0.045 * exp(-absf(nova - ARRIVES) * 1.6) * (1.0 if nova < CUT else 0.0)), 1.0 - exp(-8.0 * delta))
	var pace: float = clampf(vel.length() / 6.0, 0.0, 1.0)
	var bob: Vector3 = Vector3(cos(_step) * 0.028, absf(sin(_step)) * 0.045, 0.0) * pace
	_cam.basis = Basis.from_euler(Vector3(look.y + _shake * sin(_t * 47.0), look.x + _shake * sin(_t * 39.0 + 1.0),
		_shake * 0.6 * sin(_t * 31.0)))
	_cam.position = eye + _cam.basis * bob
	_turn_watch(delta, pace)

	# opening eyes at the start, white at the end
	var born: float = life - left
	var dark: float = 1.0 - smoothstep(0.1, 2.2, born) if (left > 0.0 and (loops > 0 or left > life - 3.0)) else 0.0
	var white: float = smoothstep(LASTS[end] - 4.5, LASTS[end] - 0.7, nova) if nova >= 0.0 and end != End.HOLE else 0.0
	if end == End.HOLE and nova > 0.0 and nova < SLAM + 1.0:
		dark = 1.0 if nova >= CUT and nova < SLAM else 0.0
	elif end == End.HOLE and nova > 0.0:
		dark = smoothstep(LASTS[end] - 3.0, LASTS[end] - 1.4, nova)
	_veil.color = Color(1, 1, 1, white) if white > 0.0 else Color(0, 0, 0, dark)
	_mix(age, nova)
	_hint.modulate.a = smoothstep(2.0, 3.0, born) * smoothstep(11.0, 9.0, born) if loops == 0 and left > 0.0 else 0.0


## Not a lamp: it jumps like weather. Far off it breathes; near, it flares and drops several times a second.
func _flicker(nova: float) -> float:
	var n: float = _air.get_noise_1d(_t * 100.0) + 0.6 * _air.get_noise_1d(_t * 260.0 + 900.0)
	if nova < SLAM:
		return clampf(0.95 + 0.6 * n, 0.45, 1.6)
	return clampf(0.95 + 1.5 * n + 1.2 * exp(-(nova - SLAM) * 1.6), 0.22, 2.6)


func _turn_watch(delta: float, pace: float) -> void:
	_raise_v += ((1.0 if watch_up else 0.0) - _raise) * 95.0 * delta  # a spring: it overshoots a little and settles
	_raise_v *= exp(-13.0 * delta)
	_raise += _raise_v * delta
	_sway = _sway.lerp((Vector2(yaw, pitch) - look) * 2.2, 1.0 - exp(-9.0 * delta))
	var down: Vector3 = Vector3(0.13, -0.31, -0.23)
	var up: Vector3 = Vector3(0.052, -0.034, -0.205)
	_watch.visible = _raise > 0.02
	_watch.position = down.lerp(up, _raise) + Vector3(sin(_step) * 0.004, absf(cos(_step)) * 0.005, 0.0) * pace \
		+ Vector3(0.0, 0.0014 * sin(_t * 1.3), 0.0)
	_watch.basis = Basis.from_euler(Vector3(-0.20 + (1.0 - _raise) * 1.3 + _sway.y, -0.20 + (1.0 - _raise) * -0.9 + _sway.x,
		-0.06 + _sway.x * 0.8 + 0.012 * sin(_t * 0.8)))
	var s: float = maxf(left, 0.0)
	var whole: int = ceili(s)
	_digits.text = "%d:%02d" % [whole / 60, whole % 60]
	var ink: Color = Color(1.0, 0.66, 0.33) if s > 30.0 else Color(1.0, 0.20, 0.08)
	if s < 10.0 and s > 0.0:
		ink = ink.lerp(Color(1.0, 0.75, 0.6), 0.5 + 0.5 * cos(s * TAU))
	_digits.modulate = ink * 0.95
	_dial.set_shader_parameter("left", s / life)
	_dial.set_shader_parameter("ink", ink)
	var f: float = float(whole) - s  # 0..1 since the last jump: the hand goes back a second with a little recoil
	_dial.set_shader_parameter("second", fposmod(float(whole % 60) + exp(-f * 22.0) * cos(f * 60.0), 60.0) / 60.0)


# --- sky, sea, watch, screen ----------------------------------------------------------------------------------------

func _build_sky() -> void:
	_sky = _shader("res://sky.gdshader")
	_sky.set_shader_parameter("sun_dir", sun_dir)
	var sky: Sky = Sky.new()
	sky.sky_material = _sky
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.glow_enabled = true
	_env.glow_intensity = 0.42
	_env.glow_strength = 1.05
	_env.glow_bloom = 0.0
	_env.glow_hdr_threshold = 1.3
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.08
	_env.adjustment_saturation = 1.0
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_sun.look_at_from_position(sun_dir * 10.0, Vector3.ZERO)
	add_child(_sun)


func _build_sea() -> void:
	var disc: PlaneMesh = PlaneMesh.new()  # flat: the swell is in the light, and the rim is past the far horizon
	disc.size = Vector2.ONE * 60000.0
	_sea = _shader("res://sea.gdshader")
	_sea.set_shader_parameter("sun_dir", sun_dir)
	_sea.set_shader_parameter("ripples", _bumps)
	_sea_node.mesh = disc
	_sea_node.material_override = _sea
	_sea_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sea_node.extra_cull_margin = 100.0
	add_child(_sea_node)


## Made by sound/real.py from one recording; the game is silent without them.
func _build_sound() -> void:
	if not FileAccess.file_exists("res://sound/rise.wav"):
		return
	for n: String in ["low", "hit", "birth", "rise", "wall"]:
		var w: AudioStreamWAV = AudioStreamWAV.load_from_file("res://sound/%s.wav" % n)
		if n in ["low", "rise", "wall"]:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_end = int(w.get_length() * w.mix_rate)
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.stream = w
		add_child(p)
		_voice[n] = p


## Each voice's loudness, 0..1. Light comes first and in silence; the sound arrives with the wind.
func _mix(age: float, nova: float) -> void:
	if _voice.is_empty():
		return
	var calm: bool = nova < 0.0
	var close: float = smoothstep(LASTS[end] - 1.6, LASTS[end] - 1.4, nova)
	# one line: the moan sinks away with the light; the flash is silent; the blow; then nothing; the climb is for the hole
	var loud: bool = end == End.HOLE and nova >= SLAM
	var low: float = (0.12 + 0.50 * age) * smoothstep(0.0, 5.0, life - left) * smoothstep(PAUSE, FALL, left) if calm else 0.0
	if not calm and end == End.BLAST:
		low = 0.8 * smoothstep(ARRIVES, ARRIVES + 3.0, nova) * (1.0 - close)
	elif not calm and nova > FAR_OFF and nova < CUT:
		low = 0.16 * smoothstep(FAR_OFF, FAR_OFF + 2.0, nova)
	_set_voice("low", low)
	if loud:
		_once("hit", true, 1.0, maxf(0.0, nova - SLAM))
	elif not calm and end == End.HOLE and nova > SLAM - 0.4:
		_once("hit", false, 0.0, 0.0)
	else:
		_once("hit", nova > ARRIVES and (end == End.BLAST or nova < CUT), 1.0, maxf(0.0, nova - ARRIVES))
		if end == End.HOLE and not calm:
			_voice["hit"].volume_db = linear_to_db(maxf(1.0 - smoothstep(TURNS, TURNS + 2.5, nova), 0.0001)) - 3.0
	_once("birth", end == End.HOLE and nova > 17.5 and nova < CUT, 0.35, maxf(0.0, nova - 17.5))
	_set_voice("wall", (1.0 - close) if loud else 0.0)
	var gulp: float = 0.42 * smoothstep(TURNS, DIES - 0.2, nova) * (1.0 - smoothstep(DIES, DIES + 3.0, nova)) if end == End.HOLE and nova > TURNS and nova < CUT else 0.0   # it climbs while it drains, and sinks away
	_set_voice("rise", 0.75 * smoothstep(SLAM + 4.0, SLAM + 22.0, nova) * (1.0 - close) if loud else gulp)


func _set_voice(n: String, loud: float) -> void:
	var p: AudioStreamPlayer = _voice[n]
	if loud <= 0.001:
		p.stop()
		return
	p.volume_db = linear_to_db(loud) - 3.0
	if not p.playing:
		p.play()


func _once(n: String, on: bool, loud: float, since: float) -> void:
	var p: AudioStreamPlayer = _voice[n]
	if on and not p.playing and since < 0.3:
		p.volume_db = linear_to_db(loud) - 3.0
		p.play(since)
	elif not on:
		p.stop()


func _build_watch() -> void:
	var brass: StandardMaterial3D = StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.47, 0.21)
	brass.metallic = 1.0
	brass.roughness = 0.27
	brass.normal_enabled = true
	brass.normal_texture = _bumps
	brass.normal_scale = 0.10
	brass.uv1_triplanar = true
	brass.uv1_scale = Vector3.ONE * 9.0
	var face_on: Vector3 = Vector3(PI / 2.0, 0.0, 0.0)
	var body: CylinderMesh = CylinderMesh.new()
	body.top_radius = 0.0475
	body.bottom_radius = 0.0475
	body.height = 0.011
	body.radial_segments = 72
	_put(body, brass, Vector3(0, 0, -0.0065), _watch).rotation = face_on
	for ring: Array in [[0.0425, 0.0505, 0.0], [0.0445, 0.0515, -0.010]]:
		var t: TorusMesh = TorusMesh.new()
		t.inner_radius = ring[0]
		t.outer_radius = ring[1]
		t.rings = 72
		t.ring_segments = 18
		_put(t, brass, Vector3(0, 0, ring[2]), _watch).rotation = face_on
	var neck: CylinderMesh = CylinderMesh.new()
	neck.top_radius = 0.0065
	neck.bottom_radius = 0.0075
	neck.height = 0.012
	_put(neck, brass, Vector3(0, 0.0555, -0.005), _watch)
	var crown: CylinderMesh = CylinderMesh.new()
	crown.top_radius = 0.0085
	crown.bottom_radius = 0.0085
	crown.height = 0.008
	crown.radial_segments = 14
	_put(crown, brass, Vector3(0, 0.0645, -0.005), _watch)
	var bow: TorusMesh = TorusMesh.new()
	bow.inner_radius = 0.0115
	bow.outer_radius = 0.0145
	_put(bow, brass, Vector3(0, 0.0725, -0.005), _watch).rotation = face_on
	var p: Vector3 = Vector3(0.013, 0.0725, -0.006)
	for i: int in 44:  # the chain falls over the side and out of the picture, link by link
		var u: float = i / 43.0
		var way: Vector3 = Vector3(0.55 * (1.0 - u) * (1.0 - u) + 0.06, 0.10 - 1.7 * u, -0.05).normalized()
		var link: TorusMesh = TorusMesh.new()
		link.inner_radius = 0.0021
		link.outer_radius = 0.0034
		link.rings = 16
		link.ring_segments = 8
		var n: MeshInstance3D = _put(link, brass, p, _watch)
		var across: Vector3 = way.cross(Vector3.BACK).normalized().rotated(way, 0.4 + (PI / 2.0) * float(i % 2))
		n.basis = Basis(across, across.cross(way).normalized() * -1.0, way * 1.5)
		p += way * 0.0068
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2.ONE * 0.0905
	_dial = _shader("res://dial.gdshader")
	_put(q, _dial, Vector3(0, 0, 0.0002), _watch)
	_digits.font_size = 150
	_digits.pixel_size = 0.000148
	_digits.outline_size = 0
	_digits.position = Vector3(0, 0.0005, 0.0012)
	_digits.no_depth_test = false
	_watch.add_child(_digits)
	var glow: OmniLight3D = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.72, 0.45)
	glow.light_energy = 0.10
	glow.omni_range = 0.5
	glow.position = Vector3(-0.06, 0.09, 0.12)
	_watch.add_child(glow)
	for n: Node in _watch.get_children():
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cam.add_child(_watch)


func _build_screen() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_veil)
	_hint.text = "W A S D        F        1  2"
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = -64.0
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", Color(1, 0.93, 0.85, 0.75))
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hint)


func _put(mesh: Mesh, mat: Material, at: Vector3, under: Node = self) -> MeshInstance3D:
	var n: MeshInstance3D = MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	under.add_child(n)
	return n


func _shader(path: String) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(path) as Shader
	return m


func _noise(freq: float, normal: bool) -> NoiseTexture2D:
	var f: FastNoiseLite = FastNoiseLite.new()
	f.seed = 21
	f.frequency = freq
	f.fractal_octaves = 5
	var t: NoiseTexture2D = NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.generate_mipmaps = true
	t.as_normal_map = normal
	t.bump_strength = 6.0
	t.noise = f
	return t

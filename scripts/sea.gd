extends Node

# [offset from prevailing (deg), wavelength (m)]
const WAVE_TABLE := [[0.0, 48.0], [25.0, 24.0], [-35.0, 12.0], [60.0, 6.0]]
const PEAK_FACTOR := 0.83  # Pierson-Moskowitz peak wavelength per squared wind speed
const MIN_PEAK := 2.0  # m, keeps a ripple in a dead calm
const WAVE_STEEPNESS := 0.0155  # amplitude as a share of wavelength in a fully grown sea
const WAVE_DECAY := 0.625  # how fast waves longer than the peak fade
const WAVE_SUM := 0.58  # m, sum of amplitudes at a wave scale of 1

const WEATHER := 1.5  # how widely the wind varies
const MAX_WAVES := 2.4
const SPELL := 480.0  # s, each brings one lot of bad weather
const GALE := 15.0  # m/s, the wind in the thick of a storm
const SWELL_LENGTH := 62.0  # m between the great seas of a storm
const SWELL_SIZE := 2.3  # m above and below the level
const SURF := 0.55  # how fast water tumbles in a breaking crest, as a share of the wave's own speed
const HARBOUR := Vector3(40.0, 130.0, 0.3)  # calm within x m of the dock, open sea beyond y m, waves cut to z
const LEE_REACH := 9.0  # hill heights for the shelter to fade to 1/e
const LEE_DEPTH := 0.7  # most wind a hill can block, as a share of the open wind
const LEE_SPREAD := 0.1  # metres wider on each side per metre downwind

var time := 0.0:
	set(value):
		time = value
		_scale = -1.0
		_run = Vector2.ZERO
var _scale := -1.0
var swell_now := 0.0  # m, SWELL_SIZE as far as the storm has raised it
var topples_at := 1.0  # how high a stretch of crest must stand to topple
var run_seed := 0
var storm_override = null:  # 0 to 1, or null
	set(value):
		storm_override = value
		_scale = -1.0
var wind_override = null  # Vector3 or null
var waves_enabled := true
var harbour := Vector2.INF  # centre of the starting dock, set by World
var hills := PackedVector4Array()  # x, z, radius, height
var _run := Vector2.ZERO
var prevailing := 0.0  # rad, direction the air moves toward, in the XZ plane
var waves: Array[Array] = []  # [dir: Vector2, k: float, omega: float, amp: float, phase: float]
# The same by column, for heights(); _turns is how far each wave has turned by now, rad.
var _dirs := PackedVector2Array()
var _ks := PackedFloat64Array()
var _amps := PackedFloat64Array()
var _phases := PackedFloat64Array()
var _turns := PackedFloat64Array()
var _one := PackedVector2Array([Vector2.ZERO])

var n_speed := FastNoiseLite.new()
var n_dir := FastNoiseLite.new()
var n_gust := FastNoiseLite.new()


func _physics_process(delta: float) -> void:
	time += delta


# Plants and water read the wind from here: direction (x, z), speed at the camera, time.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var w := wind(camera.global_position if camera else Vector3.ZERO)
	var speed := w.length()
	if speed > 0.0:
		RenderingServer.global_shader_parameter_set("wind", Vector4(w.x / speed, w.z / speed, speed, time))


func configure(new_seed: int) -> void:
	run_seed = new_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	prevailing = rng.randf() * TAU
	_run = Vector2.ZERO
	var noises := [[n_speed, 0.004], [n_dir, 0.003], [n_gust, 0.012]]
	for i in noises.size():
		var noise: FastNoiseLite = noises[i][0]
		noise.seed = run_seed + i
		noise.frequency = noises[i][1]
		noise.fractal_octaves = 2
	waves.clear()
	for list in [_dirs, _ks, _phases]:
		list.clear()
	for row in WAVE_TABLE:
		var k: float = TAU / row[1]
		waves.append([Vector2.from_angle(prevailing + deg_to_rad(row[0])), k, sqrt(9.8 * k), 0.0, rng.randf() * TAU])
		_dirs.append(waves[-1][0])
		_ks.append(k)
		_phases.append(waves[-1][4])
	_refresh_waves()


# How bad the weather is: 0 is fair. Cloud comes first, then rain, and near 1 there is lightning.
func storm() -> float:
	return storm_at(time) if storm_override == null else storm_override


func storm_at(t: float) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, floori(t / SPELL)])
	var worst := minf(rng.randf_range(0.5, 1.3), 1.0)
	var since := fposmod(t, SPELL) - rng.randf_range(150.0, 230.0)
	var lasts := rng.randf_range(130.0, 200.0)
	return worst * smoothstep(0.0, 70.0, since) * (1.0 - smoothstep(lasts, lasts + 50.0, since))


func cloud() -> float:
	return smoothstep(0.0, 0.4, storm())


func rain() -> float:
	return smoothstep(0.4, 0.7, storm())


# Drifts between light airs and a near gale over a few minutes, mostly force 2 to 6. A storm brings its own.
func base_speed() -> float:
	return lerpf(5.5 * exp(WEATHER * n_speed.get_noise_1d(time)), GALE, smoothstep(0.2, 0.9, storm()))


# Changing wavelength would make crests race far from the origin.
func wave_heights(breeze: float) -> PackedFloat64Array:
	var peak := maxf(PEAK_FACTOR * breeze * breeze, MIN_PEAK)
	var amps := PackedFloat64Array()
	amps.resize(WAVE_TABLE.size())
	for i in WAVE_TABLE.size():
		var length: float = WAVE_TABLE[i][1]
		amps[i] = WAVE_STEEPNESS * length * exp(-WAVE_DECAY * (length / peak) ** 2)
	return amps


func _refresh_waves() -> void:
	_amps = wave_heights(base_speed())
	var sum := 0.0
	for amp in _amps:
		sum += amp
	_scale = clampf(sum / WAVE_SUM, 0.04, MAX_WAVES)
	swell_now = SWELL_SIZE * smoothstep(0.35, 1.0, storm())
	topples_at = lerpf(0.95, 0.55, storm())
	_turns.resize(waves.size())
	for i in waves.size():
		_amps[i] = _amps[i] / sum * WAVE_SUM
		waves[i][3] = _amps[i]
		_turns[i] = waves[i][2] * time


func wave_scale() -> float:
	if not waves_enabled:
		return 0.0
	# Every buoyancy sample sees the same weather until the clock or seed changes.
	if _scale < 0.0:
		_refresh_waves()
	return _scale


# The great seas: one long wave with a flat trough and a crest that leans ahead. x is its height for a size of 1,
# y how hard it breaks there, 0 to 1. shaders/water.gdshader draws the same.
func swell(at: Vector2) -> Vector2:
	var down: Vector2 = waves[0][0]
	var k := TAU / SWELL_LENGTH
	var phase := k * down.dot(at) - sqrt(9.8 * k) * time
	var crest := roundf(phase / TAU)
	var ahead := phase - crest * TAU
	var along := down.cross(at)
	var stretch := 0.5 + 0.5 * sin(along * 0.031 + crest * 2.4 + time * 0.2) * cos(along * 0.013 - crest * 1.3)
	var lean := ahead + 0.35 * sin(ahead) + 0.4 * sin(ahead) * sin(ahead)
	var breaking := smoothstep(topples_at, topples_at + 0.2, stretch) * smoothstep(-0.2, 0.05, ahead) * (1.0 - smoothstep(0.4, 0.75, ahead))
	return Vector2((0.55 + 0.45 * stretch) * (1.0 + cos(lean)) - 0.75, breaking)


# The speed of the water itself. It only goes anywhere where a great sea breaks.
func current(p: Vector3) -> Vector3:
	if wave_scale() == 0.0 or swell_now == 0.0:
		return Vector3.ZERO
	var at := Vector2(p.x, p.z)
	var speed := swell(at).y * swell_now / SWELL_SIZE * shelter(at) * SURF * sqrt(9.8 * SWELL_LENGTH / TAU)
	return Vector3(waves[0][0].x, 0.0, waves[0][0].y) * speed


func height(x: float, z: float) -> float:
	_one[0] = Vector2(x, z)
	return heights(_one, 0.0)[0]


# At many points at once, none of them further than reach from the first. Hulls ask for hundreds every tick.
func heights(spots: PackedVector2Array, reach: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(spots.size())
	if not waves_enabled:
		return out
	var scale := wave_scale()
	var world := World.instance
	var bed := world.bed_near(spots[0], reach) if world else null
	var open := shelter(spots[0])
	var off := spots[0].distance_to(harbour)
	var mixed := off + reach > HARBOUR.x and off - reach < HARBOUR.y
	for n in spots.size():
		var at := spots[n]
		var sum := 0.0
		for i in _ks.size():
			sum += _amps[i] * sin(_ks[i] * _dirs[i].dot(at) - _turns[i] + _phases[i])
		if mixed:
			open = shelter(at)
		sum *= scale
		if swell_now > 0.0:
			sum += swell_now * open * swell(at).x
		out[n] = open * (bed.shoaling(at) if bed else 1.0) * sum
	return out


func covers(p: Vector3) -> bool:
	return p.y < height(p.x, p.z)


# The island and its dock keep the worst of the waves out.
func shelter(at: Vector2) -> float:
	return lerpf(HARBOUR.z, 1.0, smoothstep(HARBOUR.x, HARBOUR.y, at.distance_to(harbour)))


func run() -> Vector2:
	if _run == Vector2.ZERO:
		_run = Vector2.from_angle(prevailing + deg_to_rad(40.0) * n_dir.get_noise_1d(time))
	return _run


# The share of wind left in the lee of the islands. shaders/sea.gdshaderinc draws the same.
func lee(at: Vector2) -> float:
	var down := run()
	var left := 1.0
	for hill in hills:
		var off := at - Vector2(hill.x, hill.y)
		var along := off.dot(down)
		var radius := hill.z
		if along < -radius:
			continue
		var behind := maxf(along - radius, 0.0)
		var reach := LEE_REACH * hill.w
		if behind > 4.0 * reach:
			continue
		var aside := absf(off.cross(down))
		var width := radius + LEE_SPREAD * maxf(along, 0.0)
		if aside >= 1.1 * width:
			continue
		var front := smoothstep(-radius, 0.3 * radius, along)
		var side := 1.0 - smoothstep(0.6, 1.1, aside / width)
		var tail := exp(-behind / reach)
		left *= 1.0 - LEE_DEPTH * hill.w / (hill.w + 10.0) * front * side * tail
	return left


func wind(p: Vector3) -> Vector3:
	if wind_override != null:
		return wind_override
	var at := Vector2(p.x, p.z)
	# Gusts drift along the fixed prevailing direction; a turning one would race far from the origin.
	var adv := at - Vector2.from_angle(prevailing) * 6.0 * time
	var gust := 1.0 + 0.35 * n_gust.get_noise_3d(adv.x, adv.y, time * 3.0)
	var puff := deg_to_rad(12.0) * n_gust.get_noise_3d(adv.y + 1000.0, adv.x, time * 3.0)
	var dir := run().rotated(puff)
	return Vector3(dir.x, 0.0, dir.y) * base_speed() * gust * lee(at)

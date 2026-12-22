extends Node

# [offset from prevailing (deg), wavelength (m), amplitude (m)]
const WAVE_TABLE := [[0.0, 34.0, 0.30], [25.0, 19.0, 0.16], [-35.0, 11.0, 0.08], [60.0, 7.0, 0.04]]

const WEATHER := 1.5  # how widely the wind varies
const MAX_WAVES := 2.4
const HARBOUR := Vector3(40.0, 130.0, 0.3)  # calm within x m of the dock, open sea beyond y m, waves cut to z

var time := 0.0:
	set(value):
		time = value
		_scale = -1.0
var _scale := -1.0
var wind_override = null  # Vector3 or null
var waves_enabled := true
var harbour := Vector2.INF  # centre of the starting dock, set by World
var prevailing := 0.0  # rad, direction the air moves toward, in the XZ plane
var waves: Array[Array] = []  # [dir: Vector2, k: float, omega: float, amp: float, phase: float]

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


func configure(run_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	prevailing = rng.randf() * TAU
	var noises := [[n_speed, 0.004], [n_dir, 0.003], [n_gust, 0.012]]
	for i in noises.size():
		var noise: FastNoiseLite = noises[i][0]
		noise.seed = run_seed + i
		noise.frequency = noises[i][1]
		noise.fractal_octaves = 2
	_scale = -1.0
	waves.clear()
	for row in WAVE_TABLE:
		var k: float = TAU / row[1]
		waves.append([Vector2.from_angle(prevailing + deg_to_rad(row[0])), k, sqrt(9.8 * k), row[2], rng.randf() * TAU])


# Drifts between light airs and a near gale over a few minutes, mostly force 2 to 6.
func base_speed() -> float:
	return 5.5 * exp(WEATHER * n_speed.get_noise_1d(time))


func wave_scale() -> float:
	if not waves_enabled:
		return 0.0
	# Every buoyancy sample sees the same weather until the clock or seed changes.
	if _scale < 0.0:
		_scale = clampf(pow(base_speed() / 6.0, 1.5), 0.04, MAX_WAVES)
	return _scale


func height(x: float, z: float) -> float:
	if not waves_enabled:
		return 0.0
	var at := Vector2(x, z)
	var sum := 0.0
	for w in waves:
		var dir: Vector2 = w[0]
		sum += w[3] * sin(w[1] * dir.dot(at) - w[2] * time + w[4])
	var world := World.instance
	var shoal := world.shoaling(at) if world else 1.0
	return wave_scale() * shelter(at) * shoal * sum


func covers(p: Vector3) -> bool:
	return p.y < height(p.x, p.z)


# The island and its dock keep the worst of the waves out.
func shelter(at: Vector2) -> float:
	return lerpf(HARBOUR.z, 1.0, smoothstep(HARBOUR.x, HARBOUR.y, at.distance_to(harbour)))


func wind(p: Vector3) -> Vector3:
	if wind_override != null:
		return wind_override
	var d0 := prevailing + deg_to_rad(40.0) * n_dir.get_noise_1d(time)
	# Gusts drift along the fixed prevailing direction; a turning one would race far from the origin.
	var adv := Vector2(p.x, p.z) - Vector2.from_angle(prevailing) * 6.0 * time
	var gust := 1.0 + 0.35 * n_gust.get_noise_3d(adv.x, adv.y, time * 3.0)
	var puff := deg_to_rad(12.0) * n_gust.get_noise_3d(adv.y + 1000.0, adv.x, time * 3.0)
	return Vector3(cos(d0 + puff), 0.0, sin(d0 + puff)) * base_speed() * gust

class_name DayCycle extends Node3D

# Sun, moon, sky and haze, all driven by Sea.time, so every peer sees the same hour.

const DAY := 900.0  # s of play per day
const START_HOUR := 7.5
const TILT := deg_to_rad(25.0)  # the sun passes south of overhead
# Colours keyed by sun height, the sine of its elevation.
const HEIGHTS := [-0.30, -0.12, -0.02, 0.06, 0.18, 0.40]
const HORIZON := [Color(0.020, 0.028, 0.055), Color(0.24, 0.12, 0.26), Color(0.86, 0.32, 0.22), Color(0.98, 0.55, 0.28), Color(0.90, 0.76, 0.60), Color(0.60, 0.68, 0.74)]
const ZENITH := [Color(0.006, 0.010, 0.028), Color(0.06, 0.05, 0.17), Color(0.20, 0.15, 0.36), Color(0.30, 0.28, 0.50), Color(0.32, 0.44, 0.62), Color(0.28, 0.46, 0.68)]
const AMBIENT := [Color(0.035, 0.045, 0.085), Color(0.12, 0.10, 0.20), Color(0.36, 0.25, 0.32), Color(0.50, 0.38, 0.36), Color(0.56, 0.54, 0.54), Color(0.60, 0.65, 0.70)]
const SUNLIGHT := [Color.BLACK, Color.BLACK, Color(0.55, 0.12, 0.05), Color(1.0, 0.45, 0.18), Color(1.0, 0.76, 0.50), Color(1.0, 0.96, 0.88)]

const HAZE := 0.0018  # fog density in air
const DOWNPOUR := 0.0042  # and more of it in heavy rain
const MURK := 0.075  # and under water, where you can see some 25 m
const DEEP := Color(0.10, 0.42, 0.48)  # sea water in full light

static var skylight := Color.WHITE  # ambient light now
static var sunlight := Color.WHITE  # direct light now
static var horizon := Color.WHITE
static var to_sun := Vector3.UP

var env := Environment.new()
var dome := ShaderMaterial.new()
var sun := DirectionalLight3D.new()
var moon := DirectionalLight3D.new()


static func hour() -> float:
	return fposmod(START_HOUR + Sea.time / DAY * 24.0, 24.0)


# Sine of the sun's elevation at an hour of the day.
static func sun_height(at_hour: float) -> float:
	return sin((at_hour - 6.0) / 24.0 * TAU) * cos(TILT)


func _ready() -> void:
	dome.shader = preload("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = dome
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	var node := WorldEnvironment.new()
	node.environment = env
	add_child(node)
	add_child(sun)
	add_child(moon)
	moon.light_color = Color(0.55, 0.65, 0.95)


static func blend(colors: Array, height: float) -> Color:
	for i in range(1, HEIGHTS.size()):
		if height <= HEIGHTS[i]:
			return colors[i - 1].lerp(colors[i], clampf(inverse_lerp(HEIGHTS[i - 1], HEIGHTS[i], height), 0.0, 1.0))
	return colors[-1]


func _process(_delta: float) -> void:
	var now := hour()
	var height := sun_height(now)
	# Turning about the tilted axis carries the sun from +X at dawn to -X at dusk.
	var turn := Basis(Vector3.RIGHT, TILT) * Basis(Vector3.BACK, (now - 6.0) / 24.0 * TAU)
	to_sun = turn * Vector3.RIGHT
	sun.basis = Basis.looking_at(-to_sun, Vector3.BACK)
	moon.basis = Basis.looking_at(to_sun, Vector3.BACK)
	sunlight = blend(SUNLIGHT, height)
	sun.light_color = sunlight
	sun.visible = height > -0.12
	moon.visible = height < 0.0
	moon.light_energy = 0.14 * smoothstep(0.0, -0.2, height)

	# Cloud takes the colour out of everything, and lightning puts light back for a moment.
	var gloom: float = Sea.cloud()
	var dull := blend(AMBIENT, height)
	dull = Color(0.50, 0.54, 0.58) * dull.get_luminance()
	sunlight = sunlight * (1.0 - 0.78 * gloom)
	sun.light_color = sunlight
	moon.light_energy *= 1.0 - 0.8 * gloom
	var bolt := Color(0.55, 0.60, 0.80) * Weather.flash
	horizon = blend(HORIZON, height).lerp(dull, 0.9 * gloom) + bolt * 0.6
	dome.set_shader_parameter("horizon", horizon)
	dome.set_shader_parameter("zenith", blend(ZENITH, height).lerp(dull * 0.7, 0.9 * gloom) + bolt * 0.6)
	dome.set_shader_parameter("sunlight", sun.light_color)
	dome.set_shader_parameter("to_sun", to_sun)
	dome.set_shader_parameter("night", smoothstep(-0.02, -0.25, height))
	skylight = blend(AMBIENT, height).lerp(dull * 1.25, 0.8 * gloom) + bolt
	env.ambient_light_color = skylight
	var camera := get_viewport().get_camera_3d()
	var under: bool = camera != null and Sea.covers(camera.global_position)
	env.fog_density = MURK if under else HAZE + DOWNPOUR * Sea.rain()
	env.fog_light_color = DEEP * skylight if under else horizon
	env.fog_sky_affect = 1.0 if under else 0.0
	env.fog_sun_scatter = 0.0 if under else 0.25

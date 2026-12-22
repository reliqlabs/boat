class_name Flames extends Node3D

# A fire of any size: tongues, a glow, and a column of smoke tall enough to be seen from the horizon.

const SMOKE_LIFE := 60.0  # s
const SMOKE_RISE := 5.0  # m/s, so some 300 m up
const SMOKE_DRIFT := 0.012  # how hard the wind pushes the smoke, 1/s

var tongues := CPUParticles3D.new()
var smoke := CPUParticles3D.new()
var glow := OmniLight3D.new()


func _init(tongue_count: int, puff_count: int, glow_range: float) -> void:
	var paint := Blocks.paint()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.disable_fog = true  # haze would hide a fire at the very distance it should show from
	var ramp := Gradient.new()
	ramp.offsets = [0.0, 0.35, 0.6, 1.0]
	ramp.colors = [Color(1.0, 0.85, 0.35), Color(1.0, 0.40, 0.08), Color(0.25, 0.10, 0.08), Color(0.10, 0.10, 0.10)]
	set_up(tongues, tongue_count, 1.6, 0.16, paint, ramp)
	tongues.spread = 12.0
	tongues.initial_velocity_min = 0.6
	tongues.initial_velocity_max = 1.6

	var soot := Blocks.paint()
	soot.disable_fog = true
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.3, 1.0]
	fade.colors = [Color(0.09, 0.08, 0.08), Color(0.20, 0.19, 0.19), Color(0.42, 0.41, 0.42)]
	set_up(smoke, puff_count, SMOKE_LIFE, 1.0, soot, fade)
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.spread = 5.0
	smoke.initial_velocity_min = SMOKE_RISE * 0.85
	smoke.initial_velocity_max = SMOKE_RISE * 1.1
	smoke.angle_max = 90.0
	var swell := Curve.new()
	swell.max_value = 16.0
	for at: Vector2 in [Vector2(0.0, 0.5), Vector2(0.06, 2.2), Vector2(0.35, 9.0), Vector2(0.8, 15.0), Vector2(1.0, 0.0)]:
		swell.add_point(at)
	smoke.scale_amount_curve = swell

	glow.light_color = Color(1.0, 0.45, 0.12)
	glow.omni_range = glow_range
	glow.position.y = 1.0
	glow.visible = false
	add_child(glow)


func set_up(p: CPUParticles3D, count: int, life: float, block: float, paint: Material, ramp: Gradient) -> void:
	p.mesh = Greybox.box(Vector3.ONE * block)
	p.mesh.material = paint
	p.color_ramp = ramp
	p.amount = count
	p.lifetime = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.direction = Vector3.UP
	p.emitting = false
	add_child(p)


# strength 0 is out and 1 fully ablaze. spread is half the size of what burns, big how large its flames are.
func burn(strength: float, spread: Vector3, big: float) -> void:
	tongues.emitting = strength > 0.0
	smoke.emitting = strength > 0.0
	glow.visible = strength > 0.0
	# Smoke already in the air drifts on after the fire is out.
	var wind: Vector3 = Sea.wind(global_position)
	smoke.gravity = wind * SMOKE_DRIFT
	if strength == 0.0:
		return
	tongues.gravity = Vector3(0, 1.5, 0) + wind * 0.4
	for p: CPUParticles3D in [tongues, smoke]:
		p.emission_box_extents = spread * lerpf(0.1, 1.0, strength)
	tongues.scale_amount_min = 0.5 + strength * big
	tongues.scale_amount_max = 1.0 + strength * big * 2.0
	smoke.scale_amount_min = lerpf(0.4, 0.8, strength) * sqrt(big)
	smoke.scale_amount_max = lerpf(0.6, 1.2, strength) * sqrt(big)
	glow.light_energy = (1.0 + 5.0 * strength) * (0.85 + 0.15 * sin(Sea.time * 23.0) * sin(Sea.time * 9.0))

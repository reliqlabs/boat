class_name Flames extends Node3D

# A fire of any size: tongues, a glow, and a column of smoke tall enough to be seen from the horizon.

const SMOKE_LIFE := 60.0  # s
const SMOKE_RISE := 5.0  # m/s, so some 300 m up
const SMOKE_DRIFT := 0.012  # how hard the wind pushes the smoke, 1/s

var tongues := CPUParticles3D.new()
var smoke := CPUParticles3D.new()
var glow := OmniLight3D.new()
var paint: StandardMaterial3D
var soot: StandardMaterial3D


func _init(tongue_count: int, puff_count: int, glow_range: float) -> void:
	paint = Blocks.paint()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ramp := Gradient.new()
	ramp.offsets = [0.0, 0.35, 0.6, 1.0]
	ramp.colors = [Color(1.0, 0.85, 0.35), Color(1.0, 0.40, 0.08), Color(0.32, 0.13, 0.09), Color(0.20, 0.18, 0.17)]
	set_up(tongues, tongue_count, 1.6, 0.16, paint, ramp)
	tongues.spread = 12.0
	tongues.initial_velocity_min = 0.6
	tongues.initial_velocity_max = 1.6

	soot = Blocks.paint()
	soot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	soot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Black at the fire, grey, then white as it thins, and gone as haze.
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.035, 0.09, 0.18, 0.34, 0.6, 1.0]
	fade.colors = [Color(0.08, 0.07, 0.07), Color(0.20, 0.19, 0.19), Color(0.36, 0.35, 0.35), Color(0.55, 0.54, 0.54, 0.95), Color(0.78, 0.77, 0.78, 0.75), Color(0.92, 0.92, 0.94, 0.38), Color(0.97, 0.97, 1.0, 0.0)]
	set_up(smoke, puff_count, SMOKE_LIFE, 1.0, soot, fade)
	smoke.mesh = puff()
	smoke.mesh.surface_set_material(0, soot)
	smoke.draw_order = CPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.spread = 5.0
	smoke.initial_velocity_min = SMOKE_RISE * 0.85
	smoke.initial_velocity_max = SMOKE_RISE * 1.1
	smoke.angle_max = 90.0
	var swell := Curve.new()
	swell.max_value = 18.0
	for at: Vector2 in [Vector2(0.0, 0.5), Vector2(0.06, 2.2), Vector2(0.35, 9.0), Vector2(0.75, 15.0), Vector2(1.0, 18.0)]:
		swell.add_point(at)
	smoke.scale_amount_curve = swell

	glow.light_color = Color(1.0, 0.45, 0.12)
	glow.omni_range = glow_range
	glow.position.y = 1.0
	glow.visible = false
	add_child(glow)


# A block with its own soft shading: smoke is lit from all sides, so it takes its colour from the sky and the
# sun as a whole and only this keeps its shape.
func puff() -> ArrayMesh:
	var b := Blocks.new()
	b.add(Vector3.ONE, Transform3D.IDENTITY, Color.WHITE)
	var data := b.st.commit_to_arrays()
	for i in data[Mesh.ARRAY_COLOR].size():
		var up: float = data[Mesh.ARRAY_NORMAL][i].y
		var side: float = data[Mesh.ARRAY_NORMAL][i].x
		data[Mesh.ARRAY_COLOR][i] = Color.WHITE * (0.82 + 0.16 * up + 0.05 * side)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh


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
	# Haze would hide a fire at the very distance it should show from, but the murk under water may.
	var camera := get_viewport().get_camera_3d()
	paint.disable_fog = not camera or not Sea.covers(camera.global_position)
	soot.disable_fog = paint.disable_fog
	var light := DayCycle.skylight * 0.75 + DayCycle.sunlight * 0.45
	soot.albedo_color = Color(minf(light.r, 1.0), minf(light.g, 1.0), minf(light.b, 1.0))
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

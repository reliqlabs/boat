class_name Water extends MeshInstance3D

const COLOR := Color(0.05, 0.16, 0.20)
const NEAR := 256.0
const FAR := 8000.0

var shader := ShaderMaterial.new()


func _ready() -> void:
	shader.shader = preload("res://shaders/water.gdshader")
	shader.set_shader_parameter("albedo", COLOR)
	shader.set_shader_parameter("profile", PackedVector2Array(Deck.PROFILE))
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * NEAR
	plane.subdivide_width = 256
	plane.subdivide_depth = 256
	mesh = plane
	material_override = shader
	# Flat sea for the distance, with a hole for the detailed patch so it never shows in the troughs.
	var hole := NEAR - 4.0
	var depth := (FAR - hole) / 2.0
	for i in 4:
		var strip := PlaneMesh.new()
		strip.size = Vector2(depth, FAR) if i < 2 else Vector2(hole, depth)
		var out: Vector3 = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD][i]
		var node := Greybox.add(self, strip, COLOR, out * (hole + depth) / 2.0 + Vector3.DOWN * 0.4)
		node.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		node.material_override.roughness = 0.3


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or Sea.waves.is_empty():
		return
	global_position = Vector3(snappedf(camera.global_position.x, 1.0), 0.0, snappedf(camera.global_position.z, 1.0))
	var a: Array[Vector4] = []
	var b: Array[Vector4] = []
	for w in Sea.waves:
		a.append(Vector4(w[0].x, w[0].y, w[1], w[3]))
		b.append(Vector4(w[2], w[4], 0.0, 0.0))
	shader.set_shader_parameter("wave_a", a)
	shader.set_shader_parameter("wave_b", b)
	shader.set_shader_parameter("sea_time", Sea.time)
	shader.set_shader_parameter("wave_scale", Sea.wave_scale())
	var inverses := []
	var hulls: Array[Vector4] = []
	for boat in Boat.fleet:
		inverses.append(Projection(boat.global_transform.affine_inverse()))
		hulls.append(Vector4(boat.deck.half_length, boat.deck.half_width, boat.deck.gunwale_y, 0.0))
	shader.set_shader_parameter("boat_count", hulls.size())
	shader.set_shader_parameter("boat_inverse", inverses)
	shader.set_shader_parameter("hull", hulls)

class_name ThrowArc extends MultiMeshInstance3D

# Blocks along the way a throw would go, and a bigger one where it comes down.

const MOST := 80


func _init() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	var paint := Greybox.material(Color(1.0, 0.95, 0.8))
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material_override = paint
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = Greybox.box(Vector3.ONE)
	multimesh.instance_count = MOST


# Blocks grow with their distance from the eye, so they all look the same size.
func trace(path: PackedVector3Array, eye: Vector3) -> void:
	var shown := path.slice(2)
	var count := mini(shown.size(), MOST)
	multimesh.visible_instance_count = count
	for i in count:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * clampf(eye.distance_to(shown[i]) * 0.012, 0.012, 0.15)), shown[i]))
	if count > 0:
		multimesh.set_instance_transform(count - 1, Transform3D(Basis.from_scale(Vector3(0.35, 0.04, 0.35)), path[-1] + Vector3.UP * 0.03))

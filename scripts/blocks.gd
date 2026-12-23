class_name Blocks extends RefCounted

# Builds one mesh from many rectangular blocks, set down a little carelessly.

var st := SurfaceTool.new()
var rng := RandomNumberGenerator.new()
# Extra data stamped on every block added from now on; plants use it to move.
var uv := Vector2.ZERO
var uv2 := Vector2.ZERO
var burns := false  # stamps each block with its centre instead, for burning.gdshader


func _init(from_seed := 1, can_burn := false) -> void:
	rng.seed = from_seed
	burns = can_burn
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func add(size: Vector3, at: Transform3D, color: Color) -> void:
	if burns:
		uv = Vector2(at.origin.x, at.origin.y)
		uv2 = Vector2(at.origin.z, 0.0)
	for axis in 3:
		for side in [-1.0, 1.0]:
			var out := Vector3.ZERO
			out[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = side
			st.set_normal((at.basis * out).normalized())
			st.set_color(color)
			st.set_uv(uv)
			st.set_uv2(uv2)
			for c: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
				st.add_vertex(at * ((out + u * c.x + v * c.y) * size / 2.0))


# slop 1 is a careless carpenter; 0 is a good one.
func lay(size: Vector3, at: Vector3, color: Color, facing := Basis.IDENTITY, slop := 1.0) -> void:
	var skew := Basis.from_euler(Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.022 * slop)
	var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.012 * slop
	add(size, Transform3D(facing * skew, at + off), shade(color))


func shade(color: Color) -> Color:
	var tone := rng.randf_range(-0.16, 0.16)
	return color.lightened(tone) if tone > 0.0 else color.darkened(-tone)


func pick(colors: Array) -> Color:
	return colors[rng.randi_range(0, colors.size() - 1)]


static func paint() -> StandardMaterial3D:
	var m := Greybox.material(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	return m


func build(parent: Node, at := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	if burns:
		node.material_override = ShaderMaterial.new()
		node.material_override.shader = preload("res://shaders/burning.gdshader")
	else:
		node.material_override = paint()
	node.position = at
	parent.add_child(node)
	return node

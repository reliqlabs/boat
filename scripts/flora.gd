class_name Flora

# Trees and grass whose movement shows how hard it blows (shaders/plant.gdshader).

const TREE_HEIGHT := 5.0
const GRASS_HEIGHT := 0.55
const TREES := 90  # tries per island
const TUFTS := 2600
const BARK := Color(0.33, 0.24, 0.16)

static var _tree: ArrayMesh
static var _tuft: ArrayMesh


static func plant(world: World, isl: Dictionary, plant_seed: int) -> void:
	if not _tree:
		_tree = build_tree()
		_tuft = build_tuft()
	var rng := RandomNumberGenerator.new()
	rng.seed = plant_seed
	scatter(world, isl, rng, _tree, TREES, 2.2, 0.75, 900.0)
	scatter(world, isl, rng, _tuft, TUFTS, 1.6, 0.6, 260.0)


# Puts copies wherever the ground lies between low metres and high times the island's height.
static func scatter(world: World, isl: Dictionary, rng: RandomNumberGenerator, mesh: Mesh, tries: int, low: float, high: float, seen_from: float) -> void:
	var spots: Array[Transform3D] = []
	for i in tries:
		var at: Vector2 = isl.pos + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * isl.r * 1.1
		var size := rng.randf_range(0.65, 1.35)
		var turn := rng.randf() * TAU
		var ground := world.ground_height(at.x, at.y)
		if ground > low and ground < high * isl.h:
			spots.append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(at.x, ground - 0.05, at.y)))
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = spots.size()
	for i in spots.size():
		multi.set_instance_transform(i, spots[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.visibility_range_end = seen_from + isl.r
	world.add_child(node)


static func material(grass: bool, height: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/plant.gdshader")
	m.set_shader_parameter("grass", grass)
	m.set_shader_parameter("height", height)
	return m


static func corner(st: SurfaceTool, at: Vector3, normal: Vector3, color: Color, height: float, leaf: float) -> void:
	st.set_normal(normal)
	st.set_uv(Vector2(leaf, 0.0))
	st.set_color(Color(color, clampf(at.y / height, 0.0, 1.0)))
	st.add_vertex(at)


static func add_part(st: SurfaceTool, mesh: PrimitiveMesh, offset: Vector3, color: Color, leaf: float) -> void:
	var arrays := mesh.get_mesh_arrays()
	for i in arrays[Mesh.ARRAY_INDEX]:
		corner(st, arrays[Mesh.ARRAY_VERTEX][i] + offset, arrays[Mesh.ARRAY_NORMAL][i], color, TREE_HEIGHT, leaf)


static func build_tree() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk := Greybox.cylinder(0.13, 3.2)
	trunk.top_radius = 0.07
	add_part(st, trunk, Vector3(0, 1.6, 0), BARK, 0.0)
	for blob: Array in [[Vector3(0, 3.4, 0), 1.15], [Vector3(0.85, 2.9, 0.3), 0.8], [Vector3(-0.75, 3.0, -0.4), 0.85], [Vector3(0.1, 4.2, -0.15), 0.75], [Vector3(-0.1, 2.9, 0.85), 0.7]]:
		var green := Color(0.22, 0.38, 0.18).lerp(Color(0.36, 0.48, 0.20), rng.randf())
		add_part(st, Greybox.sphere(blob[1] * 0.9), blob[0], green, 0.6)
		# Loose leaves around each clump, the first thing to stir.
		for i in 26:
			var out := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var at: Vector3 = blob[0] + out * blob[1] * rng.randf_range(0.85, 1.12)
			var side := out.cross(Vector3.UP).normalized() * 0.16
			var tip := (out + Vector3.UP * 0.4).normalized() * 0.34
			for p: Vector3 in [at - side, at + side, at + tip]:
				corner(st, p, out, green.lightened(rng.randf() * 0.2), TREE_HEIGHT, 1.0)
	var mesh := st.commit()
	mesh.surface_set_material(0, material(false, TREE_HEIGHT))
	return mesh


static func build_tuft() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 14:
		var root := Vector3(rng.randf_range(-0.45, 0.45), 0.0, rng.randf_range(-0.45, 0.45))
		var side := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * 0.035
		var tall := GRASS_HEIGHT * rng.randf_range(0.6, 1.0)
		var green := Color(0.34, 0.46, 0.20).lerp(Color(0.62, 0.60, 0.32), rng.randf())
		# Two pieces per blade, so it can curve.
		var mid := root + Vector3.UP * tall * 0.55
		var tip := root + Vector3.UP * tall
		for p: Vector3 in [root - side, root + side, mid - side * 0.7, root + side, mid + side * 0.7, mid - side * 0.7, mid - side * 0.7, mid + side * 0.7, tip]:
			corner(st, p, Vector3.UP, green, GRASS_HEIGHT, 0.0)
	var mesh := st.commit()
	mesh.surface_set_material(0, material(true, GRASS_HEIGHT))
	return mesh

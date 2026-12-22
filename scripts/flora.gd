class_name Flora

# Trees and grass whose movement shows how hard it blows (shaders/plant.gdshader).

const TREE_HEIGHT := 5.0
const GRASS_HEIGHT := 0.55
const TREES := 90  # tries per island
const TUFTS := 2200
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


static func build_tree() -> ArrayMesh:
	var b := Blocks.new(1)
	# A brick has no joints to bend at, so stack two.
	for part: Array in [[0.0, 1.7, 0.26], [1.6, 3.2, 0.19]]:
		trunk(b, part[0], part[1], part[2])
	for clump: Array in [[Vector3(0, 3.5, 0), 1.25], [Vector3(0.85, 2.95, 0.3), 0.85], [Vector3(-0.8, 3.05, -0.4), 0.9], [Vector3(0.1, 4.35, -0.15), 0.8], [Vector3(-0.1, 2.95, 0.9), 0.75]]:
		var green := Color(0.20, 0.36, 0.16).lerp(Color(0.36, 0.48, 0.20), b.rng.randf())
		leaf_block(b, clump[0], Vector3(1.25, 0.95, 1.25) * clump[1], green, 0.25)
		# Loose leaves around each clump, the first thing to stir.
		for i in 16:
			var out := Vector3(b.rng.randfn(), b.rng.randfn(), b.rng.randfn()).normalized()
			leaf_block(b, clump[0] + out * clump[1] * b.rng.randf_range(0.7, 1.0), Vector3(0.34, 0.24, 0.30) * b.rng.randf_range(0.6, 1.3), green, 1.0)
	return finish(b, false, TREE_HEIGHT)


static func trunk(b: Blocks, from: float, to: float, thick: float) -> void:
	b.uv = Vector2.ZERO
	var half := Vector3(thick, 0.0, thick) / 2.0
	var tall := to - from
	b.add(Vector3(half.x * 2.0, tall, half.z * 2.0), Transform3D(Basis(Vector3.UP, from), Vector3(0, from + tall / 2.0, 0)), b.shade(BARK))


static func leaf_block(b: Blocks, at: Vector3, size: Vector3, color: Color, rustle: float) -> void:
	b.uv = Vector2(rustle, at.y / TREE_HEIGHT)
	b.uv2 = Vector2(at.x, at.z)
	b.lay(size, at, color, Basis(Vector3.UP, b.rng.randf() * TAU), 3.0)


static func build_tuft() -> ArrayMesh:
	var b := Blocks.new(2)
	for i in 9:
		var tall := GRASS_HEIGHT * b.rng.randf_range(0.55, 1.0)
		var at := Vector3(b.rng.randf_range(-0.45, 0.45), tall / 2.0, b.rng.randf_range(-0.45, 0.45))
		b.add(Vector3(0.07, tall, 0.05), Transform3D(Basis(Vector3.UP, b.rng.randf() * TAU), at), b.shade(Color(0.34, 0.46, 0.20).lerp(Color(0.62, 0.60, 0.32), b.rng.randf())))
	return finish(b, true, GRASS_HEIGHT)


static func finish(b: Blocks, grass: bool, height: float) -> ArrayMesh:
	var mesh := b.st.commit()
	mesh.surface_set_material(0, material(grass, height))
	return mesh

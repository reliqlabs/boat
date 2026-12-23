class_name Flora

# Trees and grass whose movement shows how hard it blows (shaders/plant.gdshader), and what grows on the
# sea bed around the islands.

const TREE_HEIGHT := 5.0
const GRASS_HEIGHT := 0.55
const TREES := 90  # tries per island
const TUFTS := 2200
const KELP_HEIGHT := 3.2
const KELP := 420
const CORALS := 260
const SEAGRASS := 900
const CORAL_COLORS := [Color(0.85, 0.40, 0.36), Color(0.90, 0.58, 0.30), Color(0.62, 0.36, 0.62), Color(0.85, 0.75, 0.45), Color(0.80, 0.45, 0.60)]
const BARK := Color(0.33, 0.24, 0.16)

static var _tree: ArrayMesh
static var _tuft: ArrayMesh
static var _kelp: ArrayMesh
static var _coral: ArrayMesh
static var _seagrass: ArrayMesh


static func plant(world: World, isl: Dictionary, plant_seed: int) -> void:
	if not _tree:
		_tree = build_tree()
		_tuft = build_tuft(false)
		_kelp = build_kelp()
		_coral = build_coral()
		_seagrass = build_tuft(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = plant_seed
	isl.trees = scatter(world, isl, rng, _tree, TREES, Vector2(0.0, 1.1), 2.2, 0.75 * isl.h, 900.0)
	scatter(world, isl, rng, _tuft, TUFTS, Vector2(0.0, 1.1), 1.6, 0.6 * isl.h, 260.0)
	scatter(world, isl, rng, _kelp, KELP, Vector2(0.9, 1.6), -8.0, -1.8, 90.0, KELP_HEIGHT)
	scatter(world, isl, rng, _coral, CORALS, Vector2(0.85, 1.5), -8.0, -1.2, 90.0)
	scatter(world, isl, rng, _seagrass, SEAGRASS, Vector2(0.85, 1.5), -8.0, -1.0, 90.0)


# Puts copies wherever the ground lies between low and high, in a ring given in island radii. Anything
# with a reach is kept short enough to stay under water.
static func scatter(world: World, isl: Dictionary, rng: RandomNumberGenerator, mesh: Mesh, tries: int, ring: Vector2, low: float, high: float, seen_from: float, reach := 0.0) -> MultiMesh:
	var pos: Vector2 = isl.pos
	var r: float = isl.r
	var cell: float = isl.cell
	var across: int = isl.across
	var grid: PackedFloat32Array = isl.grid
	var tops: PackedFloat32Array = isl.tops
	var list := PackedFloat32Array()
	list.resize(tries * World.COPY)
	var count := 0
	for i in tries:
		var at := pos + Vector2.from_angle(rng.randf() * TAU) * sqrt(lerpf(ring.x * ring.x, ring.y * ring.y, rng.randf())) * r
		var size := rng.randf_range(0.65, 1.35)
		var turn := rng.randf() * TAU
		var ground := World.land_height(pos, cell, across, grid, tops, at.x, at.y)
		if reach > 0.0:
			size = minf(size, (-ground - 0.6) / reach)
		# Nothing grows up through a pier.
		if ground > low and ground < high and (ground > World.PIER_TOP or not World.on_pier(isl, at)):
			World.put_copy(list, count, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(at.x, ground - 0.05, at.y)), Color.WHITE)
			count += 1
	list.resize(count * World.COPY)
	var node := world.add_copies(mesh, list)
	node.visibility_range_end = seen_from + r
	return node.multimesh


static func material(grass: bool, height: float, submerged := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/plant.gdshader")
	m.set_shader_parameter("grass", grass)
	m.set_shader_parameter("submerged", submerged)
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


# Long strands of joined blocks with a blade at every joint.
static func build_kelp() -> ArrayMesh:
	var b := Blocks.new(3)
	for strand in 3:
		var foot := Vector2(b.rng.randf_range(-0.35, 0.35), b.rng.randf_range(-0.35, 0.35))
		var joints := b.rng.randi_range(7, 10)
		for j in joints:
			var y := (j + 0.5) * KELP_HEIGHT / 10.0
			b.uv = Vector2(1.0, y / KELP_HEIGHT)
			b.uv2 = foot
			var green := Color(0.30, 0.38, 0.14).lerp(Color(0.50, 0.48, 0.18), b.rng.randf())
			b.lay(Vector3(0.06, 0.37, 0.05), Vector3(foot.x, y, foot.y), green)
			var facing := Basis(Vector3.UP, j * 2.4 + strand)
			b.lay(Vector3(0.42, 0.13, 0.025), Vector3(foot.x, y, foot.y) + facing * Vector3(0.22, 0.05, 0), green.lightened(0.1), facing * Basis(Vector3.BACK, 0.35), 3.0)
	return finish(b, false, KELP_HEIGHT, true)


static func build_coral() -> ArrayMesh:
	var b := Blocks.new(4)
	for i in 11:
		var tall := b.rng.randf_range(0.2, 0.85)
		var at := Vector3(b.rng.randf_range(-0.6, 0.6), tall / 2.0, b.rng.randf_range(-0.6, 0.6))
		b.lay(Vector3(b.rng.randf_range(0.12, 0.4), tall, b.rng.randf_range(0.12, 0.35)), at, b.pick(CORAL_COLORS), Basis(Vector3.UP, b.rng.randf() * TAU), 5.0)
	var mesh := b.st.commit()
	mesh.surface_set_material(0, Blocks.paint())
	return mesh


static func build_tuft(submerged: bool) -> ArrayMesh:
	var b := Blocks.new(2)
	for i in 9:
		var tall := GRASS_HEIGHT * b.rng.randf_range(0.55, 1.0)
		var at := Vector3(b.rng.randf_range(-0.45, 0.45), tall / 2.0, b.rng.randf_range(-0.45, 0.45))
		b.add(Vector3(0.07, tall, 0.05), Transform3D(Basis(Vector3.UP, b.rng.randf() * TAU), at), b.shade(Color(0.34, 0.46, 0.20).lerp(Color(0.62, 0.60, 0.32), b.rng.randf())))
	return finish(b, true, GRASS_HEIGHT, submerged)


static func finish(b: Blocks, grass: bool, height: float, submerged := false) -> ArrayMesh:
	var mesh := b.st.commit()
	mesh.surface_set_material(0, material(grass, height, submerged))
	return mesh

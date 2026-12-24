class_name Water extends Node3D

# Square patches of blocks around the camera, each twice as coarse and twice as wide as the one inside it.

const COLOR := Color(0.05, 0.16, 0.20)
const CELLS := 64
const FINEST := 0.5  # m
const LEVELS := 9
const FOAM_LEVELS := 6
const GUST_SIZE := 64
const GUST_STEP := 8.0  # m per texel
const DEEP := 3.0
const OVERLAP := 1.08  # block width against spacing, or the sea bed shows through the seams

static var paints: Array[ShaderMaterial] = []  # everything drawn with sea.gdshaderinc

var patches: Array[Dictionary] = []  # {block, nodes, paints}
var shore: Dictionary
var gust_noise: FastNoiseLite
var gust_seed := 0
var gust_time := 0.0
var gust_centre := Vector2.ZERO
var gust_map: ImageTexture
var gust_area := Vector4.ZERO


func _ready() -> void:
	paints.clear()
	for level in LEVELS:
		var block := FINEST * pow(2.0, level)
		var patch := {block = block, nodes = [], paints = []}
		add_layer(patch, level, Vector3(block * OVERLAP, DEEP, block * OVERLAP), -DEEP / 2.0, 1, false)
		if level < FOAM_LEVELS:
			var cap := maxf(block * 0.5, 0.4)
			add_layer(patch, level, Vector3(cap, cap * 0.4 + 0.04, cap * 0.85), 0.0, 2, true)
		patches.append(patch)


# A paint that needs to know the sea. It hears about it every frame from now on.
static func join(paint: ShaderMaterial) -> void:
	paint.set_shader_parameter("profile", PackedVector2Array(Deck.PROFILE))
	paints.append(paint)


# A box whose faces share their eight corners, a third of the usual work for the vertex shader. Nobody sees the
# bottom of the sea's own blocks.
static func crate(size: Vector3, bottom: bool) -> ArrayMesh:
	var box := Greybox.box(size).get_mesh_arrays()
	var spots: PackedVector3Array = box[Mesh.ARRAY_VERTEX]
	var corners := PackedVector3Array()
	var faces := PackedInt32Array()
	var out: PackedVector3Array = box[Mesh.ARRAY_NORMAL]
	for i: int in box[Mesh.ARRAY_INDEX]:
		if out[i].y < -0.5 and not bottom:
			continue
		if not corners.has(spots[i]):
			corners.append(spots[i])
		faces.append(corners.find(spots[i]))
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = corners
	data[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh


func add_layer(patch: Dictionary, level: int, size: Vector3, y: float, copies: int, foam: bool) -> void:
	var spots := PackedVector3Array()
	for i in CELLS:
		for j in CELLS:
			# The finer patch always covers the middle, wherever it has snapped to.
			if level > 0 and maxi(absi(2 * i + 1 - CELLS), absi(2 * j + 1 - CELLS)) < CELLS / 2 - 3:
				continue
			for c in copies:
				spots.append(Vector3(i + 0.5 - CELLS / 2.0, 0.0, j + 0.5 - CELLS / 2.0) * patch.block)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = crate(size, foam)
	multi.instance_count = spots.size()
	for i in spots.size():
		multi.set_instance_transform(i, Transform3D(Basis.IDENTITY, spots[i]))
	var reach: float = CELLS * patch.block
	multi.custom_aabb = AABB(Vector3(-reach / 2.0, -10, -reach / 2.0), Vector3(reach, 20, reach))
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://shaders/water.gdshader")
	paint.set_shader_parameter("foam", foam)
	paint.set_shader_parameter("block", patch.block)
	paint.set_shader_parameter("albedo", COLOR)
	join(paint)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = paint
	node.position.y = y
	add_child(node)
	patch.nodes.append(node)
	patch.paints.append(paint)


func update_shore(eye: Vector2) -> void:
	if World.instance:
		for isl: Dictionary in World.instance.islands:
			if eye.distance_squared_to(isl.pos) < World.SPACING * World.SPACING * 0.25:
				if not is_same(isl, shore):
					set_shore(isl)
				return
	if not shore.is_empty():
		set_shore({})


func set_shore(isl: Dictionary) -> void:
	shore = isl
	var bed: ImageTexture
	var coast := Vector4.ZERO
	if not shore.is_empty():
		# The top rows hold the smooth sea bed. The rest give the actual sand under each tile.
		var n: int = shore.across
		var grid := Image.create_from_data(World.GRID, World.GRID, false, Image.FORMAT_RF, shore.grid.to_byte_array())
		var sand := Image.create_from_data(n, n, false, Image.FORMAT_RF, shore.tops.to_byte_array())
		var image := Image.create_empty(n, n + World.GRID, false, Image.FORMAT_RF)
		image.blit_rect(grid, Rect2i(0, 0, World.GRID, World.GRID), Vector2i.ZERO)
		image.blit_rect(sand, Rect2i(0, 0, n, n), Vector2i(0, World.GRID))
		bed = ImageTexture.create_from_image(image)
		coast = Vector4(shore.pos.x, shore.pos.y, shore.cell, World.BLOCK)
	for paint in paints:
		paint.set_shader_parameter("bed", bed)
		paint.set_shader_parameter("coast", coast)


func update_gusts(eye: Vector2, run: Vector2) -> void:
	var drift := run * 6.0 * Sea.time
	var adv := eye - drift
	if not gust_noise or gust_seed != Sea.run_seed:
		gust_seed = Sea.run_seed
		gust_noise = Sea.n_gust.duplicate()
		gust_noise.frequency *= GUST_STEP
	elif absf(Sea.time - gust_time) < 0.25 and adv.distance_squared_to(gust_centre) <= 40.0 * 40.0:
		return
	gust_time = Sea.time
	# Keep the samples on the same grid in the moving air as the camera travels.
	gust_centre = adv.snappedf(GUST_STEP)
	var corner := gust_centre - Vector2.ONE * ((GUST_SIZE - 1) * GUST_STEP * 0.5)
	gust_noise.offset = Vector3(corner.x, corner.y, gust_time * 3.0) / GUST_STEP
	var image := gust_noise.get_image(GUST_SIZE, GUST_SIZE, false, true, false)
	if gust_map:
		gust_map.update(image)
	else:
		gust_map = ImageTexture.create_from_image(image)
	var start := corner + drift
	gust_area = Vector4(start.x, start.y, GUST_SIZE * GUST_STEP, gust_time)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or Sea.waves.is_empty():
		return
	var eye := camera.global_position
	var at_sea := Vector2(eye.x, eye.z)
	update_shore(at_sea)
	var scale_now: float = Sea.wave_scale()
	var run: Vector2 = Sea.waves[0][0]
	update_gusts(at_sea, run)
	var a: Array[Vector4] = []
	var b: Array[Vector4] = []
	for w in Sea.waves:
		a.append(Vector4(w[0].x, w[0].y, w[1], w[3]))
		b.append(Vector4(w[2], w[4], 0.0, 0.0))
	var inverses := []
	var hulls: Array[Vector4] = []
	var dry := 0
	for boat in Boat.fleet:
		if boat.sunk:
			continue
		# Rolled this far, or full, the sea is inside the hull too.
		var wet := boat.global_basis.y.y < 0.35 or boat.bilge > 0.8 * boat.hydro.max_bilge
		var n := hulls.size() if wet else dry
		dry += int(not wet)
		inverses.insert(n, Projection(boat.global_transform.affine_inverse()))
		hulls.insert(n, Vector4(boat.deck.half_length, boat.deck.half_width, boat.deck.gunwale_y, boat.deck.keel_y))
	var under: bool = Sea.covers(eye)
	var breeze: float = Sea.base_speed()
	var lee_run: Vector2 = Sea.run()
	var rain: float = Sea.rain()
	var k := TAU / Sea.SWELL_LENGTH
	for paint in paints:
		paint.set_shader_parameter("under", under)
		paint.set_shader_parameter("skylight", DayCycle.skylight)
		paint.set_shader_parameter("wave_a", a)
		paint.set_shader_parameter("wave_b", b)
		paint.set_shader_parameter("wave_scale", scale_now)
		paint.set_shader_parameter("breeze", breeze)
		paint.set_shader_parameter("gust_map", gust_map)
		paint.set_shader_parameter("gust_area", gust_area)
		paint.set_shader_parameter("hill_count", Sea.hills.size())
		paint.set_shader_parameter("hills", Sea.hills)
		paint.set_shader_parameter("lee_run", lee_run)
		paint.set_shader_parameter("rain", rain)
		paint.set_shader_parameter("swell_run", Vector4(run.x, run.y, k, Sea.swell_now))
		paint.set_shader_parameter("swell_beat", Vector2(sqrt(9.8 * k), Sea.topples_at))
		paint.set_shader_parameter("harbour", Sea.harbour)
		paint.set_shader_parameter("shelter", Sea.HARBOUR)
		paint.set_shader_parameter("boat_count", dry)
		paint.set_shader_parameter("hull_count", hulls.size())
		paint.set_shader_parameter("boat_inverse", inverses)
		paint.set_shader_parameter("hull", hulls)
	var finer := Vector4.ZERO
	for patch in patches:
		# Snapping to the next patch's blocks makes the edges meet exactly.
		var step: float = patch.block * 2.0
		var at := Vector2(snappedf(eye.x, step), snappedf(eye.z, step))
		for node: Node3D in patch.nodes:
			node.position.x = at.x
			node.position.z = at.y
		for paint: ShaderMaterial in patch.paints:
			paint.set_shader_parameter("finer", finer)
		finer = Vector4(at.x, at.y, CELLS * patch.block / 2.0, 0.0)

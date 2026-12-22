class_name World extends Node3D

const MAX_ISLANDS := 12
const EXTENT := 2000.0
const SPACING := 600.0
const NO_GROUND := -100.0
const GRID := 41
const PIER_WIDTH := 3.0
const PIER_REACH := 16.0  # m beyond the shoreline
const DOCK_REACH := 35.0  # the starting dock is longer, for the fleet
const PIER_TOP := 1.0
const PIER_BOTTOM := -3.0
const BLOCK := 2.0  # m, of land
const STEP := 0.25  # m, blocks stand at multiples of this
const LAND_REACH := 1.35  # radii out to which the land is blocks; beyond, only the sea bed is left
const SAND := Color(0.76, 0.68, 0.47)
const GRASS := Color(0.31, 0.43, 0.24)
const ROCK := Color(0.42, 0.41, 0.39)
const TIMBER := [Color(0.42, 0.31, 0.21), Color(0.47, 0.36, 0.25), Color(0.38, 0.28, 0.19), Color(0.50, 0.42, 0.32)]

static var instance: World

# Sorted by distance from the origin; the first has the starting dock. Keys: pos (x, z), r, h, noise,
# out (pier direction), shore (radius there), pier_start, pier_end, cell and grid (the coarse sea bed),
# across and tops (the land blocks).
var islands := []


func _enter_tree() -> void:
	instance = self


func generate(run_seed: int) -> void:
	for c in get_children():
		c.free()
	islands.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	var centres := place_centres(rng)
	for i in centres.size():
		var noise := FastNoiseLite.new()
		noise.seed = run_seed + 10 + i
		noise.frequency = 0.02
		var isl := {pos = centres[i], r = rng.randf_range(40, 90), h = rng.randf_range(8, 30), noise = noise}
		var phi := rng.randf() * TAU
		if i == 0:
			# The dock lies in the lee of its island, so the wind helps boats leave it.
			phi = Sea.prevailing + rng.randf_range(-0.6, 0.6)
		var shore := shore_radius(isl, phi)
		isl.shore = shore
		isl.out = Vector2.from_angle(phi)
		isl.pier_start = isl.pos + isl.out * 0.85 * shore
		isl.pier_end = isl.pos + isl.out * (shore + (DOCK_REACH if i == 0 else PIER_REACH))
		islands.append(isl)
		if i == 0:
			Sea.harbour = isl.pos + isl.out * (shore + DOCK_REACH / 2.0)
		build_land(isl)
		build_pier(isl)
		Flora.plant(self, isl, run_seed + 100 + i)


func place_centres(rng: RandomNumberGenerator) -> Array[Vector2]:
	var centres: Array[Vector2] = []
	for attempt in 2000:
		if centres.size() == MAX_ISLANDS:
			break
		var c := Vector2(rng.randf_range(-EXTENT, EXTENT), rng.randf_range(-EXTENT, EXTENT))
		if centres.all(func(o: Vector2) -> bool: return o.distance_to(c) >= SPACING):
			centres.append(c)
	centres.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() < b.length_squared())
	return centres


func shore_radius(isl: Dictionary, ang: float) -> float:
	return isl.r * (1.0 + 0.25 * isl.noise.get_noise_2d(cos(ang) * 60.0, sin(ang) * 60.0))


func raw_height(isl: Dictionary, x: float, z: float) -> float:
	var d := Vector2(x, z) - (isl.pos as Vector2)
	var t := d.length() / shore_radius(isl, d.angle())
	if t < 1.0:
		return isl.h * (1.0 - t * t) * (0.7 + 0.3 * isl.noise.get_noise_2d(x, z))
	return -8.0 * smoothstep(1.0, 1.6, t)


func build_land(isl: Dictionary) -> void:
	var cell: float = isl.r / 10.0
	var corner: Vector2 = isl.pos - Vector2.ONE * 2.0 * isl.r
	var grid := PackedFloat32Array()
	grid.resize(GRID * GRID)
	for j in GRID:
		for i in GRID:
			grid[j * GRID + i] = raw_height(isl, corner.x + i * cell, corner.y + j * cell)
	isl.cell = cell
	isl.grid = grid

	# Hulls ground on this smooth version of the land.
	var faces := PackedVector3Array()
	for j in GRID - 1:
		for i in GRID - 1:
			for o in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				faces.append(Vector3((i + o[0]) * cell, grid[(j + o[1]) * GRID + i + o[0]], (j + o[1]) * cell))
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.set_faces(faces)
	var shape := CollisionShape3D.new()
	shape.shape = trimesh
	var body := StaticBody3D.new()
	body.position = Vector3(corner.x, 0, corner.y)
	body.add_child(shape)
	add_child(body)
	stack_blocks(isl)


# What people see and walk on: square columns of sand, turf and rock.
func stack_blocks(isl: Dictionary) -> void:
	var across := 2 * ceili(isl.r * LAND_REACH / BLOCK)
	var tops := PackedFloat32Array()
	tops.resize(across * across)
	var spots: Array[Transform3D] = []
	var colors: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = isl.noise.seed
	for j in across:
		for i in across:
			var x: float = isl.pos.x + (i + 0.5 - across / 2.0) * BLOCK
			var z: float = isl.pos.y + (j + 0.5 - across / 2.0) * BLOCK
			var top := snappedf(raw_height(isl, x, z), STEP)
			tops[j * across + i] = top
			if top < -4.0:
				continue
			var skew := Basis(Vector3.UP, rng.randfn() * 0.035).scaled(Vector3(rng.randf_range(1.0, 1.06), 1.0, rng.randf_range(1.0, 1.06)))
			spots.append(Transform3D(skew, Vector3(x, top, z)))
			var tone := rng.randf_range(-0.12, 0.12)
			var color := SAND if top < 1.5 else GRASS if top < 0.6 * isl.h else ROCK
			colors.append(color.lightened(tone) if tone > 0.0 else color.darkened(-tone))
	isl.across = across
	isl.tops = tops
	var column := Blocks.new()
	column.add(Vector3(BLOCK, 6.0, BLOCK), Transform3D(Basis.IDENTITY, Vector3.DOWN * 3.0), Color.WHITE)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = column.st.commit()
	multi.instance_count = spots.size()
	for i in spots.size():
		multi.set_instance_transform(i, spots[i])
		multi.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = Blocks.paint()
	add_child(node)


func build_pier(isl: Dictionary) -> void:
	var size := Vector3(isl.pier_start.distance_to(isl.pier_end), PIER_TOP - PIER_BOTTOM, PIER_WIDTH)
	var mid: Vector2 = (isl.pier_start + isl.pier_end) / 2.0
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	var body := StaticBody3D.new()
	body.position = Vector3(mid.x, (PIER_TOP + PIER_BOTTOM) / 2.0, mid.y)
	body.rotation.y = -isl.out.angle()
	body.add_child(shape)
	add_child(body)
	# Planks across, a beam under each edge, and posts to tie up to.
	var b := Blocks.new(isl.noise.seed)
	var top := PIER_TOP - body.position.y
	var x := -size.x / 2.0
	while x < size.x / 2.0:
		var wide := b.rng.randf_range(0.26, 0.42)
		b.lay(Vector3(wide * 0.94, 0.08, PIER_WIDTH + b.rng.randf_range(-0.05, 0.22)), Vector3(x + wide / 2.0, top - 0.05, 0), b.pick(TIMBER))
		x += wide
	for side in [-1.0, 1.0]:
		b.lay(Vector3(size.x, 0.22, 0.2), Vector3(0, top - 0.22, side * (PIER_WIDTH / 2.0 - 0.25)), TIMBER[2], Basis.IDENTITY, 0.0)
		for i in range(1, int(size.x / 5.0) + 1):
			b.lay(Vector3(0.24, size.y + 0.4, 0.24), Vector3(size.x / 2.0 - (i * 5.0 - 4.5), 0.2, side * (PIER_WIDTH / 2.0 - 0.12)), TIMBER[2])
	b.build(body)


# The top of the land block, plank or sea bed at a point.
func ground_height(x: float, z: float) -> float:
	var ground := NO_GROUND
	for isl in islands:
		if on_pier(isl, Vector2(x, z)):
			ground = PIER_TOP
		var u: float = (x - isl.pos.x) / isl.cell + (GRID - 1) / 2.0
		var v: float = (z - isl.pos.y) / isl.cell + (GRID - 1) / 2.0
		if u < 0.0 or v < 0.0 or u >= GRID - 1 or v >= GRID - 1:
			continue
		var column := Vector2i(floori((x - isl.pos.x) / BLOCK) + isl.across / 2, floori((z - isl.pos.y) / BLOCK) + isl.across / 2)
		if column.x >= 0 and column.y >= 0 and column.x < isl.across and column.y < isl.across:
			return maxf(isl.tops[column.y * isl.across + column.x], ground)
		var at := int(v) * GRID + int(u)
		var h00: float = isl.grid[at]
		var h10: float = isl.grid[at + 1]
		var h01: float = isl.grid[at + GRID]
		var h11: float = isl.grid[at + GRID + 1]
		u -= int(u)
		v -= int(v)
		var h := h00 + u * (h10 - h00) + v * (h01 - h00)
		if u + v > 1.0:
			h = h11 + (1.0 - u) * (h01 - h11) + (1.0 - v) * (h10 - h11)
		return maxf(h, ground)
	return ground


# Within a short walk of dry ground.
func near_land(x: float, z: float) -> bool:
	return islands.any(func(isl: Dictionary) -> bool: return Vector2(x, z).distance_to(isl.pos) < isl.r * 1.25)


func on_pier(isl: Dictionary, p: Vector2) -> bool:
	var rel: Vector2 = p - isl.pier_start
	var along := rel.dot(isl.out)
	return along >= 0.0 and along <= isl.pier_start.distance_to(isl.pier_end) and absf(rel.cross(isl.out)) <= PIER_WIDTH / 2.0


# Closest point on any pier's edge to tie a line to. Vector3.INF if none is in range.
func nearest_tie(p: Vector3, max_dist: float) -> Vector3:
	var found := Vector3.INF
	for isl in islands:
		var rel := Vector2(p.x, p.z) - (isl.pier_start as Vector2)
		var side := Vector2(-isl.out.y, isl.out.x)
		var along := clampf(rel.dot(isl.out), 0.0, isl.pier_start.distance_to(isl.pier_end))
		var across := clampf(rel.dot(side), -PIER_WIDTH / 2.0, PIER_WIDTH / 2.0)
		var at: Vector2 = isl.pier_start + isl.out * along + side * across
		var tie := Vector3(at.x, PIER_TOP, at.y)
		var d := p.distance_to(tie)
		if d <= max_dist:
			max_dist = d
			found = tie
	return found


# A point on the starting dock: metres out from the shoreline, and across from its centre line.
func dock_point(along: float, across: float) -> Vector3:
	var isl: Dictionary = islands[0]
	var at: Vector2 = isl.pos + isl.out * (isl.shore + along) + Vector2(-isl.out.y, isl.out.x) * across
	return Vector3(at.x, PIER_TOP, at.y)


# Alongside the starting dock, bow pointing out to sea. side is -1 or 1.
func berth(side: float, along: float, beam: float) -> Transform3D:
	var at := dock_point(along, side * (PIER_WIDTH / 2.0 + beam / 2.0 + 0.35))
	at.y = 0.2
	var out: Vector2 = islands[0].out
	return Transform3D(Basis.looking_at(Vector3(out.x, 0, out.y), Vector3.UP), at)

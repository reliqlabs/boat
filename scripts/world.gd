class_name World extends Node3D

const MAX_ISLANDS := 12
const EXTENT := 2000.0
const SPACING := 600.0
const NO_GROUND := -100.0
const GRID := 41
const BIN := 64.0  # Even the two largest sea bed grids cannot share a bin at SPACING.
const PIER_WIDTH := 3.0
const PIER_REACH := 16.0  # m beyond the shoreline
const DOCK_REACH := 35.0  # the starting dock is longer, for the fleet
const PIER_TOP := 1.0
const PIER_BOTTOM := -3.0
const SECTION := 2.0  # m of pier that burns and falls as one
const BLOCK := 2.0  # m, of land
const STEP := 0.25  # m, blocks stand at multiples of this
const DEEPEST := -4.0  # m, blocks below this only hold up wrecks
const BED_DROP := 0.8  # m the smooth deep bed lies under them
const LAND_REACH := 1.35  # radii out to which the land is blocks; beyond, only the sea bed is left
const SAND := Color(0.76, 0.68, 0.47)
const GRASS := Color(0.31, 0.43, 0.24)
const ROCK := Color(0.42, 0.41, 0.39)
const TIMBER := [Color(0.42, 0.31, 0.21), Color(0.47, 0.36, 0.25), Color(0.38, 0.28, 0.19), Color(0.50, 0.42, 0.32)]

static var instance: World

# Sorted by distance from the origin; the first has the starting dock. Keys: pos (x, z), r, h, noise,
# out (pier direction), shore (radius there), pier_start, pier_end, pier (its body), first (index of its
# first section), standing (1 or 0 per section), cell and grid (the coarse sea bed), across and tops (the
# land blocks), trees.
var islands := []
var sea_beds: Dictionary[Vector2i, Dictionary] = {}
# Every pier cut into lengths, from the land outwards. Keys: isl (index), centre (on top), planks.
var sections := []


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null
		Sea.harbour = Vector2.INF


func generate(run_seed: int) -> void:
	for c in get_children():
		c.free()
	islands.clear()
	sea_beds.clear()
	sections.clear()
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
	var first := Vector2i((corner / BIN).floor())
	var last := Vector2i(((isl.pos + Vector2.ONE * 2.0 * isl.r) / BIN).floor())
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			sea_beds[Vector2i(x, z)] = isl

	# The deep bed only; nearer the shore hulls hit the blocks themselves.
	var faces := PackedVector3Array()
	for j in GRID - 1:
		for i in GRID - 1:
			for o in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				faces.append(Vector3((i + o[0]) * cell, grid[(j + o[1]) * GRID + i + o[0]] - BED_DROP, (j + o[1]) * cell))
	add_ground(faces, Vector3(corner.x, 0, corner.y))
	stack_blocks(isl)
	add_ground(steps(isl), Vector3(isl.pos.x, 0, isl.pos.y))


func add_ground(faces: PackedVector3Array, at: Vector3) -> void:
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.set_faces(faces)
	var shape := CollisionShape3D.new()
	shape.shape = trimesh
	var body := StaticBody3D.new()
	body.position = at
	body.add_child(shape)
	add_child(body)


# The tops of the land blocks and the walls between them, so that a bow catches on a step it can be seen to hit.
func steps(isl: Dictionary) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var across: int = isl.across
	var tops: PackedFloat32Array = isl.tops
	for j in range(1, across - 1):
		for i in range(1, across - 1):
			var at := j * across + i
			var top := tops[at]
			if top < DEEPEST:
				continue
			var x := (i - across / 2.0) * BLOCK
			var z := (j - across / 2.0) * BLOCK
			var a := Vector3(x, top, z)
			var b := Vector3(x + BLOCK, top, z)
			var c := Vector3(x + BLOCK, top, z + BLOCK)
			var d := Vector3(x, top, z + BLOCK)
			faces.append_array([a, b, c, a, c, d])
			for wall: Array in [[at + 1, b, c], [at - 1, d, a], [at + across, c, d], [at - across, a, b]]:
				var fall := (top - tops[wall[0]]) * Vector3.DOWN
				if fall.y < 0.0:
					faces.append_array(wall_faces(wall[1], wall[2], fall))
	return faces


func wall_faces(from: Vector3, to: Vector3, fall: Vector3) -> Array[Vector3]:
	return [from, from + fall, to + fall, from, to + fall, to]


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


func pier_length(isl: Dictionary) -> float:
	return isl.pier_start.distance_to(isl.pier_end)


func build_pier(isl: Dictionary) -> void:
	var long := pier_length(isl)
	var mid: Vector2 = (isl.pier_start + isl.pier_end) / 2.0
	var body := StaticBody3D.new()
	body.position = Vector3(mid.x, (PIER_TOP + PIER_BOTTOM) / 2.0, mid.y)
	body.rotation.y = -isl.out.angle()
	isl.pier = body
	isl.first = sections.size()
	isl.standing = PackedByteArray()
	isl.standing.resize(ceili(long / SECTION))
	isl.standing.fill(1)
	fence(isl)
	add_child(body)
	# Planks across and a beam under each edge, on posts that outlast them.
	var top := PIER_TOP - body.position.y
	for n: int in isl.standing.size():
		var b := Blocks.new(isl.noise.seed + n, true)
		var x := n * SECTION - long / 2.0
		var end := minf(x + SECTION, long / 2.0)
		for side in [-1.0, 1.0]:
			b.lay(Vector3(end - x, 0.22, 0.2), Vector3((x + end) / 2.0, top - 0.22, side * (PIER_WIDTH / 2.0 - 0.25)), TIMBER[2], Basis.IDENTITY, 0.0)
		var along: Vector2 = isl.pier_start + isl.out * ((x + end + long) / 2.0)
		while x < end - 0.01:
			var wide := b.rng.randf_range(0.26, 0.42)
			if end - x - wide < 0.2:
				wide = end - x
			b.lay(Vector3(wide * 0.94, 0.08, PIER_WIDTH + b.rng.randf_range(-0.05, 0.22)), Vector3(x + wide / 2.0, top - 0.05, 0), b.pick(TIMBER))
			x += wide
		sections.append({isl = islands.size() - 1, centre = Vector3(along.x, PIER_TOP, along.y), planks = b.build(body)})
	var posts := Blocks.new(isl.noise.seed)
	for side in [-1.0, 1.0]:
		for i in range(1, int(long / 5.0) + 1):
			posts.lay(Vector3(0.24, PIER_TOP - PIER_BOTTOM + 0.4, 0.24), Vector3(long / 2.0 - (i * 5.0 - 4.5), 0.2, side * (PIER_WIDTH / 2.0 - 0.12)), TIMBER[2])
	posts.build(body)


# One solid box for each unbroken run of pier, so hulls find no seams to catch on.
func fence(isl: Dictionary) -> void:
	for c in isl.pier.get_children():
		if c is CollisionShape3D:
			c.free()
	var long := pier_length(isl)
	var n := 0
	while n < isl.standing.size():
		var from := n * SECTION
		while n < isl.standing.size() and isl.standing[n]:
			n += 1
		var end := minf(n * SECTION, long)
		if end > from:
			var box := BoxShape3D.new()
			box.size = Vector3(end - from, PIER_TOP - PIER_BOTTOM, PIER_WIDTH)
			var shape := CollisionShape3D.new()
			shape.shape = box
			shape.position.x = (from + end - long) / 2.0
			isl.pier.add_child(shape)
		n += 1


func collapse(section: int) -> void:
	var isl: Dictionary = islands[sections[section].isl]
	if isl.standing[section - isl.first]:
		isl.standing[section - isl.first] = 0
		sections[section].planks.visible = false
		fence(isl)


# The section of pier over or under a point, fallen or not. -1 if there is none.
func section_at(p: Vector3) -> int:
	for isl in islands:
		var rel := Vector2(p.x, p.z) - (isl.pier_start as Vector2)
		var along := rel.dot(isl.out)
		if along >= 0.0 and along <= pier_length(isl) and absf(rel.cross(isl.out)) <= PIER_WIDTH / 2.0 + 0.1:
			return isl.first + mini(int(along / SECTION), isl.standing.size() - 1)
	return -1


# Match the water shader's linear texture filter, independent of the steps and piers.
func shoaling(at: Vector2) -> float:
	var isl: Variant = sea_beds.get(Vector2i((at / BIN).floor()))
	if not isl:
		return 1.0
	var uv: Vector2 = (at - isl.pos) / isl.cell + Vector2.ONE * ((GRID - 1) * 0.5)
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= GRID - 1 or uv.y >= GRID - 1:
		return 1.0
	var i := int(uv.y) * GRID + int(uv.x)
	var grid: PackedFloat32Array = isl.grid
	uv -= uv.floor()
	var a := lerpf(grid[i], grid[i + 1], uv.x)
	var b := lerpf(grid[i + GRID], grid[i + GRID + 1], uv.x)
	return lerpf(0.3, 1.0, smoothstep(0.0, 4.0, -lerpf(a, b, uv.y)))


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
	return along >= 0.0 and along <= pier_length(isl) and absf(rel.cross(isl.out)) <= PIER_WIDTH / 2.0 and isl.standing[mini(int(along / SECTION), isl.standing.size() - 1)]


# Closest point on any standing pier's edge to tie a line to. Vector3.INF if none is in range.
func nearest_tie(p: Vector3, max_dist: float) -> Vector3:
	var found := Vector3.INF
	for isl in islands:
		var rel := Vector2(p.x, p.z) - (isl.pier_start as Vector2)
		var long := pier_length(isl)
		if rel.length() > long + max_dist:
			continue
		var side := Vector2(-isl.out.y, isl.out.x)
		var across := clampf(rel.dot(side), -PIER_WIDTH / 2.0, PIER_WIDTH / 2.0)
		for n: int in isl.standing.size():
			if not isl.standing[n]:
				continue
			var along := clampf(rel.dot(isl.out), n * SECTION, minf((n + 1) * SECTION, long))
			var at: Vector2 = isl.pier_start + isl.out * along + side * across
			var tie := Vector3(at.x, PIER_TOP, at.y)
			var d := p.distance_to(tie)
			if d <= max_dist:
				max_dist = d
				found = tie
	return found


# Where players start: on the starting dock, or on the beach where that has burnt.
func landing() -> Vector3:
	var at := dock_point(randf_range(3.0, 20.0), randf_range(-0.7, 0.7))
	if not on_pier(islands[0], Vector2(at.x, at.z)):
		at = dock_point(-4.0, randf_range(-3.0, 3.0))
	at.y = ground_height(at.x, at.z)
	return at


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

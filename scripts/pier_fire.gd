class_name PierFire extends Node3D

# Piers are wood. Fire runs along them section by section, leaps to and from the boats alongside, and what
# burns through is gone for the run. The host decides; clients follow packed.

const GROWTH := 1.0 / 15.0  # per s
const BURN_RATE := 1.0 / 35.0  # per s, fully ablaze
const SPARK := 0.1  # how a fire starts
const CATCH := 0.5  # a fire this big spreads
const LEAP := 1.2  # m between a pier and a hull that fire can cross
const DOUSE := 0.3  # fire put out by one bucket
const DRENCH := 1.0 / 13.0  # and per s by heavy rain
const REACH := 3.0  # m from the thrower

static var instance: PierFire

# Per section of World.sections.
var fires := PackedFloat32Array()  # 0 out .. 1 fully ablaze
var burnt := PackedFloat32Array()  # 0 sound .. 1 burnt through
var lit := false  # something has burned this run
var flames := {}  # section -> Flames
var doused_at := {}  # peer id -> Sea.time; host only
# Replicated: a byte per section of fire, then of burnt. Empty while nothing has burned.
var packed: PackedByteArray:
	get:
		var bytes := PackedByteArray()
		if lit:
			for v in fires + burnt:
				bytes.append(int(v * 255.0))
		return bytes
	set(bytes):
		if bytes.size() != 2 * fires.size():
			return
		lit = true
		for i in fires.size():
			fires[i] = bytes[i] / 255.0
			burnt[i] = bytes[fires.size() + i] / 255.0
			if burnt[i] == 1.0:
				World.instance.collapse(i)


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	add_child(Sync.make("Sync", 0.25, ["packed"]))


@rpc("authority", "call_remote", "reliable")
func catch_up(bytes: PackedByteArray) -> void:
	packed = bytes


# For a freshly generated world.
func reset() -> void:
	for f: Flames in flames.values():
		f.free()
	flames.clear()
	doused_at.clear()
	lit = false
	for list: PackedFloat32Array in [fires, burnt]:
		list.resize(World.instance.sections.size())
		list.fill(0.0)


func light(i: int) -> void:
	if burnt[i] < 1.0:
		lit = true
		fires[i] = maxf(fires[i], SPARK)


func light_at(p: Vector3) -> void:
	var i := World.instance.section_at(p)
	if i >= 0:
		light(i)


func _physics_process(dt: float) -> void:
	if multiplayer.is_server():
		step(dt)


func step(dt: float) -> void:
	for b in Boat.fleet:
		if not b.sunk and (lit or b.fire > CATCH):
			leap(b)
	if not lit:
		return
	var sections := World.instance.sections
	var growth: float = GROWTH - Sea.rain() * DRENCH
	for i in fires.size():
		if fires[i] == 0.0:
			continue
		# A sea that washes over the planks puts them out at once.
		var at: Vector3 = sections[i].centre
		fires[i] = 0.0 if Sea.covers(at) else clampf(fires[i] + growth * dt, 0.0, 1.0)
		burnt[i] = minf(1.0, burnt[i] + fires[i] * BURN_RATE * dt)
		if fires[i] > CATCH:
			for j: int in [i - 1, i + 1]:
				if j >= 0 and j < sections.size() and sections[j].isl == sections[i].isl:
					light(j)
		if burnt[i] == 1.0:
			fall(i)


# Between a boat and the pier it lies against, either way.
func leap(b: Boat) -> void:
	var sections := World.instance.sections
	for i in fires.size():
		if fires[i] <= CATCH and (b.fire <= CATCH or burnt[i] == 1.0):
			continue
		var centre: Vector3 = sections[i].centre
		if centre.distance_to(b.global_position) > b.deck.half_length + World.PIER_WIDTH + LEAP:
			continue
		var l := b.to_local(centre)
		var edge: Vector2 = b.deck.nearest_edge(l.x, l.z)[0]
		if edge.distance_to(Vector2(l.x, l.z)) - World.PIER_WIDTH / 2.0 > LEAP:
			continue
		if fires[i] > CATCH:
			b.ignite(Vector3(edge.x * 0.8, b.deck.floor_y, edge.y * 0.8))
		else:
			light(i)


# A section burns through: whatever lay on it or was tied to it is loose.
func fall(i: int) -> void:
	fires[i] = 0.0
	var world := World.instance
	for id: int in Items.instance.all:
		var it: Dictionary = Items.instance.all[id]
		if it.holder == 0 and it.boat == -1 and it.vel == Vector3.ZERO and world.section_at(it.pos) == i:
			Items.instance.move(id, 0, -1, it.pos, Vector3.DOWN * 0.1)
	for b in Boat.fleet:
		if b.moored:
			b.lines = b.lines.filter(func(l: Array) -> bool: return world.section_at(l[1]) != i)
			b.moored = not b.lines.is_empty()
	world.collapse(i)


# One bucket from someone ashore.
@rpc("any_peer", "call_local", "reliable")
func douse() -> void:
	var p := Player.caller(self)
	if not p or p.state != Player.WORLD or Items.instance.held_kind(p.peer) != Items.BUCKET or Sea.time - doused_at.get(p.peer, -INF) < 0.7:
		return
	doused_at[p.peer] = Sea.time
	douse_near(p.pos)


# Host only: a bucket on whatever burns in reach of a point, the pier first. False if nothing does.
func douse_near(from: Vector3) -> bool:
	var worst := -1
	for i in fires.size():
		if fires[i] > (fires[worst] if worst >= 0 else 0.0) and World.instance.sections[i].centre.distance_to(from) < REACH:
			worst = i
	if worst >= 0:
		fires[worst] = maxf(0.0, fires[worst] - DOUSE)
		return true
	for b in Boat.fleet:
		var l := b.to_local(from)
		var edge: Vector2 = b.deck.nearest_edge(l.x, l.z)[0]
		if b.ablaze() and edge.distance_to(Vector2(l.x, l.z)) < REACH:
			return b.douse()
	return Weather.instance != null and Weather.instance.douse_tree(from)


func _process(_delta: float) -> void:
	if not lit:
		return
	var sections := World.instance.sections
	for i in fires.size():
		if fires[i] > 0.0 and not flames.has(i):
			flames[i] = Flames.new(26, 16, 9.0)
			add_child(flames[i])
			flames[i].global_position = sections[i].centre
		if flames.has(i):
			flames[i].burn(fires[i], Vector3(World.SECTION / 2.0, 0.05, World.SECTION / 2.0), 0.5)
			var paint: ShaderMaterial = sections[i].planks.material_override
			paint.set_shader_parameter("fire", fires[i])
			paint.set_shader_parameter("burnt", burnt[i])

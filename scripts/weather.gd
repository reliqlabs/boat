class_name Weather extends Node3D

# Clouds, rain and lightning, as bad as Sea.storm() says. The host decides where lightning strikes.

const CLOUD := 40.0  # m, one block of cloud
const ACROSS := 128  # blocks
const DRIFT := 5.0  # m/s
const DROPS := 3000
const THUNDER := 0.75  # how bad the weather is before the first strike
const STRIKES := 0.22  # per s at worst
const REACH := 300.0  # m, how near to somebody it strikes
const PULL := 35.0  # m, over which it goes for the tallest thing
const SHOCK := 5.0  # m, over which it throws people
const HIGH := 130.0  # m, where a bolt starts
const SOUND := 340.0  # m/s
const TREE_FIRE := 60.0  # s
const TREE_DOUSE := 16.0  # s sooner for each bucket

static var instance: Weather
static var flash := 0.0  # light of the last strike, 0 to 1

var clouds := MultiMeshInstance3D.new()
var sky := ShaderMaterial.new()
var rain := MultiMeshInstance3D.new()
var water := ShaderMaterial.new()
var glare := StandardMaterial3D.new()
var bolt: MeshInstance3D
var struck_t := INF  # s since the last strike
var bright := 0.0
var second := -1  # the last one lightning was drawn for; host only
var trees := []  # burning: [Flames, s, its MultiMesh, its index there]


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	flash = 0.0
	sky.shader = preload("res://shaders/clouds.gdshader")
	sky.set_shader_parameter("block", CLOUD)
	var spots: Array[Vector3] = []
	for i in ACROSS:
		for j in ACROSS:
			spots.append(Vector3(i + 0.5 - ACROSS / 2.0, 0.0, j + 0.5 - ACROSS / 2.0) * CLOUD)
	fill(clouds, Vector3.ONE, spots, sky)
	water.shader = preload("res://shaders/rain.gdshader")
	water.set_shader_parameter("count", float(DROPS))
	spots.clear()
	spots.resize(DROPS)
	fill(rain, Vector3(0.012, 0.75, 0.012), spots, water)
	glare.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glare.albedo_color = Color(0.93, 0.95, 1.0)
	glare.disable_fog = true


func fill(node: MultiMeshInstance3D, size: Vector3, spots: Array[Vector3], paint: Material) -> void:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = Greybox.box(size)
	multi.instance_count = spots.size()
	for i in spots.size():
		multi.set_instance_transform(i, Transform3D(Basis.IDENTITY, spots[i]))
	node.multimesh = multi
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	add_child(node)


func _process(dt: float) -> void:
	step_flash(dt)
	step_trees(dt)
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var eye := camera.global_position
	var drift := Vector2.from_angle(Sea.prevailing) * DRIFT * Sea.time
	var at := (Vector2(eye.x, eye.z) - drift).snappedf(CLOUD) + drift
	clouds.position = Vector3(at.x, 0.0, at.y)
	sky.set_shader_parameter("drift", drift)
	sky.set_shader_parameter("gloom", Sea.cloud())
	sky.set_shader_parameter("flash", flash)
	sky.set_shader_parameter("skylight", DayCycle.skylight)
	sky.set_shader_parameter("sunlight", DayCycle.sunlight)
	sky.set_shader_parameter("horizon", DayCycle.horizon)
	sky.set_shader_parameter("to_sun", DayCycle.to_sun)
	var wet: float = Sea.rain()
	sky.set_shader_parameter("rain", wet)
	clouds.visible = not Sea.covers(eye)
	rain.visible = wet > 0.0 and clouds.visible
	water.set_shader_parameter("amount", wet)
	water.set_shader_parameter("light", DayCycle.skylight.lerp(Color.WHITE, 0.25 + 0.5 * flash))


# Two pulses and gone; never more, for the sake of people whom flicker makes ill.
func step_flash(dt: float) -> void:
	struck_t += dt
	flash = bright * maxf(1.0 - struck_t / 0.12, 0.8 * (1.0 - (struck_t - 0.16) / 0.35) if struck_t > 0.16 else 0.0)
	flash = maxf(flash, 0.0)
	if bolt:
		bolt.visible = struck_t < 0.12 or (struck_t > 0.16 and struck_t < 0.3)


func step_trees(dt: float) -> void:
	for t: Array in trees.duplicate():
		t[1] += dt * (1.0 + Sea.rain())
		var strength := clampf(minf(t[1] / 4.0 + 0.3, (TREE_FIRE - t[1]) / 15.0), 0.0, 1.0)
		t[0].burn(strength, Vector3(0.9, 1.3, 0.9), 0.9)
		if is_instance_valid(t[2]):
			t[2].set_instance_color(t[3], Color(BoatVisuals.CHAR, 1.0 - strength))
		if t[1] > TREE_FIRE + Flames.SMOKE_LIFE:
			t[0].free()
			trees.erase(t)


func _physics_process(_dt: float) -> void:
	if not multiplayer.is_server() or floori(Sea.time) == second:
		return
	second = floori(Sea.time)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Sea.run_seed, second])
	if rng.randf() < STRIKES * smoothstep(THUNDER, 1.0, Sea.storm()):
		strike_near(rng)


# Somewhere around someone, then over to the tallest thing there.
func strike_near(rng: RandomNumberGenerator) -> void:
	var people := Player.all.values().filter(func(p: Player) -> bool: return p.state != Player.DEAD)
	if people.is_empty():
		return
	var by: Player = people[rng.randi() % people.size()]
	var at := by.feet() + Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * REACH * sqrt(rng.randf())
	var hit := tallest(at)
	if hit.boat:
		hit.boat.strike(hit.mast)
	else:
		PierFire.instance.light_at(hit.at)
	strike.rpc(hit.at)


func tallest(near: Vector3) -> Dictionary:
	near.y = maxf(World.instance.ground_height(near.x, near.z), Sea.height(near.x, near.z))
	var best := {at = near, boat = null, mast = 0}
	for b in Boat.fleet:
		if b.sunk:
			continue
		for i in b.spec.masts.size():
			if b.downed[i]:
				continue
			var top := b.to_global(Vector3(0.0, b.spec.masts[i].y, b.spec.masts[i].x))
			if top.y > best.at.y and flat_distance(top, near) < PULL:
				best = {at = top, boat = b, mast = i}
	var tree := tallest_tree(near)
	if tree.y > best.at.y:
		best = {at = tree, boat = null, mast = 0}
	return best


func tallest_tree(near: Vector3) -> Vector3:
	var best := Vector3.DOWN * INF
	for isl: Dictionary in World.instance.islands:
		if isl.pos.distance_to(Vector2(near.x, near.z)) > 2.0 * isl.r + PULL:
			continue
		for i: int in isl.trees.instance_count:
			var top: Vector3 = isl.trees.get_instance_transform(i) * (Vector3.UP * Flora.TREE_HEIGHT)
			if top.y > best.y and flat_distance(top, near) < PULL:
				best = top
	return best


func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


@rpc("authority", "call_local", "reliable")
func strike(at: Vector3) -> void:
	var camera := get_viewport().get_camera_3d()
	var far := camera.global_position.distance_to(at) if camera else REACH
	struck_t = 0.0
	bright = clampf(1.15 - far / 500.0, 0.35, 1.0)
	if bolt:
		bolt.free()
	bolt = fork(at, far)
	rumble(at, far)
	burn_tree(at)
	var me := Player.mine
	if me and flat_distance(me.feet(), at) < SHOCK and me.feet().y > at.y - 16.0:
		me.shock(at)


func fork(at: Vector3, far: float) -> MeshInstance3D:
	var b := Blocks.new(hash(at))
	b.rng.seed = hash(at)
	var thick := 0.3 + far * 0.0025
	var knots: Array[Vector3] = [Vector3.ZERO]
	while knots[-1].y < HIGH - at.y:
		knots.append(knots[-1] + Vector3(b.rng.randf_range(-6, 6), b.rng.randf_range(7, 14), b.rng.randf_range(-6, 6)))
	for i in range(1, knots.size()):
		limb(b, knots[i - 1], knots[i], thick)
		if i > 3 and b.rng.randf() < 0.4:
			var from := knots[i]
			for n in 3:
				var to := from + Vector3(b.rng.randf_range(-11, 11), b.rng.randf_range(-9, -4), b.rng.randf_range(-11, 11))
				limb(b, from, to, thick * 0.5)
				from = to
	var node := b.build(self, at)
	node.material_override = glare
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func limb(b: Blocks, from: Vector3, to: Vector3, thick: float) -> void:
	var run := to - from
	b.add(Vector3(thick, thick, run.length() + thick), Transform3D(Basis.looking_at(run, Vector3.RIGHT), (from + to) / 2.0), Color.WHITE)


# The sound comes after the light, by as much as the strike is far.
func rumble(at: Vector3, far: float) -> void:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = preload("res://assets/thunder.wav")
	voice.unit_size = 120.0
	voice.pitch_scale = 0.8 + 0.4 * fposmod(at.x, 1.0)
	voice.attenuation_filter_cutoff_hz = lerpf(9000.0, 700.0, clampf(far / 500.0, 0.0, 1.0))
	voice.finished.connect(voice.queue_free)
	add_child(voice)
	voice.global_position = at
	get_tree().create_timer(far / SOUND).timeout.connect(voice.play)


func burn_tree(at: Vector3) -> void:
	for isl: Dictionary in World.instance.islands:
		for i: int in isl.trees.instance_count:
			var stands: Transform3D = isl.trees.get_instance_transform(i)
			if (stands * (Vector3.UP * Flora.TREE_HEIGHT)).distance_to(at) < 0.1:
				var flames := Flames.new(40, 24, 16.0)
				add_child(flames)
				flames.global_position = stands * (Vector3.UP * Flora.TREE_HEIGHT * 0.6)
				trees.append([flames, 0.0, isl.trees, i])
				return


# Host only. False if no tree burns in reach.
func douse_tree(from: Vector3) -> bool:
	for i in trees.size():
		if trees[i][1] < TREE_FIRE and flat_distance(trees[i][0].global_position, from) < PierFire.REACH + 1.0:
			wet_tree.rpc(trees[i][0].global_position)
			return true
	return false


@rpc("authority", "call_local", "reliable")
func wet_tree(at: Vector3) -> void:
	for t: Array in trees:
		if t[0].global_position.distance_to(at) < 0.1:
			t[1] += TREE_DOUSE


# For a new sea.
func reset() -> void:
	for t: Array in trees:
		t[0].free()
	trees.clear()
	second = -1

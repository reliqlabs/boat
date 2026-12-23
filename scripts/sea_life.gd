class_name SeaLife extends Node3D

# Company for anyone going under. It gathers round the camera when it sinks, exists only on this
# screen, and draws its chances from its own generator so it can never touch the simulation.

const SCHOOLS := [  # [fish, length (m), circles this wide (m), round a point this far ahead (m), depth (m), colour]
	[34, 0.30, 3.0, 5.5, 2.0, Color(0.92, 0.62, 0.22)],
	[46, 0.20, 7.5, 0.0, 3.2, Color(0.62, 0.74, 0.80)],
	[14, 0.55, 9.5, 0.0, 4.2, Color(0.30, 0.48, 0.62)],
]
const SWIM := 1.5  # m/s
const JELLIES := 7
const DEEP := -7.0  # ground below this leaves room for the whale
const WHALE_AWAY := 13.0
const WHALE_DEPTH := 6.0
const LINGER := 30.0  # s they keep swimming on unseen, so bobbing at the surface finds them where they should be
const NEAR := 30.0  # m

var rng := RandomNumberGenerator.new()
var clock := 0.0
var unseen := INF  # s since the camera was last under
var centre := Vector3.ZERO  # where the camera went under
var ahead := Vector3.FORWARD  # which way it looked, level
var schools: Array[MultiMeshInstance3D] = []
var places := []  # per school: offsets within it
var jellies: Array[Node3D] = []
var whale := Node3D.new()
var fluke: MeshInstance3D


func _ready() -> void:
	visible = false
	for s: Array in SCHOOLS:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = build_fish(s[1], s[5])
		multi.instance_count = s[0]
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		node.material_override = Blocks.paint()
		node.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)  # the fish go wherever the camera does
		add_child(node)
		schools.append(node)
		var offsets := PackedVector3Array()
		for i in s[0]:
			offsets.append(Vector3(rng.randfn() * 0.7, rng.randfn() * 0.4, rng.randfn() * 1.1) * sqrt(s[1] / 0.3))
		places.append(offsets)
	for i in JELLIES:
		jellies.append(build_jelly(i))
	build_whale()


# Nose along -Z.
static func build_fish(long: float, color: Color) -> ArrayMesh:
	var b := Blocks.new(7)
	b.lay(Vector3(0.16, 0.34, 0.62) * long, Vector3(0, 0, -0.12) * long, color, Basis.IDENTITY, 0.0)
	b.lay(Vector3(0.17, 0.12, 0.40) * long, Vector3(0, -0.10, -0.14) * long, color.lightened(0.4), Basis.IDENTITY, 0.0)
	b.lay(Vector3(0.05, 0.42, 0.18) * long, Vector3(0, 0, 0.33) * long, color.darkened(0.25), Basis.IDENTITY, 0.0)
	b.lay(Vector3(0.18, 0.07, 0.07) * long, Vector3(0, 0.06, -0.36) * long, Color(0.05, 0.05, 0.05), Basis.IDENTITY, 0.0)
	return b.st.commit()


func build_jelly(i: int) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	var color := Color(0.85, 0.45, 0.70) if i % 2 else Color(0.40, 0.75, 0.85)
	var b := Blocks.new(20 + i)
	b.lay(Vector3(0.46, 0.14, 0.46), Vector3(0, 0, 0), color)
	b.lay(Vector3(0.34, 0.12, 0.34), Vector3(0, 0.12, 0), color.lightened(0.2))
	for t in 6:
		var at := Vector3(b.rng.randf_range(-0.17, 0.17), 0, b.rng.randf_range(-0.17, 0.17))
		for k in b.rng.randi_range(3, 6):
			b.lay(Vector3(0.035, 0.17, 0.035), at + Vector3(0, -0.15 - 0.16 * k, 0), color.lightened(0.3), Basis.IDENTITY, 3.0)
	var paint: StandardMaterial3D = b.build(node).material_override
	paint.emission_enabled = true
	paint.emission = color * 0.8
	return node


func build_whale() -> void:
	add_child(whale)
	var hide := Color(0.13, 0.19, 0.24)
	var b := Blocks.new(40)
	b.lay(Vector3(2.0, 1.9, 3.2), Vector3(0, 0, -2.6), hide)
	b.lay(Vector3(2.2, 2.1, 2.8), Vector3(0, 0.05, 0), hide)
	b.lay(Vector3(1.6, 1.5, 2.4), Vector3(0, 0.1, 2.3), hide)
	b.lay(Vector3(0.9, 0.9, 2.2), Vector3(0, 0.15, 4.3), hide)
	b.lay(Vector3(1.8, 0.5, 4.6), Vector3(0, -0.95, -1.8), Color(0.46, 0.52, 0.54))
	b.lay(Vector3(0.3, 0.6, 0.9), Vector3(0, 1.2, 2.2), hide)
	for side in [-1.0, 1.0]:
		b.lay(Vector3(1.9, 0.2, 0.8), Vector3(side * 1.7, -0.6, -1.3), hide, Basis(Vector3.BACK, side * -0.35))
		b.lay(Vector3(0.08, 0.16, 0.16), Vector3(side * 1.02, 0.0, -3.4), Color(0.9, 0.9, 0.85))
	b.build(whale)
	var tail := Blocks.new(41)
	for side in [-1.0, 1.0]:
		tail.lay(Vector3(1.7, 0.16, 0.9), Vector3(side * 0.8, 0, 0.5), hide, Basis(Vector3.UP, side * -0.35))
	fluke = tail.build(whale, Vector3(0, 0.15, 5.3))


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var under: bool = camera != null and Sea.covers(camera.global_position)
	if under and (unseen > LINGER or camera.global_position.distance_to(centre) > NEAR):
		gather(camera)
	unseen = 0.0 if under else unseen + delta
	visible = under
	if unseen > LINGER:
		return
	clock += delta
	for i in schools.size():
		swim(i, camera.global_position)
	for i in jellies.size():
		var beat := sin(clock * 2.2 + i)
		jellies[i].position.y += (0.10 + 0.16 * maxf(0.0, beat)) * delta
		jellies[i].scale = Vector3(1.0 - 0.13 * beat, 1.0 + 0.16 * beat, 1.0 - 0.13 * beat)
	whale.position += -whale.basis.z * SWIM * delta
	whale.position.y = -WHALE_DEPTH + sin(clock * 0.5) * 0.4
	fluke.rotation.x = sin(clock * 1.6) * 0.35


# Arranges everyone around the camera, the best of it in front.
func gather(camera: Camera3D) -> void:
	clock = rng.randf() * 60.0
	centre = camera.global_position
	ahead = Vector3.FORWARD.rotated(Vector3.UP, camera.global_rotation.y)
	for j in jellies:
		var away := ahead.rotated(Vector3.UP, rng.randf_range(-1.6, 1.6)) * rng.randf_range(2.5, 9.0)
		j.position = centre + away
		j.position.y = maxf(-rng.randf_range(1.6, 5.0), World.instance.ground_height(j.position.x, j.position.z) + 1.4)
		j.rotation.y = rng.randf() * TAU
	whale.visible = World.instance.ground_height(centre.x, centre.z) < DEEP
	var across := ahead.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0)
	whale.basis = Basis.looking_at(across)
	whale.position = centre + ahead * WHALE_AWAY - across * 7.0


# A school goes round and round, and parts for the camera.
func swim(i: int, eye: Vector3) -> void:
	var s: Array = SCHOOLS[i]
	var sense := 1.0 if i % 2 else -1.0
	var turn: float = sense * clock * SWIM / s[2] + i * 2.0
	var out := ahead.rotated(Vector3.UP, turn)
	var middle: Vector3 = centre + ahead * s[3] + out * s[2]
	middle.y = maxf(sin(clock * 0.7 + i) * 0.4 - s[4], World.instance.ground_height(middle.x, middle.z) + 0.7)
	var course := Basis.looking_at(Vector3.UP.cross(out) * sense)
	var multi := schools[i].multimesh
	for n: int in s[0]:
		var o: Vector3 = places[i][n]
		var drift := Vector3(0, sin(clock * 1.3 + n) * 0.08, sin(clock * 0.9 + n * 2.0) * 0.15)
		var at := middle + course * (o + drift)
		var shy := at - eye
		if shy.length() < 1.6:
			at = eye + shy.normalized() * 1.6
		at.y = minf(at.y, -0.5)
		multi.set_instance_transform(n, Transform3D(course.rotated(Vector3.UP, sin(clock * 9.0 + n * 1.7) * 0.14), at))

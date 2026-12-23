class_name Wreck extends Node3D

# A piece broken off a boat, on its way into the sea. Only for show; every peer throws its own.

const SINK := 0.4  # m/s

var speed := Vector3.ZERO
var spin := Vector3.ZERO  # rad/s about each axis of the world
var along := Vector3.UP  # its long axis, which ends up flat on the water
var size := 0.2  # of its splash
var afloat := 8.0  # s
var wet := 0.0
var lying: Basis


static func splinters(on: Node3D, at: Vector3, count: int, carried: Vector3, big: float) -> void:
	var rng := Wash.instance.rng if Wash.instance else RandomNumberGenerator.new()
	for i in count:
		var bit := Wreck.new()
		var long := rng.randf_range(0.2, 0.7) * big
		Greybox.add(bit, Greybox.box(Vector3(0.05 * big, long, 0.09 * big)), BoatVisuals.PLANKS[rng.randi() % BoatVisuals.PLANKS.size()], Vector3.ZERO)
		bit.speed = carried + Vector3(rng.randfn(), rng.randf_range(0.6, 2.6), rng.randfn()) * 1.8
		bit.spin = Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 7.0
		bit.afloat = rng.randf_range(3.0, 9.0)
		bit.launch(on, Transform3D(Basis.IDENTITY, at))


static func crack(on: Node3D, at: Vector3, pitch: float) -> void:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = preload("res://assets/crack.wav")
	voice.unit_size = 14.0
	voice.pitch_scale = pitch
	voice.autoplay = true
	voice.finished.connect(voice.queue_free)
	on.add_child(voice)
	voice.global_position = at


# Belongs to the same run as the boat it comes from, but no longer moves with her.
func launch(on: Node3D, at: Transform3D) -> void:
	top_level = true
	on.add_child(self)
	global_transform = at


func _process(dt: float) -> void:
	var level: float = Sea.height(position.x, position.z)
	if wet == 0.0:
		speed.y -= 9.8 * dt
		position += speed * dt
		if spin != Vector3.ZERO:
			rotate(spin.normalized(), spin.length() * dt)
		if position.y > level:
			return
		Wash.splash(position, size)
		var points := (basis * along).normalized()
		var flat := (points * Vector3(1, 0, 1)).normalized()
		basis = basis.orthonormalized()
		lying = Basis(Quaternion(points, flat)) * basis if flat != Vector3.ZERO else basis
	wet += dt
	speed *= exp(-1.5 * dt)
	position += speed * Vector3(dt, 0.0, dt)
	position.y = level - maxf(0.0, wet - afloat) * SINK
	basis = basis.slerp(lying, 1.0 - exp(-3.0 * dt)).orthonormalized()
	if wet > afloat + 6.0:
		queue_free()

class_name Hooked extends Node3D

var cork: MeshInstance3D
var line: MeshInstance3D
var fish: Node3D
var long := 0.0
var splash_t := 0.0
var submerged := false
var leaping := false


func _init() -> void:
	top_level = true
	var b := Blocks.new()
	b.lay(Vector3(0.17, 0.18, 0.17), Vector3(0, 0.02, 0), Color(0.95, 0.95, 0.90))
	b.lay(Vector3(0.18, 0.18, 0.18), Vector3(0, 0.19, 0), Color(0.90, 0.16, 0.10))
	cork = b.build(self)
	line = Greybox.add(self, Greybox.box(Vector3.ONE), Color(0.92, 0.92, 0.88))


func draw(p: Player, delta: float) -> void:
	cork.visible = p.hooked < 0 or p.hooked >= Fish.COUNT or not is_finite(p.hooked_kg)
	var end := p.bobber
	var catch: Player = Player.all.get(p.snagged)
	if catch:
		end = catch.global_position + Vector3.UP * catch.chest()
	if cork.visible:
		cork.position = end
		var down := p.bite_t > 0.0 and end.y < Sea.height(end.x, end.z) - 0.32
		if down and not submerged:
			Wash.splash(end, 0.25)
		submerged = down
		end.y += 0.25
	else:
		if not fish:
			var kind := Fish.kind(p.hooked)
			var kg := clampf(p.hooked_kg, kind.min, kind.max)
			fish = Items.build(self, p.hooked, kg)
			long = Fish.length(kg)
		splash_t += delta
		end = thrash(p)
	var tip := Items.instance.tip(p)
	var run := end - tip
	line.visible = run.length() > 0.1
	if line.visible:
		var side := Vector3.RIGHT if absf(run.normalized().y) > 0.99 else Vector3.UP
		line.transform = Transform3D(Basis.looking_at(run, side) * Basis.from_scale(Vector3(0.014, 0.014, run.length())), tip + run / 2.0)


func thrash(p: Player) -> Vector3:
	var running := p.run_time >= 0.0
	var airborne := p.run_time > 0.1 and p.run_time < 0.9
	var beat := Sea.time * (21.0 if running else 6.0)
	var roll := sin(beat) * (0.3 if running else 0.12)
	var pitch := roll - 0.8 * sin(TAU * p.run_time) if running and p.run_time < 1.0 else roll
	var out := p.bobber - p.global_position
	var facing := Basis(Vector3.UP, atan2(-out.x, -out.z) - 0.85 + roll)
	var pose := facing * Basis(Vector3.BACK, pitch) * Basis(Vector3.RIGHT, 1.5 * roll)
	var centre := p.bobber + Vector3.UP * long * (0.04 + 0.09 * roll)
	fish.transform = Transform3D(pose, centre - pose.y * long * 0.1)
	if airborne != leaping:
		Wash.splash(p.bobber, 0.3 + 0.5 * long)
		leaping = airborne
		splash_t = 0.0
	elif not airborne and splash_t > (0.4 if running else 0.8):
		Wash.splash(p.bobber, (0.3 + 0.3 * long) * (1.0 if running else 0.4))
		splash_t = 0.0
	return centre - pose.x * long * 0.44

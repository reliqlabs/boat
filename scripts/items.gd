class_name Items extends Node3D

# Everything that can be carried: fish, whose kind is their species, and gear.
# The host decides every pick up, throw and landing; each peer moves loose items itself in between.

enum { ROD = Fish.COUNT, BUCKET, LANTERN }
const GEAR := {ROD: ["rod", 1.0], BUCKET: ["bucket", 1.5], LANTERN: ["lantern", 2.0]}  # name, kg
const REACH := 2.0
const CORD := 0.36  # m from the hand to the foot of a hanging lantern
const CARRY := 0.7  # share of the hand's movement a lantern simply follows; the rest makes it swing
const STRIDE := 6.0  # rad/s
const THROW := 9.0  # m/s, for something weightless
const SMASH_SPEED := 3.0  # m/s, a lantern landing harder than this breaks
const EDGE_SMASH := 0.8  # m/s, a lantern sliding into the side harder than this breaks
const CAPSIZED := 0.3  # a boat's upright share below which lanterns drop out of it
const FISH_COLORS := [Color(0.65, 0.70, 0.75), Color(0.25, 0.45, 0.50), Color(0.50, 0.45, 0.30), Color(0.15, 0.20, 0.40), Color(0.75, 0.75, 0.80)]

# What a flying thing is over the edge of; a boat is its fleet index.
enum { AIR = -3, SEA, LAND }

static var instance: Items
static var bluesky := false  # how buckets look on this screen; it changes nothing else

# id -> {kind, kg, holder, boat, pos, vel, hook}. holder is a peer id or 0. boat is a fleet index, or -1
# for the world. pos and vel are boat-local on a boat, world otherwise. hook is the index of the boat's
# hook it hangs from, or -1.
var all := {}
var best := []  # [kind, kg] of the heaviest fish landed this run
var next_id := 1
var nodes := {}  # id -> Node3D


func _enter_tree() -> void:
	instance = self
	# Drawn after the players, or whatever they hold trails a frame behind the camera and shudders.
	process_priority = 1


static func title(it: Dictionary) -> String:
	if it.kind >= ROD:
		return GEAR[it.kind][0]
	return "%s, %.1f kg" % [Fish.names[it.kind][0], it.kg]


func set_bluesky(on: bool) -> void:
	bluesky = on
	for id: int in all:
		if all[id].kind == BUCKET:
			nodes[id].queue_free()
			nodes[id] = build(self, BUCKET, all[id].kg)


func held_by(peer: int) -> Dictionary:
	for it: Dictionary in all.values():
		if it.holder == peer:
			return it
	return {}


# -1 with empty hands.
func held_kind(peer: int) -> int:
	return held_by(peer).get("kind", -1)


func world_pos(it: Dictionary) -> Vector3:
	return Boat.fleet[it.boat].to_global(it.pos) if it.boat >= 0 else it.pos


# --- Replication, host to everyone ---

@rpc("authority", "call_local", "reliable")
func put(id: int, kind: int, kg: float, holder: int, boat: int, pos: Vector3, vel: Vector3, hook: int) -> void:
	if kind < ROD and not all.has(id) and (best.is_empty() or kg > best[1]):
		best = [kind, kg]
	all[id] = {kind = kind, kg = kg, holder = holder, boat = boat, pos = pos, vel = vel, hook = hook}
	if not nodes.has(id):
		nodes[id] = build(self, kind, kg)


@rpc("authority", "call_local", "reliable")
func remove(id: int) -> void:
	var it: Dictionary = all.get(id, {})
	# Into the sea, not smashed on a deck that lies below it.
	if it and it.holder == 0 and it.boat == -1 and over(it.pos) in [AIR, SEA] and it.pos.y < Sea.height(it.pos.x, it.pos.z) + 0.4:
		Wash.splash(it.pos, 0.3 + it.kg * 0.02)
	all.erase(id)
	if nodes.has(id):
		nodes[id].queue_free()
		nodes.erase(id)


@rpc("authority", "call_local", "reliable")
func clear() -> void:
	for id: int in all.keys():
		remove(id)
	best = []


@rpc("authority", "call_remote", "reliable")
func set_best(record: Array) -> void:
	best = record


func move(id: int, holder: int, boat: int, pos: Vector3, vel := Vector3.ZERO, hook := -1) -> void:
	var it: Dictionary = all[id]
	put.rpc(id, it.kind, it.kg, holder, boat, pos, vel, hook)


func send_all(peer: int) -> void:
	for id: int in all:
		var it: Dictionary = all[id]
		put.rpc_id(peer, id, it.kind, it.kg, it.holder, it.boat, it.pos, it.vel, it.hook)
	# The record fish may be long gone, so the newcomer cannot work it out from what is left.
	set_best.rpc_id(peer, best)


func spawn(kind: int, kg: float, boat: int, pos: Vector3, hook := -1, holder := 0) -> void:
	put.rpc(next_id, kind, kg, holder, boat, pos, Vector3.ZERO, hook)
	next_id += 1


# Host only: lays out the gear at the start of a run. Nothing replaces what is lost.
func stock() -> void:
	clear.rpc()
	for b in Boat.fleet:
		var gear: Array = b.spec.gear
		for i in gear.size():
			var z := lerpf(0.75, -0.25, (i + 0.5) / gear.size()) * b.deck.half_length
			var x := b.deck.half_beam(z) * (0.6 if i % 2 else -0.6)
			spawn(gear[i], GEAR[gear[i]][1], b.id, Vector3(x, b.deck.floor_y, z))
		for i in b.hooks.size():
			spawn(LANTERN, GEAR[LANTERN][1], b.id, b.hooks[i] + Vector3.DOWN * CORD, i)
	for i in Fleet.DOCK_GEAR.size():
		var kind: int = Fleet.DOCK_GEAR[i]
		spawn(kind, GEAR[kind][1], -1, World.instance.dock_point(6.0 + 4.0 * i, 0.9 if i % 2 else -0.9))


# --- Requests, anyone to the host ---

@rpc("any_peer", "call_local", "reliable")
func take(id: int) -> void:
	var p := Player.caller(self)
	if not p or p.state > Player.ABOARD or held_by(p.peer) or not all.has(id):
		return
	if all[id].holder == 0 and world_pos(all[id]).distance_to(p.feet()) <= REACH:
		move(id, p.peer, -1, p.feet())


func hook_free(b: Boat, hook: int) -> bool:
	return not all.values().any(func(it: Dictionary) -> bool: return it.boat == b.id and it.hook == hook)


# Hangs the lantern in hand on a hook of the boat underfoot.
@rpc("any_peer", "call_local", "reliable")
func hang(hook: int) -> void:
	var p := Player.caller(self)
	var id := held_id(p)
	if id == 0 or all[id].kind != LANTERN or p.state != Player.ABOARD or hook < 0 or hook >= p.boat.hooks.size():
		return
	var at := p.boat.hooks[hook] + Vector3.DOWN * CORD
	if hook_free(p.boat, hook) and at.distance_to(p.pos) <= REACH:
		move(id, 0, p.boat_id, at, Vector3.ZERO, hook)


@rpc("any_peer", "call_local", "reliable")
func throw_held(dir: Vector3) -> void:
	var p := Player.caller(self)
	var id := held_id(p)
	if id == 0 or not dir.is_finite() or dir.is_zero_approx():
		return
	var from := launch(p, all[id].kg, dir.normalized())
	move(id, 0, -1, from[0], from[1])


# [position, velocity] of something leaving a player's right hand. Off to the side, so the arc of a throw
# does not hide behind itself.
func launch(p: Player, kg: float, dir: Vector3) -> Array:
	var vel := dir * THROW * (1.3 if p.stocky else 1.0) / (1.0 + kg / 8.0)
	if p.is_on_boat():
		vel += p.boat.linear_velocity
	return [p.feet() + Vector3.UP * p.eye_height() * 0.85 + dir * 0.3 + dir.cross(Vector3.UP).normalized() * 0.35, vel]


# The way a throw would go, down to where it lands. If that is on a boat, it is drawn as seen from the
# boat, which moves on in the meantime.
func flight(p: Player, kg: float) -> PackedVector3Array:
	var from := launch(p, kg, p.look_dir())
	var tick := 1.0 / Engine.physics_ticks_per_second
	var path := PackedVector3Array()
	for n in range(0, 300, 2):
		var t := n * tick
		var at: Vector3 = from[0] + from[1] * t + Vector3.DOWN * 4.9 * t * (t + tick)
		path.append(at)
		var on := over(at, t)
		if on >= 0:
			for i in path.size():
				path[i] -= Boat.fleet[on].linear_velocity * i * 2.0 * tick
		if on != AIR:
			break
	return path


@rpc("any_peer", "call_local", "reliable")
func put_down() -> void:
	var p := Player.caller(self)
	var id := held_id(p)
	if id == 0:
		return
	var ahead := Vector3.FORWARD.rotated(Vector3.UP, p.yaw) * 0.6
	var at := p.pos + ahead
	if p.is_on_boat() and p.boat.deck.contains(at.x, at.z):
		move(id, 0, p.boat_id, Vector3(at.x, p.boat.deck.floor_y, at.z))
		return
	if p.is_on_boat():
		at = p.boat.to_global(at)
	var ground := World.instance.ground_height(at.x, at.z)
	if absf(ground - at.y) < 0.5:
		move(id, 0, -1, Vector3(at.x, ground, at.z))
	else:
		move(id, 0, -1, at + Vector3.UP * 0.5, Vector3.DOWN * 0.1)


@rpc("any_peer", "call_local", "reliable")
func land_fish(species: int, kg: float) -> void:
	var p := Player.caller(self)
	if not p or p.state > Player.ABOARD or species < 0 or species >= Fish.COUNT or not is_finite(kg):
		return
	var id := held_id(p)
	if id == 0 or all[id].kind != ROD:
		return
	kg = clampf(kg, Fish.kind(species).min, Fish.kind(species).max)
	var floor_y := p.boat.deck.floor_y if p.state == Player.ABOARD else World.instance.ground_height(p.pos.x, p.pos.z)
	move(id, 0, p.boat_id if p.state == Player.ABOARD else -1, Vector3(p.pos.x, floor_y, p.pos.z))
	spawn(species, kg, -1, p.feet(), -1, p.peer)


func held_id(p: Player) -> int:
	if p:
		for id: int in all:
			if all[id].holder == p.peer:
				return id
	return 0


# --- Motion ---

func _physics_process(dt: float) -> void:
	for id: int in all.keys():
		var it: Dictionary = all[id]
		if it.holder != 0:
			if it.kind == LANTERN and Player.all.has(it.holder):
				swing(it, hand(Player.all[it.holder]) * (Vector3.UP * CORD), dt)
			if multiplayer.is_server():
				follow_holder(id, it)
		elif it.boat >= 0:
			slide(id, it, dt)
		elif it.vel != Vector3.ZERO:
			fly(id, it, dt)


func hand(p: Player, body := p.global_transform) -> Transform3D:
	return body * Transform3D(Basis.IDENTITY, p.grip())


# A rod in the hand, pulled down by what is on the line.
func rod(p: Player, body := p.global_transform) -> Transform3D:
	return hand(p, body) * Transform3D(Basis(Vector3.RIGHT, 0.5 - 0.6 * minf(p.tension / Fishing.LINE_LIMIT, 1.0)), Vector3.ZERO)


func tip(p: Player, body := p.global_transform) -> Vector3:
	return rod(p, body) * Vector3(0, 0.03, -1.35)


# A pendulum hung from a hand or a hook: walking, turning, jumping and the boat all set it going. Only for
# show.
func swing(it: Dictionary, grip: Vector3, dt: float) -> void:
	if not it.has("grip") or grip.distance_to(it.grip) > 1.0:
		it.grip = grip
		it.foot = grip + Vector3.DOWN * CORD
		it.pace = Vector3.ZERO
	var moved: Vector3 = grip - it.grip
	it.grip = grip
	if moved.length() > 0.5 * dt:
		it.pace += moved.normalized() * sin(Sea.time * STRIDE) * 0.9 * dt
	it.pace += Vector3.DOWN * 9.8 * dt
	var from: Vector3 = it.foot + moved * CARRY
	it.foot = grip + (from + it.pace * dt - grip).normalized() * CORD
	it.pace = (it.foot - from) / dt * exp(-1.4 * dt)


# What a player holds goes down with them. If they disconnect, it drops where they stood.
func follow_holder(id: int, it: Dictionary) -> void:
	var p: Player = Player.all.get(it.holder)
	if not p:
		move(id, 0, -1, it.pos + Vector3.UP * 0.5, Vector3.DOWN * 0.1)
	elif p.state == Player.DEAD:
		remove.rpc(id)
	else:
		it.pos = p.feet()


func slide(id: int, it: Dictionary, dt: float) -> void:
	var b := Boat.fleet[it.boat]
	if multiplayer.is_server():
		if b.sunk:
			remove.rpc(id)
			return
		if it.kind == LANTERN and b.global_basis.y.y < CAPSIZED:
			go_overboard(id, it, b)
			return
	if it.hook >= 0:
		swing(it, b.to_global(b.hooks[it.hook]), dt)
		return
	var was_moving: bool = it.vel != Vector3.ZERO
	var res := Deck.slide_step(Vector2(it.pos.x, it.pos.z), Vector2(it.vel.x, it.vel.z), b.global_basis, dt)
	it.pos = Vector3(res[0].x, b.deck.floor_y, res[0].y)
	it.vel = Vector3(res[1].x, 0.0, res[1].y)
	var out := not b.deck.contains(it.pos.x, it.pos.z)
	if out and it.kind == LANTERN:
		# The side of the boat stops it, or breaks it.
		var hard: bool = it.vel.length() > EDGE_SMASH
		var edge: Vector2 = b.deck.nearest_edge(it.pos.x, it.pos.z)[0]
		it.pos = Vector3(edge.x, b.deck.floor_y, edge.y)
		it.vel = Vector3.ZERO
		if hard and multiplayer.is_server():
			smash(id, b, it.pos)
		return
	if not multiplayer.is_server():
		return
	if out:
		go_overboard(id, it, b)
	elif was_moving and it.vel == Vector3.ZERO:
		move(id, 0, it.boat, it.pos)


func go_overboard(id: int, it: Dictionary, b: Boat) -> void:
	var at := b.to_global(it.pos)
	# The nudge gets it falling even from a boat that lies still.
	move(id, 0, -1, at, b.point_velocity(at) + b.global_basis * it.vel + Vector3.DOWN * 0.1)


func smash(id: int, b: Boat, at: Vector3) -> void:
	remove.rpc(id)
	b.ignite(at)


func fly(id: int, it: Dictionary, dt: float) -> void:
	it.vel.y -= 9.8 * dt
	it.pos += it.vel * dt
	if not multiplayer.is_server():
		return
	var on := over(it.pos)
	if on >= 0:
		land_aboard(id, it, Boat.fleet[on], Boat.fleet[on].to_local(it.pos))
	elif on == SEA:
		remove.rpc(id)
	elif on == LAND:
		var ground := World.instance.ground_height(it.pos.x, it.pos.z)
		if it.kind == LANTERN and it.vel.length() > SMASH_SPEED:
			if ground == World.PIER_TOP:
				PierFire.instance.light_at(it.pos)
			remove.rpc(id)
		else:
			move(id, 0, -1, Vector3(it.pos.x, ground, it.pos.z))


# What something at a point has come down on. The boats may be taken some seconds further on their way.
func over(p: Vector3, ahead := 0.0) -> int:
	for b in Boat.fleet:
		var l := b.to_local(p - b.linear_velocity * ahead)
		if b.sunk or b.global_basis.y.y < CAPSIZED or not b.deck.contains(l.x, l.z) or l.y > b.deck.gunwale_y or l.y < b.deck.keel_y - 0.3:
			continue
		# Inside the hull: the sea outside may be higher than the deck.
		return b.id if l.y <= b.deck.floor_y else AIR
	var ground := World.instance.ground_height(p.x, p.z)
	if p.y > maxf(ground, Sea.height(p.x, p.z)):
		return AIR
	return SEA if p.y > ground else LAND


func land_aboard(id: int, it: Dictionary, b: Boat, l: Vector3) -> void:
	var hit: Vector3 = it.vel - b.point_velocity(it.pos)
	var at := Vector3(l.x, b.deck.floor_y, l.z)
	if it.kind == LANTERN and hit.length() > SMASH_SPEED:
		smash(id, b, at)
		return
	var skid := b.global_basis.inverse() * hit
	move(id, 0, b.id, at, Vector3(skid.x, 0.0, skid.z))


# --- Drawing ---

static func build(parent: Node, kind: int, kg: float) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	var b := Blocks.new(kind + 1)
	match kind:
		ROD:
			b.lay(Vector3(0.045, 0.045, 0.8), Vector3(0, 0.02, -0.1), Color(0.35, 0.22, 0.12))
			b.lay(Vector3(0.03, 0.03, 0.9), Vector3(0, 0.03, -0.9), Color(0.48, 0.34, 0.18))
			b.lay(Vector3(0.08, 0.09, 0.09), Vector3(0, -0.03, 0.1), Color(0.3, 0.3, 0.32))
		BUCKET when bluesky:
			lay_bluesky(b)
		BUCKET:
			var tin := Color(0.47, 0.49, 0.52)
			for turn in 4:
				var facing := Basis(Vector3.UP, turn * PI / 2.0)
				b.lay(Vector3(0.27, 0.26, 0.025), facing * Vector3(0, 0.13, 0.13), tin, facing)
			b.lay(Vector3(0.25, 0.02, 0.25), Vector3(0, 0.02, 0), tin.darkened(0.3))
		LANTERN:
			for y in [0.025, 0.275]:
				b.lay(Vector3(0.17, 0.05, 0.17), Vector3(0, y, 0), Color(0.15, 0.15, 0.15))
			b.lay(Vector3(0.05, 0.05, 0.05), Vector3(0, 0.32, 0), Color(0.15, 0.15, 0.15))
			var glass := Greybox.add(node, Greybox.box(Vector3(0.11, 0.2, 0.11)), Color(1.0, 0.75, 0.35), Vector3(0, 0.15, 0))
			glass.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.68, 0.35)
			light.light_energy = 2.5
			light.omni_range = 11.0
			light.position.y = 0.5
			node.add_child(light)
		_:
			var long := Fish.length(kg)
			var skin: Color = FISH_COLORS[kind % FISH_COLORS.size()]
			b.lay(Vector3(0.75, 0.2, 0.14) * long, Vector3(-0.075, 0.1, 0) * long, skin, Basis.IDENTITY, 0.0)
			b.lay(Vector3(0.18, 0.29, 0.05) * long, Vector3(0.36, 0.145, 0) * long, skin.darkened(0.2), Basis.IDENTITY, 0.0)
			b.lay(Vector3(0.61, 0.06, 0.15) * long, Vector3(-0.13, 0.035, 0) * long, skin.lightened(0.5), Basis.IDENTITY, 0.0)
			b.lay(Vector3(0.05, 0.05, 0.16) * long, Vector3(-0.36, 0.14, 0) * long, Color(0.05, 0.05, 0.05), Basis.IDENTITY, 0.0)
	b.build(node)
	return node


# The one from multipail.com: a flat edge to sweep into, a spout across from it, marks up the side.
static func lay_bluesky(b: Blocks) -> void:
	var blue := Color(0.06, 0.38, 0.86)
	var wire := Color(0.6, 0.62, 0.65)
	for strip: Vector3 in [Vector3(0.28, 0.19, 0.025), Vector3(0.18, 0.04, -0.09), Vector3(0.08, 0.03, -0.125)]:
		b.lay(Vector3(strip.x, 0.02, strip.y), Vector3(0, 0.02, strip.z), blue.darkened(0.35), Basis.IDENTITY, 0.0)
	# [middle of a wall, its width, the way it faces]
	for wall: Array in [[Vector2(0, 0.12), 0.3, 0.0], [Vector2(-0.14, 0.03), 0.18, PI / 2.0], [Vector2(0.14, 0.03), 0.18, PI / 2.0],
			[Vector2(-0.075, -0.12), 0.21, PI / 5.0], [Vector2(0.075, -0.12), 0.21, -PI / 5.0]]:
		var facing := Basis(Vector3.UP, wall[2])
		b.lay(Vector3(wall[1], 0.3, 0.02), Vector3(wall[0].x, 0.16, wall[0].y), blue, facing, 0.0)
		for rim: Vector2 in [Vector2(0.305, 0.045), Vector2(0.24, 0.035)]:
			b.lay(Vector3(wall[1] + 0.025, 0.02, rim.y), Vector3(wall[0].x, rim.x, wall[0].y), blue.lightened(0.18), facing, 0.0)
	for i in 5:
		b.lay(Vector3(0.004, 0.006, 0.05 if i % 2 else 0.03), Vector3(0.152, 0.06 + 0.035 * i, 0.07), Color.WHITE, Basis.IDENTITY, 0.0)
	for side: float in [-1.0, 1.0]:
		var bend: Array[Vector3] = [Vector3(side * 0.17, 0.22, 0.03), Vector3(side * 0.17, 0.13, -0.12), Vector3(side * 0.06, 0.1, -0.23)]
		for i in 2:
			var run := bend[i + 1] - bend[i]
			b.lay(Vector3(0.01, 0.01, run.length()), bend[i] + run / 2.0, wire, Basis.looking_at(run), 0.0)
	b.lay(Vector3(0.12, 0.03, 0.03), Vector3(0, 0.1, -0.23), Color(0.95, 0.95, 0.93), Basis.IDENTITY, 0.0)


# A swinging lantern, hung from where its hand or hook is now.
func dangle(it: Dictionary, grip: Vector3, heading: float) -> Transform3D:
	var down: Vector3 = (it.foot - it.grip).normalized()
	return Transform3D(Basis(Quaternion(Vector3.DOWN, down)) * Basis(Vector3.UP, heading), grip + down * CORD)


func carry_fish(p: Player, kg: float) -> Transform3D:
	var long := Fish.length(kg)
	if p.camera and p.camera.current:
		var distance := maxf(0.5, long * 0.62)
		var at := Vector3(0.18, -0.44 * distance - 0.1 * long, -distance)
		# Keep the same apparent size close to the eye, clear of the deck.
		return p.camera.global_transform * Transform3D(Basis(Vector3.BACK, 0.08), at).scaled(Vector3.ONE * (0.44 / distance))
	var grip := Vector3(-0.175 if kg > 5.0 else 0.0, 0.05 - long * 0.08, 0.025)
	return hand(p) * Transform3D(Basis(Vector3.BACK, 0.08), grip)


func _process(_delta: float) -> void:
	for id: int in all:
		var it: Dictionary = all[id]
		var node: Node3D = nodes[id]
		if it.holder != 0:
			var p: Player = Player.all.get(it.holder)
			if p and it.has("grip"):
				node.global_transform = dangle(it, hand(p) * (Vector3.UP * CORD), p.global_rotation.y)
			elif p and it.kind < ROD:
				node.global_transform = carry_fish(p, it.kg)
			elif p:
				node.global_transform = rod(p) if it.kind == ROD else hand(p)
		elif it.hook >= 0 and it.has("grip"):
			var b := Boat.fleet[it.boat]
			node.global_transform = dangle(it, b.to_global(b.hooks[it.hook]), b.global_rotation.y)
		elif it.boat >= 0:
			node.global_transform = Boat.fleet[it.boat].global_transform * Transform3D(Basis.IDENTITY, it.pos)
		else:
			var tumble := Basis(Vector3.RIGHT, Sea.time * 9.0) if it.vel != Vector3.ZERO else Basis.IDENTITY
			node.global_transform = Transform3D(tumble, it.pos)

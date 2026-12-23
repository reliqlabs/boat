extends Node

# Plays a fixed 40 s: a fleet in waves and wind with sails up, collisions, thrown gear, fire, a storm and a player
# on scripted keys. tests/run.sh compares the printed hash between processes and frame rates. Two runs in one
# process can differ once hulls touch, because Jolt orders contacts by body ids and reuses freed ones.

const TICKS := 2400
const KEYS := {  # tick: [key, pressed]
	30: [KEY_W, true], 80: [KEY_SPACE, true], 84: [KEY_SPACE, false], 150: [KEY_D, true], 190: [KEY_D, false],
	260: [KEY_SPACE, true], 264: [KEY_SPACE, false], 420: [KEY_W, false],
}

var world: World
var items: Items
var player: Player


func _ready() -> void:
	print("replay %s" % await play())
	get_tree().quit()


func play() -> String:
	# Start on a tick boundary, so both runs step the new world the same number of times.
	await get_tree().physics_frame
	seed(99)
	Sea.time = 0.0
	Sea.configure(42)
	world = World.new()
	add_child(world)
	world.generate(42)
	for berth: Array in Fleet.BERTHS:
		var b := Boat.new(berth[0])
		add_child(b)
		b.reset(world.berth(berth[1], berth[2], b.spec.beam))
	items = Items.new()
	add_child(items)
	items.stock()
	var pier_fire := PierFire.new()
	add_child(pier_fire)
	pier_fire.reset()
	player = Player.new()
	player.name = "1"
	add_child(player)
	player.pos = world.dock_point(13.0, 0.0)
	var trace := HashingContext.new()
	trace.start(HashingContext.HASH_SHA256)
	for tick in TICKS:
		await get_tree().physics_frame
		script_events(tick)
		if tick % 20 == 0:
			trace.update(var_to_bytes(snapshot()))
	return trace.finish().hex_encode()


func script_events(tick: int) -> void:
	if KEYS.has(tick):
		var e := InputEventKey.new()
		e.physical_keycode = KEYS[tick][0]
		e.pressed = KEYS[tick][1]
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	if tick == 200:
		for b in Boat.fleet:
			b.hoist_targets.fill(1.0)
	if tick == 500:
		Boat.fleet[1].cast_off()
		Boat.fleet[5].cast_off()
		Boat.fleet[4].ignite(Vector3.ZERO)
		PierFire.instance.light_at(world.dock_point(12.0, 0.0))
	if tick == 1200:
		Sea.storm_override = 0.95
	if tick == 600:
		for id: int in items.all.keys():
			if items.all[id].boat == -1:
				items.move(id, 0, -1, items.all[id].pos + Vector3.UP, Vector3(randf_range(-4, 4), 3, randf_range(-4, 4)))


func snapshot() -> Array:
	var state := [Sea.time, player.state, player.pos, player.yaw, player.vy, PierFire.instance.packed]
	for b in Boat.fleet:
		state.append_array([b.global_transform, b.linear_velocity, b.angular_velocity, b.bilge, b.burnt, b.sail_burnt, b.rudder, b.angles, b.gaps, b.downed, b.parted])
	for id: int in items.all:
		state.append_array([id, items.all[id].boat, items.all[id].pos])
	return state

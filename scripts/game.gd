class_name Game extends Node3D

const SMOKE_TIMEOUT := 20.0

var run_seed := 0
var run_id := 0
var world := World.new()
var boat := Boat.new()
var players := Node3D.new()
var spawner := MultiplayerSpawner.new()
var smoke_t := 0.0


func _ready() -> void:
	# Every networked node must exist before the peer opens, or a joining client drops the host's packets.
	add_named(world, "World")
	add_named(boat, "Boat")
	add_named(players, "Players")
	spawner.spawn_path = ^"../Players"
	spawner.spawn_function = _spawn_player
	add_named(spawner, "Spawner")
	add_named(Water.new(), "Water")
	build_sky()
	var smoke := OS.get_cmdline_user_args().has("--smoke")
	set_process(smoke)

	if not Net.open():
		return
	add_named(HUD.new(), "HUD")
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_left)
		start_run(randi(), 1)
		spawner.spawn(1)
	else:
		boat.follow_host()
		multiplayer.connected_to_server.connect(_on_connected)
		multiplayer.connection_failed.connect(_on_lost.bind("Could not reach the host"))
		multiplayer.server_disconnected.connect(_on_lost.bind("Host left"))


func add_named(node: Node, node_name: String) -> void:
	node.name = node_name
	add_child(node)


func build_sky() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.68)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.7)
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	env.fog_density = 0.0018
	var sky := WorldEnvironment.new()
	sky.environment = env
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)


# Only runs with --smoke.
func _process(delta: float) -> void:
	smoke_t += delta
	if Player.mine and boat.net_pos != Vector3.ZERO:
		print("SMOKE OK")
		get_tree().quit(0)
	elif smoke_t > SMOKE_TIMEOUT:
		print("SMOKE FAILED: player %s, boat at %s" % [Player.mine, boat.net_pos])
		get_tree().quit(1)


func _physics_process(_dt: float) -> void:
	if multiplayer.is_server():
		boat.drop_absent_crew()


func _spawn_player(id: int) -> Node:
	var p := Player.new()
	p.name = str(id)
	return p


func _on_peer_left(id: int) -> void:
	boat.release_fish(id)
	var p := players.get_node_or_null(str(id))
	if p:
		p.free()


func _on_connected() -> void:
	hello.rpc_id(1)


func _on_lost(why: String) -> void:
	Net.last_error = why
	Net.leave()


@rpc("any_peer", "call_remote", "reliable")
func hello() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has_node(str(id)):
		return
	start_run.rpc_id(id, run_seed, run_id)
	spawner.spawn(id)


@rpc("authority", "call_local", "reliable")
func start_run(new_seed: int, id: int) -> void:
	run_seed = new_seed
	run_id = id
	Sea.configure(run_seed)
	world.generate(run_seed)
	if multiplayer.is_server():
		Sea.time = 0.0
		boat.reset(world.start_transform(), world.islands[0].bollard)
	# Clients would otherwise be thrown off the new boat until the next sync clears this.
	boat.sunk = false
	if Player.mine:
		Player.mine.respawn_aboard()


# Host only.
func new_run() -> void:
	start_run.rpc(randi(), run_id + 1)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and event.physical_keycode == KEY_N and boat.sunk and multiplayer.is_server():
		new_run()

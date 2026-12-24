class_name Game extends Node3D

const SMOKE_TIMEOUT := 20.0

var run_seed := 0
var run_id := 0
var world := World.new()
var boats: Array[Boat] = []
var items := Items.new()
var pier_fire := PierFire.new()
var weather := Weather.new()
var players := Node3D.new()
var spawner := MultiplayerSpawner.new()
var smoke_t := 0.0
var server_only := OS.get_cmdline_user_args().has("--server")
# Peer id of who may start a new sea at any time: the host, or on a server whoever has been there longest.
var captain := 1
# Replicated by SyncSea; waves, wind and the sun all follow it.
var sea_time: float:
	get:
		return Sea.time
	set(value):
		# Small steps, or the great seas would jump under a guest's boat.
		if not is_multiplayer_authority():
			Sea.time = value if absf(Sea.time - value) > 0.25 else lerpf(Sea.time, value, 0.2)


func _ready() -> void:
	# Every networked node must exist before the peer opens, or a joining client drops the host's packets.
	add_named(world, "World")
	for i in Fleet.BERTHS.size():
		boats.append(Boat.new(Fleet.BERTHS[i][0]))
		add_named(boats[i], "Boat%d" % i)
	add_named(items, "Items")
	add_named(pier_fire, "PierFire")
	add_named(players, "Players")
	spawner.spawn_path = ^"../Players"
	spawner.spawn_function = _spawn_player
	add_named(spawner, "Spawner")
	add_child(Sync.make("SyncSea", 0.5, ["sea_time", "captain"]))
	add_named(Water.new(), "Water")
	add_named(DayCycle.new(), "DayCycle")
	add_named(weather, "Weather")
	add_named(Leaves.new(), "Leaves")
	add_named(SeaLife.new(), "SeaLife")
	add_named(Whale.new(), "Whale")
	add_named(Wash.new(), "Wash")
	var smoke := OS.get_cmdline_user_args().has("--smoke")
	set_process(smoke)

	if not Net.open():
		return
	if not server_only:
		add_named(HUD.new(), "HUD")
	if OS.get_cmdline_user_args().has("--agent"):
		add_named(AgentPort.new(), "AgentPort")
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_left)
		start_run(first_seed(), 1)
		if server_only:
			muster()
		else:
			spawner.spawn(1)
	else:
		for b in boats:
			b.follow_host()
		multiplayer.connected_to_server.connect(_on_connected)
		multiplayer.connection_failed.connect(_on_lost.bind("nobody there."))
		multiplayer.server_disconnected.connect(_on_lost.bind("the host left."))


func add_named(node: Node, node_name: String) -> void:
	node.name = node_name
	add_child(node)


# Only runs with --smoke.
func _process(delta: float) -> void:
	smoke_t += delta
	if Player.mine and boats[-1].net_pos != Vector3.ZERO and items.all:
		print("SMOKE OK")
		get_tree().quit(0)
	elif smoke_t > SMOKE_TIMEOUT:
		print("SMOKE FAILED: player %s, boat at %s, %d items" % [Player.mine, boats[-1].net_pos, items.all.size()])
		get_tree().quit(1)


func _physics_process(_dt: float) -> void:
	if multiplayer.is_server():
		for b in boats:
			b.drop_absent_crew()


# --seed <n> replays a sea.
func first_seed() -> int:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--seed")
	return args[at + 1].to_int() if at >= 0 and at + 1 < args.size() else randi()


# --storm starts as the first thunderstorm rolls in.
func storm_time() -> float:
	var t := 0.0
	while Sea.storm_at(t) < 0.35 or Sea.storm_at(t + 60.0) < 0.95:
		t += 5.0
	return t


func _spawn_player(id: int) -> Node:
	# --agent hands this game's own player to a program.
	var by_agent := id == multiplayer.get_unique_id() and OS.get_cmdline_user_args().has("--agent")
	var p: Player = Sailor.new() if by_agent else Player.new()
	p.name = str(id)
	return p


func _on_peer_left(id: int) -> void:
	var p := players.get_node_or_null(str(id))
	if p:
		p.free()
	muster()


# On a server, the longest there is captain, and the sea rests while nobody is.
func muster() -> void:
	if server_only:
		captain = players.get_child(0).name.to_int() if players.get_child_count() > 0 else 0
		get_tree().paused = captain == 0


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
	items.send_all(id)
	if pier_fire.lit:
		pier_fire.catch_up.rpc_id(id, pier_fire.packed)
	spawner.spawn(id)
	muster()


@rpc("authority", "call_local", "reliable")
func start_run(new_seed: int, id: int) -> void:
	run_seed = new_seed
	run_id = id
	# All chance in a run flows from its seed, so the same inputs replay it exactly.
	seed(hash([run_seed, multiplayer.get_unique_id()]))
	Sea.configure(run_seed)
	Fish.names = Fish.names_in(run_seed)
	world.generate(run_seed)
	pier_fire.reset()
	weather.reset()
	if multiplayer.is_server():
		Sea.time = storm_time() if OS.get_cmdline_user_args().has("--storm") else 0.0
		for i in boats.size():
			boats[i].reset(world.berth(Fleet.BERTHS[i][1], Fleet.BERTHS[i][2], boats[i].spec.beam))
		items.stock()
	for b in boats:
		b.sunk = false  # on clients, the next sync is too late for whoever boards at once
	if Player.mine:
		Player.mine.respawn()


func all_sunk() -> bool:
	return boats.all(func(b: Boat) -> bool: return b.sunk)


@rpc("any_peer", "call_local", "reliable")
func ask_new_sea() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if (id if id != 0 else 1) == captain or all_sunk():
		start_run.rpc(randi(), run_id + 1)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_pressed() and Pad.key_of(event) == KEY_N and all_sunk():
		ask_new_sea.rpc_id(1)

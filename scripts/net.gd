extends Node

# Steam is only reached dynamically, so the project still parses without the GodotSteam addon.

const APP_ID := 480
const PORT := 24565
const MAX_PLAYERS := 12
const FRIENDS_ONLY := 1
const STEAM_OK := 1  # k_EResultOK, also k_EChatRoomEnterResponseSuccess

var steam: Object = null  # set only when Steam is running and init succeeded
var lobby_id := 0
var pending := {}  # {mode: "host" | "join", transport: "enet" | "steam", address: String}
var last_error := ""
var given: Array[int] = []  # gamepads that play in another window
var direct: ENetMultiplayerPeer  # the host's way in for guests without Steam


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_crew_changed.unbind(1))
	multiplayer.peer_disconnected.connect(_on_crew_changed.unbind(1))
	var args := OS.get_cmdline_user_args()
	if args.has("--pad"):
		# The window beside this one already speaks for the account and the loudspeakers.
		AudioServer.set_bus_mute(0, true)
		get_window().unfocusable = true
	elif DisplayServer.get_name() != "headless" and Engine.has_singleton("Steam"):
		start_steam()
	var join_at := args.find("--join")
	# --server hosts without a player of its own.
	if args.has("--host") or args.has("--server"):
		host_enet.call_deferred()
	elif join_at >= 0 and join_at + 1 < args.size():
		join_enet.call_deferred(args[join_at + 1])


# ENet answers a ping spike by dropping unreliable packets for seconds, and loading the world is such a
# spike. Without this, the host can miss a new player's first moves.
func _on_direct_join(id: int) -> void:
	direct.get_peer(id).throttle_configure(5000, 32, 0)


# Steam and direct guests share the same seats.
func _on_crew_changed() -> void:
	if not multiplayer.is_server():
		return
	var full := multiplayer.get_peers().size() >= MAX_PLAYERS - 1
	multiplayer.multiplayer_peer.refuse_new_connections = full
	if lobby_id != 0:
		steam.setLobbyJoinable(lobby_id, not full)


func start_steam() -> void:
	var s := Engine.get_singleton("Steam")
	var result: Dictionary = s.steamInitEx(APP_ID, true)
	if result.status != 0:
		print("Steam unavailable: ", result.verbal)
		return
	steam = s
	steam.lobby_created.connect(_on_lobby_created)
	steam.lobby_joined.connect(_on_lobby_joined)
	steam.join_requested.connect(func(id: int, _friend: int) -> void: join_steam(id))
	# Steam passes this when a friend accepts an invite while the game is closed.
	var args := OS.get_cmdline_args()
	var at := args.find("+connect_lobby")
	if at >= 0 and at + 1 < args.size():
		join_steam(args[at + 1].to_int())


func host_enet() -> void:
	enter({mode = "host", transport = "enet"})


func join_enet(address: String) -> void:
	enter({mode = "join", transport = "enet", address = address})


func host_steam() -> void:
	steam.createLobby(FRIENDS_ONLY, MAX_PLAYERS)


func join_steam(id: int) -> void:
	close()
	steam.joinLobby(id)


func _on_lobby_created(result: int, id: int) -> void:
	if result != STEAM_OK:
		last_error = "steam won't open a lobby (%d)." % result
		return
	lobby_id = id
	enter({mode = "host", transport = "steam"})


func _on_lobby_joined(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if steam.getLobbyOwner(id) == steam.getSteamID():
		return
	if response != STEAM_OK:
		last_error = "can't join that lobby (%d)." % response
		leave()
		return
	lobby_id = id
	enter({mode = "join", transport = "steam"})


func enter(how: Dictionary) -> void:
	pending = how
	last_error = ""
	get_tree().change_scene_to_file("res://scenes/game.tscn")


# Called by Game once its children exist. Returns false if it could not start.
func open() -> bool:
	var hosting: bool = pending.mode == "host"
	var steam_peer: MultiplayerPeer = ClassDB.instantiate("SteamMultiplayerPeer") if pending.transport == "steam" else null
	var enet := ENetMultiplayerPeer.new()
	var peer: MultiplayerPeer = steam_peer if steam_peer else enet
	var err: int
	if hosting:
		err = enet.create_server(PORT, MAX_PLAYERS - 1)
		enet.peer_connected.connect(_on_direct_join)
		if steam_peer:
			# If the port is taken, friends can still come in through Steam.
			if err == OK:
				var both := MultiPeer.new()
				both.add(steam_peer)
				both.add(enet)
				peer = both
			err = steam_peer.call("create_host", 0)
	elif steam_peer:
		err = steam_peer.call("create_client", steam.getLobbyOwner(lobby_id), 0)
	else:
		err = enet.create_client(pending.address, PORT)
	if err != OK:
		last_error = "can't %s. %s." % [pending.mode, error_string(err).to_lower()]
		leave.call_deferred()
		return false
	direct = enet
	multiplayer.multiplayer_peer = peer
	return true


func close() -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if lobby_id != 0:
		steam.leaveLobby(lobby_id)
		lobby_id = 0


func leave() -> void:
	close()
	if Pad.second:
		get_tree().quit()
		return
	get_tree().change_scene_to_file.call_deferred("res://scenes/menu.tscn")


# A gamepad nobody plays with yet, or -1.
func free_pad() -> int:
	for pad in Input.get_connected_joypads():
		if pad not in given and not (pad == Pad.index and Pad.used):
			return pad
	return -1


# Where another window on this computer can join this same game, or "". Guests who came through Steam know no
# address, and a Steam host whose port was taken would send people to whoever took it.
func address_here() -> String:
	if multiplayer.is_server():
		return "127.0.0.1" if direct and direct.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else ""
	return pending.get("address", "")


# Opens a window beside this one for somebody else at this computer, who plays with that gamepad.
func add_window(pad: int) -> void:
	var address := address_here()
	if pad < 0 or address == "":
		return
	given.append(pad)
	if not Pad.used:
		Pad.index = -1
	var room := DisplayServer.screen_get_usable_rect(get_window().current_screen)
	var half := Vector2i(room.size.x / 2, mini(room.size.y - 40, room.size.x * 9 / 32))
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = half
	get_window().position = room.position + Vector2i(0, 40)
	var args := PackedStringArray(["--resolution", "%dx%d" % [half.x, half.y], "--position", "%d,%d" % [room.position.x + half.x, room.position.y + 40]])
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", "--join", address, "--pad", str(pad)])
	OS.create_instance(args)


func invite() -> void:
	steam.activateGameOverlayInviteDialog(lobby_id)

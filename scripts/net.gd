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
var direct: ENetMultiplayerPeer  # the host's way in for guests without Steam


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_crew_changed.unbind(1))
	multiplayer.peer_disconnected.connect(_on_crew_changed.unbind(1))
	if DisplayServer.get_name() != "headless" and Engine.has_singleton("Steam"):
		start_steam()
	var args := OS.get_cmdline_user_args()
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
	get_tree().change_scene_to_file.call_deferred("res://scenes/menu.tscn")


func invite() -> void:
	steam.activateGameOverlayInviteDialog(lobby_id)

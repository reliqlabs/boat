class_name MultiPeer extends MultiplayerPeerExtension

# One host with several ways in, each a server of its own kind. Guests connect to their kind directly.

var ways: Array[MultiplayerPeer] = []
var home := {}  # guest's peer id -> index of the way it came in
var target := 0
var channel := 0
var mode := TRANSFER_MODE_RELIABLE
var full := false
var inbox: Array[Array] = []  # [sender, channel, mode, bytes]


func add(way: MultiplayerPeer) -> void:
	way.peer_connected.connect(_on_joined.bind(ways.size()))
	way.peer_disconnected.connect(_on_left.bind(ways.size()))
	ways.append(way)


# A guest picks its own id. One that comes in as somebody already aboard must not take their place.
func _on_joined(id: int, way: int) -> void:
	if full or home.has(id):
		ways[way].disconnect_peer(id, true)
		return
	home[id] = way
	peer_connected.emit(id)


func _on_left(id: int, way: int) -> void:
	if home.get(id) == way:
		home.erase(id)
		peer_disconnected.emit(id)


func _poll() -> void:
	for i in ways.size():
		var way := ways[i]
		way.poll()
		while way.get_available_packet_count() > 0:
			var from := way.get_packet_peer()
			var packet := [from, way.get_packet_channel(), way.get_packet_mode(), way.get_packet()]
			if home.get(from) == i:
				inbox.append(packet)


func _get_available_packet_count() -> int:
	return inbox.size()


func _get_packet_peer() -> int:
	return inbox[0][0]


func _get_packet_channel() -> int:
	return inbox[0][1]


func _get_packet_mode() -> TransferMode:
	return inbox[0][2]


func _get_packet_script() -> PackedByteArray:
	return inbox.pop_front()[3]


func _put_packet_script(buffer: PackedByteArray) -> Error:
	var result := OK
	for i in ways.size():
		if not home.values().has(i) or (target > 0 and home.get(target) != i):
			continue
		var way := ways[i]
		way.transfer_channel = channel
		way.transfer_mode = mode
		# A negative target means everyone but that guest, whom the other ways do not know.
		way.set_target_peer(target if home.get(absi(target)) == i else 0)
		var sent := way.put_packet(buffer)
		if sent != OK:
			result = sent
	return result


func _set_target_peer(id: int) -> void:
	target = id


func _set_transfer_channel(value: int) -> void:
	channel = value


func _get_transfer_channel() -> int:
	return channel


func _set_transfer_mode(value: TransferMode) -> void:
	mode = value


func _get_transfer_mode() -> TransferMode:
	return mode


func _get_max_packet_size() -> int:
	return ways.map(func(way: MultiplayerPeer) -> int: return way.get_max_packet_size()).min()


func _set_refuse_new_connections(enable: bool) -> void:
	full = enable
	for way in ways:
		way.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return full


func _disconnect_peer(id: int, force: bool) -> void:
	if home.has(id):
		ways[home[id]].disconnect_peer(id, force)
		if force:
			home.erase(id)


func _close() -> void:
	for way in ways:
		way.close()
	ways.clear()
	home.clear()
	inbox.clear()


func _get_connection_status() -> ConnectionStatus:
	return CONNECTION_DISCONNECTED if ways.is_empty() else CONNECTION_CONNECTED


func _get_unique_id() -> int:
	return TARGET_PEER_SERVER


func _is_server() -> bool:
	return true


# Without this, guests would never hear of each other.
func _is_server_relay_supported() -> bool:
	return true

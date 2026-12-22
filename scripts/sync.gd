class_name Sync

# A synchronizer that replicates the given properties of its parent.
static func make(node_name: String, interval: float, properties: Array[String]) -> MultiplayerSynchronizer:
	var config := SceneReplicationConfig.new()
	for p in properties:
		config.add_property(NodePath(".:" + p))
	var sync := MultiplayerSynchronizer.new()
	sync.name = node_name
	sync.replication_interval = interval
	sync.replication_config = config
	return sync

class_name Player extends Node3D

enum { WORLD, ABOARD, CLIMB, DEAD }
const MASS := 75.0

var state := ABOARD
var pos := Vector3.ZERO  # feet; boat-local when ABOARD or CLIMB, world otherwise
var yaw := 0.0  # relative to the boat when ABOARD or CLIMB, world otherwise
var pitch := 0.0
var crouch := false
var tool := 0  # 0 hands, 1 rod, 2 bucket
var bobber := Vector3.INF  # world; INF means no line out
var tension := 0.0  # N
var display_name := ""


func _enter_tree() -> void:
	set_multiplayer_authority(name.to_int())
	add_to_group("players")

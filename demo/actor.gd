class_name Actor extends Player

# A crew member who takes direction instead of a keyboard. Everything else about them is the real game.

var walk := Vector2.ZERO  # up to length 1, in the (x, z) of whatever they stand on; on a boat (0, -1) is to the bow
var keys := {}  # Key -> true while held, e.g. keys[KEY_E] = true to climb, KEY_CTRL to crouch
var mouse := false


func key(code: Key) -> bool:
	return keys.has(code)


func clicking() -> bool:
	return mouse


func cancelling() -> bool:
	return false


func move_dir() -> Vector2:
	return walk.limit_length()


func _unhandled_input(_event: InputEvent) -> void:
	pass

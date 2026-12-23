class_name Pad

# A gamepad in place of keyboard and mouse. Its buttons stand for keys, so the rest of the game only knows keys.

const BUTTONS := {
	JOY_BUTTON_A: KEY_SPACE, JOY_BUTTON_B: KEY_CTRL, JOY_BUTTON_X: KEY_E, JOY_BUTTON_Y: KEY_R,
	JOY_BUTTON_LEFT_SHOULDER: KEY_Q, JOY_BUTTON_RIGHT_SHOULDER: KEY_G, JOY_BUTTON_DPAD_UP: KEY_F, JOY_BUTTON_BACK: KEY_N,
}
const HELP := "left stick  move\nright stick  look\nb  crouch\na  jump\nx  use\ny  reef, at a halyard\nrb  hold, throw\nlb  put down\nrt  use, point\nstart  menu"
const DEAD := 0.18
# What the game writes for keys, longest first, and what that is on a pad.
const WORDS := [["right click", "lt"], ["click", "rt"], ["a d", "stick"], ["w", "up"], ["s", "down"], ["e", "x"], ["r", "y"], ["n", "back"]]

static var index := 0  # which gamepad this window listens to, or -1
static var used := false  # the last thing touched was the pad
static var second := false  # this window was opened beside another, for a pad alone
static var swaps: Array[Array] = []  # WORDS as [RegEx, word]


static func _static_init() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--pad")
	if args.has("--agent"):
		index = -1
	elif at >= 0:
		# Two people at one computer: only one window has the focus, but each has its own pad.
		index = args[at + 1].to_int() if at + 1 < args.size() else 0
		used = true
		second = true
	Input.ignore_joypad_on_unfocused_application = at < 0
	for pair: Array in WORDS:
		swaps.append([RegEx.create_from_string("(?<!')\\b%s\\b" % pair[0]), pair[1]])


static func held(code: Key) -> bool:
	var button: Variant = BUTTONS.find_key(code)
	return index >= 0 and button != null and Input.is_joy_button_pressed(index, button)


static func pulled(trigger: JoyAxis) -> bool:
	return index >= 0 and Input.get_joy_axis(index, trigger) > 0.5


# The mouse belongs to whoever plays in the other window.
static func grab_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if second else Input.MOUSE_MODE_CAPTURED


# A stick's (right, back), each -1 to 1 and 0 near the middle.
static func stick(x: JoyAxis, y: JoyAxis) -> Vector2:
	if index < 0:
		return Vector2.ZERO
	var at := Vector2(Input.get_joy_axis(index, x), Input.get_joy_axis(index, y))
	return at.normalized() * clampf(inverse_lerp(DEAD, 0.95, at.length()), 0.0, 1.0)


# The key an event stands for, or KEY_NONE.
static func key_of(event: InputEvent) -> Key:
	if event is InputEventKey:
		return event.physical_keycode if not event.echo else KEY_NONE
	if event is InputEventJoypadButton and event.device == index:
		return BUTTONS.get(event.button_index, KEY_NONE)
	return KEY_NONE


static func notice(event: InputEvent) -> void:
	if second:
		return
	if event is InputEventKey or event is InputEventMouse:
		used = false
	elif event.device == index and (event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5)):
		used = true


# Advice in the words of whatever is in the player's hands.
static func words(text: String) -> String:
	if used:
		for swap in swaps:
			text = swap[0].sub(text, swap[1], true)
	return text

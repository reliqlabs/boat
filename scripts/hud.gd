class_name HUD extends CanvasLayer

const KEYS := "WASD  move\nMouse  look\nCtrl  crouch\nSpace  jump\nE  use / pick up / climb\nG  throw\nQ  put down\nEsc  menu"
const HOW_TO := {
	Items.ROD: "Left mouse: hold to cast, click on \"!\", hold to reel. Right mouse: cancel",
	Items.BUCKET: "Left mouse: bail water or douse fire",
	Items.LANTERN: "Lights the dark. Smashes and burns if thrown",
}

var game: Game
var tint := ColorRect.new()
var dot := ColorRect.new()
var prompt := Label.new()
var hands := Label.new()
var bite := Label.new()
var tension := ProgressBar.new()
var info := Label.new()
var keys := Label.new()
var status := Label.new()
var panel := PanelContainer.new()


func _ready() -> void:
	game = get_parent()
	tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tint)
	dot.color = Color(1, 1, 1, 0.6)
	dot.size = Vector2(3, 3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dot)
	add_label(prompt, 0.62, 14)
	add_label(hands, 0.89, 12)
	add_label(bite, 0.38, 48)
	bite.text = "!"
	add_label(status, 0.25, 18)
	info.position = Vector2(8, 6)
	info.add_theme_font_size_override("font_size", 12)
	add_child(info)
	keys.text = KEYS
	keys.modulate.a = 0.75
	keys.add_theme_font_size_override("font_size", 11)
	keys.grow_vertical = Control.GROW_DIRECTION_BEGIN
	keys.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	add_child(keys)
	tension.max_value = Fishing.LINE_LIMIT
	tension.show_percentage = false
	tension.anchor_left = 0.35
	tension.anchor_right = 0.65
	tension.anchor_top = 0.72
	tension.anchor_bottom = 0.74
	add_child(tension)
	build_panel()


# A centred line of text at a fraction of the screen height.
func add_label(label: Label, height: float, size: int) -> void:
	label.anchor_right = 1.0
	label.anchor_top = height
	label.anchor_bottom = height
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	add_child(label)


func build_panel() -> void:
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.visible = false
	add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 180
	panel.add_child(box)
	add_button(box, "Resume", toggle_pause)
	if Net.steam and Net.lobby_id != 0:
		add_button(box, "Invite friends", Net.invite)
	if multiplayer.is_server():
		add_button(box, "New sea", func() -> void:
			game.new_run()
			toggle_pause())
	add_button(box, "Leave", Net.leave)
	add_button(box, "Quit", get_tree().quit)


func add_button(box: Container, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	box.add_child(button)


func toggle_pause() -> void:
	panel.visible = not panel.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if panel.visible else Input.MOUSE_MODE_CAPTURED
	if Player.mine:
		Player.mine.paused = panel.visible


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		toggle_pause()


func _process(_delta: float) -> void:
	dot.position = (tint.size - dot.size) / 2.0
	var p := Player.mine
	if not p:
		status.text = "Connecting..."
		return
	prompt.text = p.prompt
	var held := game.items.held_by(p.peer)
	hands.text = "Holding: %s\n%s" % [Items.title(held), HOW_TO.get(held.kind, "")] if held else ""
	bite.visible = p.fishing.state == Fishing.BITE
	tension.visible = p.fishing.state == Fishing.FIGHT
	tension.value = p.tension
	status.text = status_text(p)
	info.text = info_text(p)
	var eye := p.camera.global_position
	if p.state == Player.DEAD:
		tint.color = Color.BLACK
	elif eye.y < Sea.height(eye.x, eye.z):
		tint.color = Color(Water.COLOR, 0.85)
	else:
		tint.color = Color.TRANSPARENT


func status_text(p: Player) -> String:
	if game.all_sunk():
		return "Every boat has sunk. Host: press N for a new sea"
	if p.state == Player.DEAD:
		return "You drowned. Back on the dock in %d" % ceili(p.dead_t)
	if p.in_water:
		return "You can't swim!"
	if p.is_on_boat() and p.boat.fire > 0.0:
		return "The boat is on fire!"
	return p.note if p.note_t > 0.0 else ""


func info_text(p: Player) -> String:
	var hour := DayCycle.hour()
	var lines := ["%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)], "Players: %d" % game.players.get_child_count()]
	if p.is_on_boat():
		lines.append("Aboard: %s" % p.boat.spec.name)
		if p.boat.bilge > 1.0:
			lines.append("Water: %d kg" % roundi(p.boat.bilge))
		var catch := game.items.all.values().filter(func(it: Dictionary) -> bool: return it.kind < Items.ROD and it.boat == p.boat_id)
		if catch:
			lines.append("Fish aboard: %d (%.1f kg)" % [catch.size(), catch.reduce(func(sum: float, it: Dictionary) -> float: return sum + it.kg, 0.0)])
	var best := game.items.best
	if best:
		lines.append("Best: %s %.1f kg" % [Fish.KINDS[best[0]].name, best[1]])
	return "\n".join(lines)

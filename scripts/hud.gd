class_name HUD extends CanvasLayer

var game: Game
var tint := ColorRect.new()
var dot := ColorRect.new()
var prompt := Label.new()
var bite := Label.new()
var tension := ProgressBar.new()
var info := Label.new()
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
	add_label(bite, 0.38, 48)
	bite.text = "!"
	add_label(status, 0.25, 18)
	info.position = Vector2(8, 6)
	info.add_theme_font_size_override("font_size", 12)
	add_child(info)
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
	var boat := game.boat
	prompt.text = p.prompt
	bite.visible = p.fishing.state == Fishing.BITE
	tension.visible = p.fishing.state == Fishing.FIGHT
	tension.value = p.tension
	status.text = status_text(p, boat)
	info.text = info_text(p, boat)
	var eye := p.camera.global_position
	if p.state == Player.DEAD:
		tint.color = Color.BLACK
	elif eye.y < Sea.height(eye.x, eye.z):
		tint.color = Color(Water.COLOR, 0.85)
	else:
		tint.color = Color.TRANSPARENT


func status_text(p: Player, boat: Boat) -> String:
	if boat.sunk:
		return "The boat sank. Host: press N for a new sea"
	if p.state == Player.DEAD:
		return "You drowned. Back aboard in %d" % ceili(p.dead_t)
	if p.in_water:
		return "You can't swim!"
	return p.note if p.note_t > 0.0 else ""


func info_text(p: Player, boat: Boat) -> String:
	var lines := ["Players: %d" % game.players.get_child_count(), "Tool: %s" % ["hands", "rod", "bucket"][p.tool]]
	if p.is_on_boat() and boat.bilge > 1.0:
		lines.append("Water: %d kg" % roundi(boat.bilge))
	if boat.fish or boat.best:
		var kg := 0.0
		for f in boat.fish:
			kg += f[2]
		lines.append("Fish aboard: %d (%.1f kg)" % [boat.fish.size(), kg])
	if boat.best:
		lines.append("Best: %s %.1f kg" % [Fish.KINDS[boat.best[0]].name, boat.best[1]])
	return "\n".join(lines)

class_name HUD extends CanvasLayer

const KEYS := "wasd  move\nctrl  crouch\nspace  jump\ne  use\nr  reef, at a halyard\ng  hold, throw\nq  put down\nclick  use, point\nt  say\nesc  menu"
const HOW_TO := {
	Items.BUCKET: "click to bail. puts out fires.",
	Items.LANTERN: "flammable.",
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
var talk := Label.new()
var chat := LineEdit.new()
var panel := PanelContainer.new()
var body_button: Button
var bucket_button: Button
var sea_button: Button
var pad_button: Button
var resume: Button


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
	keys.modulate.a = 0.75
	keys.add_theme_font_size_override("font_size", 11)
	keys.grow_vertical = Control.GROW_DIRECTION_BEGIN
	keys.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	add_child(keys)
	add_label(talk, 0.7, 13)
	talk.grow_vertical = Control.GROW_DIRECTION_BEGIN
	chat.max_length = Player.SAY_MAX
	chat.anchor_left = 0.3
	chat.anchor_right = 0.7
	chat.anchor_top = 0.72
	chat.visible = false
	chat.text_submitted.connect(func(text: String) -> void:
		if text.strip_edges():
			Player.mine.speak.rpc(text))
	chat.editing_toggled.connect(func(on: bool) -> void:
		if not on:
			set_chat(false))
	add_child(chat)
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
	resume = add_button(box, "resume", toggle_pause)
	body_button = add_button(box, "", func() -> void:
		Player.mine.stocky = not Player.mine.stocky)
	bucket_button = add_button(box, "", func() -> void:
		game.items.set_bluesky(not Items.bluesky))
	add_button(box, "tutorial", OS.shell_open.bind("https://duckduckgo.com/?q=sailing+classes+near+me"))
	if Net.steam and Net.lobby_id != 0:
		add_button(box, "invite", Net.invite)
	pad_button = add_button(box, "add gamepad player", func() -> void:
		Net.add_window(Net.free_pad())
		toggle_pause())
	sea_button = add_button(box, "new sea", func() -> void:
		game.ask_new_sea.rpc_id(1)
		toggle_pause())
	add_button(box, "leave", Net.leave)
	add_button(box, "quit", get_tree().quit)


func add_button(box: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	box.add_child(button)
	return button


func toggle_pause() -> void:
	panel.visible = not panel.visible
	if panel.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		resume.grab_focus()
	else:
		Pad.grab_mouse()
	if Player.mine:
		Player.mine.paused = panel.visible


func _input(event: InputEvent) -> void:
	Pad.notice(event)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.device == Pad.index and event.pressed and event.button_index == JOY_BUTTON_START:
		toggle_pause()


func set_chat(open: bool) -> void:
	chat.visible = open
	Player.mine.paused = open
	if open:
		chat.clear()
		chat.edit()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		toggle_pause()
	elif event.is_pressed() and event.physical_keycode == KEY_T and Player.mine and not Player.mine.paused:
		set_chat(true)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	dot.position = (tint.size - dot.size) / 2.0
	var p := Player.mine
	if panel.visible:
		pad_button.visible = Net.free_pad() >= 0 and Net.address_here() != ""
		sea_button.visible = game.captain == multiplayer.get_unique_id()
		bucket_button.text = "bluesky bucket: %s" % ("on" if Items.bluesky else "off")
		body_button.visible = p != null
		if p:
			body_button.text = "body: short and wide" if p.stocky else "body: tall and thin"
	if not p:
		status.text = "connecting."
		return
	keys.text = Pad.HELP if Pad.used else KEYS
	prompt.text = Pad.words(p.prompt)
	var held := game.items.held_by(p.peer)
	hands.text = "%s\n%s" % [Items.title(held), about(p, held.kind)] if held else ""
	bite.visible = p.fishing.state == Fishing.BITE
	tension.visible = p.fishing.state == Fishing.FIGHT
	tension.value = p.tension
	tension.modulate = Color(1.0, 0.35, 0.25) if p.tension > 0.75 * Fishing.LINE_LIMIT else Color.WHITE
	status.text = status_text(p)
	info.text = info_text(p)
	talk.text = talk_text(p)
	var eye := p.camera.global_position
	if p.state == Player.DEAD:
		tint.color = Color.BLACK
	elif Sea.covers(eye):
		tint.color = Color(Water.COLOR, 0.2)
	else:
		tint.color = Color.TRANSPARENT


# The line under the name of what is in hand.
func about(p: Player, kind: int) -> String:
	if kind < Items.ROD:
		return Fish.names[kind][1]
	return Pad.words(p.fishing.hint() if kind == Items.ROD else HOW_TO.get(kind, ""))


func status_text(p: Player) -> String:
	if game.all_sunk():
		return Pad.words("no boats left. n for a new sea.")
	if p.state == Player.DEAD:
		return "you drowned. %d." % ceili(p.dead_t)
	var lines := p.captors()
	if lines:
		return "%s hooked you.%s" % [lines[0].display_name, "" if p.in_water else " crouch to hold on."]
	if p.in_water:
		return "you can't swim."
	if p.is_on_boat() and p.boat.ablaze():
		return "fire."
	return p.note if p.note_t > 0.0 else ""


func talk_text(p: Player) -> String:
	var near := Player.all.values().filter(func(o: Player) -> bool:
		return o.said_t > 0.0 and o.feet().distance_to(p.feet()) < Player.HAIL_RANGE)
	near.sort_custom(func(a: Player, b: Player) -> bool: return a.said_t < b.said_t)
	return "\n".join(near.map(func(o: Player) -> String: return "%s: %s" % [o.display_name, o.said]))


func info_text(p: Player) -> String:
	var hour := DayCycle.hour()
	var lines := ["%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)]]
	var crowd := game.players.get_child_count()
	if crowd > 1:
		lines.append("%d players" % crowd)
	if p.is_on_boat():
		lines.append("%s" % p.boat.spec.name)
		if p.boat.bilge > 1.0:
			lines.append("water %d kg" % roundi(p.boat.bilge))
		var catch := game.items.all.values().filter(func(it: Dictionary) -> bool: return it.kind < Items.ROD and it.boat == p.boat_id)
		if catch:
			lines.append("fish %d, %.1f kg" % [catch.size(), catch.reduce(func(sum: float, it: Dictionary) -> float: return sum + it.kg, 0.0)])
	var best := game.items.best
	if best:
		lines.append("best %s, %.1f kg" % [Fish.names[best[0]][0], best[1]])
	return "\n".join(lines)

extends Control

var error_label := Label.new()


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(centre)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 260
	centre.add_child(box)

	var title := Label.new()
	title.text = ProjectSettings.get_setting("application/config/name")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	box.add_child(title)

	add_button(box, "Host game", Net.host_steam if Net.steam else Net.host_enet).grab_focus()
	var address := LineEdit.new()
	address.text = "127.0.0.1"
	box.add_child(address)
	add_button(box, "Join LAN", func() -> void: Net.join_enet(address.text.strip_edges()))
	add_button(box, "Quit", get_tree().quit)

	var hint := Label.new()
	hint.text = "Steam friends: accept an invite or use Join Game in the friends list" if Net.steam else "Steam is not running: LAN only"
	for label: Label in [hint, error_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 12)
		box.add_child(label)
	error_label.modulate = Color(1.0, 0.5, 0.4)


func _process(_delta: float) -> void:
	error_label.text = Net.last_error


func add_button(box: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	box.add_child(button)
	return button

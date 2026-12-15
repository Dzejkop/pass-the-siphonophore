extends Control
## Visible lifetime control for the optional local Web build.
const URL := "http://127.0.0.1:9176/"

func _ready():
	get_window().title = "Siphonophore  •  Local web player"
	get_window().content_scale_size = Vector2i(540, 230)
	get_window().size = Vector2i(540, 230)
	get_window().move_to_center()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	center.add_child(column)
	var logo := TextureRect.new()
	logo.texture = preload("res://art/icon.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.custom_minimum_size = Vector2(62,62)
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(logo)
	var link := LinkButton.new()
	link.text = "Open Siphonophore in your browser"
	link.add_theme_font_size_override("font_size", 21)
	link.add_theme_color_override("font_color", Color("6df7e6"))
	link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	link.pressed.connect(_open)
	column.add_child(link)
	var message := Label.new()
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.text = URL + "\nClose this window to stop the local server."
	column.add_child(message)
	await get_tree().create_timer(.35).timeout
	_open()

func _open():
	OS.shell_open(URL)

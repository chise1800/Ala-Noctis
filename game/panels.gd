extends Control

const TITLE_FONT := preload("res://fonts/ala_noctis_game_regular.ttf")
const RED := Color("#e13431")
const PAPER := Color("#e9e4db")
var game: Node
var choices: VBoxContainer

func setup(owner_game: Node, mode: String) -> void:
	game = owner_game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var veil := ColorRect.new()
	veil.color = Color(0.012, 0.012, 0.014, 0.92)
	add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := VBoxContainer.new()
	panel.position = Vector2(190, 175)
	panel.size.x = 1040
	panel.add_theme_constant_override("separation", 32)
	add_child(panel)
	var title := Label.new()
	title.text = "Settings" if mode == "settings" else "Paused"
	if mode == "new_game": title.text = "Replace saved game?"
	title.add_theme_font_override("font", TITLE_FONT)
	title.add_theme_font_size_override("font_size", 108)
	title.add_theme_color_override("font_color", PAPER)
	panel.add_child(title)
	var rule := ColorRect.new()
	rule.color = RED
	rule.custom_minimum_size = Vector2(0, 3)
	panel.add_child(rule)
	choices = VBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	panel.add_child(choices)
	if mode == "settings":
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		var video := make_button("Fullscreen   " + ("On" if fullscreen else "Off"))
		video.pressed.connect(func() -> void:
			var enable := DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN
			game.set_fullscreen(enable)
			video.text = "Fullscreen   " + ("On" if enable else "Off")
			game.save_settings(enable)
		)
		var motion := make_button("Reduced motion   " + ("On" if game.reduce_motion else "Off"))
		motion.pressed.connect(func() -> void:
			game.reduce_motion = not game.reduce_motion
			motion.text = "Reduced motion   " + ("On" if game.reduce_motion else "Off")
			game.save_settings(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
		)
		if game.current_id == game.MENU:
			make_button("Replay intro").pressed.connect(func() -> void:
				game.close_panel()
				game.play_intro()
			)
		var back := make_button("Back")
		back.pressed.connect(func() -> void:
			if game.current_id == game.MENU: game.close_panel()
			else: game.open_panel("pause")
		)
	elif mode == "new_game":
		make_button("Back").pressed.connect(game.close_panel)
		make_button("Start new game").pressed.connect(func() -> void:
			game.close_panel()
			game.start_game()
		)
	else:
		if game.current_id != game.MENU:
			var save := make_button("Save game")
			save.pressed.connect(func() -> void:
				save.text = "Saved" if game.save_progress() else "Save failed — retry"
			)
		make_button("Resume").pressed.connect(game.close_panel)
		make_button("Settings").pressed.connect(func() -> void: game.open_panel("settings"))
		make_button("Main menu").pressed.connect(func() -> void:
			game.close_panel()
			game.go_to(game.MENU)
		)
	var help := Label.new()
	help.text = "Click to explore  /  Esc to return"
	help.add_theme_font_size_override("font_size", 28)
	help.add_theme_color_override("font_color", Color("#b9b3af"))
	if mode == "settings":
		help.text += "    /    v" + str(ProjectSettings.get_setting("application/config/version"))
	panel.add_child(help)

func make_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.flat = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", TITLE_FONT)
	button.add_theme_font_size_override("font_size", 56)
	button.add_theme_color_override("font_color", PAPER)
	button.add_theme_color_override("font_hover_color", RED)
	button.add_theme_color_override("font_focus_color", RED)
	button.custom_minimum_size = Vector2(650, 82)
	choices.add_child(button)
	return button

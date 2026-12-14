extends RefCounted

var game: Node
var failed: Array[String] = []

func check(ok: bool, message: String) -> void:
	if not ok:
		failed.append(message)
		push_error(message)

func finish_approach() -> void:
	var original: String = game.shown_id
	var darkened := false
	var lightened := false
	var crossed := false
	var fade_ticks := 0
	for tick in range(480):
		if game.pending_action.is_empty() and not game.crossing:
			if crossed:
				check(fade_ticks in [76, 77, 78], "Room transition duration changed")
				check(darkened and lightened, "Incomplete two-sided door fade from " + original)
				check(not game.get_node("Interface/RoomFade").visible, "Fade did not clear")
			return
		game._process(1.0 / 60.0)
		if game.crossing:
			fade_ticks += 1
			var opacity: float = game.get_node("Interface/RoomFade").modulate.a
			if game.shown_id == original:
				if opacity > 0.1 and opacity < 0.9: darkened = true
			else:
				if not crossed: check(opacity == 1.0, "Visible room swap")
				crossed = true
				if opacity > 0.1 and opacity < 0.9: lightened = true
	check(false, "Arthur could not reach the interaction")

func activate(target: String, event: String = "ON_CLICK") -> bool:
	var fields: Array = game.targets()
	for h in fields:
		for a in h.a:
			if a.event != event or a.to != target:
				continue
			var p: Vector2 = game.hit_rect(h).get_center()
			if game.phone_screen: p += game.phone_origin
			if event == "ON_CLICK":
				game.click_at(p)
				finish_approach()
			elif event == "AFTER_TIMEOUT": game.dispatch(a, h)
			else: game.move_pointer(p)
			return game.shown_id == target or game.phone_id == target
	return false

func step(target: String, event: String = "ON_CLICK") -> void:
	var from := str(game.shown_id)
	check(activate(target, event), "Cannot take %s from %s to %s (got %s)" % [event, from, target, game.shown_id])

func check_tab() -> void:
	var view: Viewport = game.get_viewport()
	var before_screen: String = game.shown_id
	var before_phone: String = game.phone_id
	var before_highlight: Dictionary = game.highlighted.duplicate()
	var before_focus := view.gui_get_focus_owner()
	for reverse in [false, true]:
		var event := InputEventKey.new()
		event.keycode = KEY_TAB
		event.shift_pressed = reverse
		event.pressed = true
		view.push_input(event, true)
		event.pressed = false
		view.push_input(event, true)
		check(game.shown_id == before_screen and game.phone_id == before_phone
			and game.highlighted == before_highlight and view.gui_get_focus_owner() == before_focus,
			"Tab moved focus or changed the scene in " + before_screen)

func check_menu() -> void:
	var menu: Node2D = game.current_screen
	var resting: Dictionary = {}
	for child in menu.get_children():
		if child is Node2D and child.name != &"Eyes":
			resting[child.name] = child.transform
	for hit in game.current_hits:
		game.move_pointer(game.hit_rect(hit).get_center())
		if not game.reduce_motion:
			await menu.gaze_tween.finished
		check(game.current_screen == menu, "Hover replaced the main menu")
		for path in resting:
			check(menu.get_node(NodePath(path)).transform == resting[path], "Hover moved " + str(path))
		for other in game.current_hits:
			var red := menu.get_node(NodePath(other.hover[0])) as Sprite2D
			var brush := menu.get_node(NodePath(str(other.hover[0]).trim_suffix("Red"))) as Sprite2D
			check(red.visible == (hit == other) and red.transform == brush.transform and red.region_rect == brush.region_rect,
				"Incorrect highlight on " + str(other.label))
		check(menu.get_node("Eyes").position.is_equal_approx(menu.gaze_at(game.hit_rect(hit).get_center())), "Lost the menu gaze on " + str(hit.label))
		check_tab()
	game.move_pointer(Vector2(1200, 300))
	if not game.reduce_motion:
		await menu.gaze_tween.finished
	check(menu.get_node("Eyes").position.is_equal_approx(menu.gaze_at(Vector2(1200, 300))) and game.highlighted.is_empty(), "Menu hover did not reset")

func check_actor(expected_room: StringName) -> void:
	var actor: AnimatedSprite2D = game.arthur
	check(actor.is_visible_in_tree() and game.current_screen.is_ancestor_of(actor)
		and game.arthur.room == expected_room, "Missing Arthur in " + str(game.shown_id))
	for clip in [&"walk_left", &"walk_right", &"idle"]:
		check(actor.sprite_frames.get_frame_count(clip) > 1, "Missing frames for " + str(clip))

func check_keyboard_walk() -> void:
	var actor = game.arthur
	var start: float = actor.world_x
	for pair in [[KEY_A, KEY_LEFT, "walk_left"], [KEY_D, KEY_RIGHT, "walk_right"], [KEY_E, KEY_UP, "use_nearby"], [KEY_F, KEY_DOWN, "step_back"]]:
		for key in [pair[0], pair[1]]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			event.pressed = true
			check(event.is_action_pressed(pair[2]), "Keyboard mapping missing: " + str(key))
	game.click_at(actor.backdrop.to_global(Vector2(278, 550)))
	Input.action_press("walk_right")
	game._process(0.1)
	Input.action_release("walk_right")
	var stopped: float = actor.world_x
	check(stopped > start and actor.animation == &"walk_right" and game.pending_action.is_empty(), "Right key takeover failed")
	game._process(0.1)
	check(is_equal_approx(actor.world_x, stopped) and actor.animation == &"idle", "Key release did not stop Arthur")
	Input.action_press("walk_left")
	game._process(0.1)
	Input.action_release("walk_left")
	check(is_equal_approx(actor.world_x, start) and actor.animation == &"walk_left", "Left key walk failed")

func check_walk() -> void:
	var actor = game.arthur
	var start: float = actor.world_x
	game.click_at(game.arthur.backdrop.to_global(Vector2(1650, 930)))
	actor.advance(0.1, false)
	check(actor.world_x > start and actor.animation == &"walk_right", "Floor click did not start right walk")
	var previous: float = actor.world_x
	game.open_panel("pause")
	game._process(0.2)
	check(is_equal_approx(actor.world_x, previous) and actor.speed_scale == 0.0, "Arthur moved during pause")
	game.close_panel()
	game.click_at(game.arthur.backdrop.to_global(Vector2(510, 930)))
	actor.advance(0.1, false)
	check(actor.world_x < previous and actor.animation == &"walk_left", "Floor click did not start left walk")
	actor.advance(5.0, false)
	check(is_equal_approx(actor.world_x, actor.target_x) and actor.animation == &"idle", "Arthur did not stop at the click")

func check_walk_frames() -> void:
	var actor = game.arthur
	var initial_x: float = actor.world_x
	var previous_setting: bool = game.reduce_motion
	for reduced in [false, true]:
		game.reduce_motion = reduced
		for direction in [1, -1]:
			actor.world_x = initial_x
			actor.target_x = initial_x + 740 * direction
			var frames_seen := {}
			for sample in range(11):
				await game.get_tree().create_timer(0.10).timeout
				frames_seen[actor.frame] = true
			check(frames_seen.size() >= 5, "Arthur slid without cycling walk frames")
	actor.target_x = initial_x
	actor.world_x = initial_x
	game.reduce_motion = previous_setting

func check_idle() -> void:
	var actor = game.arthur
	var saved: bool = game.reduce_motion
	game.reduce_motion = true
	actor.target_x = actor.world_x
	actor.play(&"idle")
	actor.set_frame_and_progress(0, 0.0)
	var phases := {}
	for sample in range(70):
		await game.get_tree().create_timer(0.125).timeout
		phases[int(actor.frame / 13)] = true
	check(actor.animation == &"idle" and phases.size() == 5, "Idle or blink failed to advance")
	game.reduce_motion = saved

func check_bedroom() -> void:
	var view = game.arthur.backdrop
	var outline = view.get_node("DeskOutline")
	game.move_pointer(view.to_global(Vector2(1370, 610)))
	var eye := outline.get_node("InspectEye/Blink") as AnimatedSprite2D
	check(outline.visible and eye.is_visible_in_tree() and eye.is_playing() != game.reduce_motion, "Desk eye visibility or motion mismatch")
	game.move_pointer(view.to_global(Vector2(1250, 735)))
	check(not outline.visible and not eye.is_visible_in_tree(), "Desk indicator persisted in empty space below tabletop")
	check_actor(&"bedroom")
	var screen: Node2D = game.current_screen
	var panorama := screen.get_node("Panorama") as Sprite2D
	var art_bounds := panorama.transform * panorama.get_rect()
	var viewport_bounds := Rect2(0, 0, 1920, 1080)
	check(not panorama.region_enabled and panorama.texture.get_size() == Vector2(2626, 1080), "Bedroom panorama is cropped")
	check(art_bounds.grow(0.01).encloses(viewport_bounds) and is_equal_approx(art_bounds.size.y, viewport_bounds.size.y)
		and is_equal_approx(panorama.scale.x, panorama.scale.y), "Bedroom artwork does not fit at its original aspect ratio")
	for x in [2, 1918, 2]:
		game.move_pointer(Vector2(x, 540))
		check(game.current_screen == screen, "Bedroom camera changed at the edge")
	check_tab()

func check_no_door_input(label: String) -> void:
	var source: String = game.shown_id
	game.update_door_hint()
	check(not game.door_hint.visible, "Door hint over " + label)
	game.use_nearby()
	check(game.pending_action.is_empty() and game.shown_id == source, "E used " + label)

func check_pull(start: float, finish: float) -> void:
	var panels: Array = game.current_screen.find_children("kuhnya_sceny_sh_torva_*", "Sprite2D", false, false)
	check(panels.size() == 2 and panels[0].material == panels[1].material, "Curtain panels out of sync")
	var cloth := panels[0].material as ShaderMaterial
	var tween: Tween = game.curtain_tween
	check(tween != null and tween.is_running(), "Curtain animation was skipped")
	if not tween: return
	check(is_equal_approx(cloth.get_shader_parameter("gathered"), start), "Curtain jumped at start")
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	var before: String = game.shown_id
	game.get_viewport().push_input(event, true)
	check(game.shown_id == before, "Space interrupted a curtain pull")
	tween.custom_step(0.38)
	check(is_equal_approx(cloth.get_shader_parameter("gathered"), (start + finish) / 2.0), "Wrong curtain midpoint")
	tween.custom_step(0.40)
	check(is_equal_approx(cloth.get_shader_parameter("gathered"), finish), "Incomplete curtain pull")

func run(owner_game: Node) -> void:
	game = owner_game
	if not FileAccess.file_exists("user://settings.cfg"):
		check(game.reduce_motion, "Reduced motion must default to On")
	check(game.INTRO is VideoStreamTheora, "Opening movie missing in export")
	check(game.intro != null, "Normal launch skipped intro")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	game.get_viewport().push_input(click, true)
	await game.get_tree().create_timer(0.18).timeout
	check(game.intro != null and game.intro.is_playing(), "Opening movie failed to start")
	var skip := InputEventKey.new()
	skip.keycode = KEY_SPACE
	skip.pressed = true
	game.get_viewport().push_input(skip, true)
	check(game.intro == null and game.shown_id == game.MENU, "Intro skip failed")
	check(game.sound.playing and not game.sound.stream_paused, "Menu music missing after intro")
	for id in game.flow:
		var screen: Node2D = game.make_scene(id)
		check(screen != null and screen.get_child_count() > 0, "Empty screen " + id)
		if screen == null: continue
		for h in game.flow[id].hits:
			var rect: Rect2 = game.hit_rect(h, screen)
			check(rect.has_area(), "Empty hotspot in " + id)
			for a in h.a:
				if a.type in ["NAVIGATE", "OVERLAY", "PHONE"] and not str(a.to).begins_with("@"):
					check(game.flow.has(a.to), "Missing target " + a.to)
			for path in h.get("normal", []) + h.get("hover", []):
				check(screen.has_node(NodePath(path)), "Missing visual state " + path)
		screen.free()
	game.go_to(game.MENU)
	check(ProjectSettings.get_setting("display/window/size/mode") == Window.MODE_FULLSCREEN, "Fresh installs must start fullscreen")
	await check_menu()
	var menu_escape := InputEventKey.new()
	menu_escape.keycode = KEY_ESCAPE
	menu_escape.pressed = true
	game.get_viewport().push_input(menu_escape, true)
	check(not game.modal, "Main menu Escape opened pause")
	game.move_pointer(Vector2(320, 705))
	game.click_at(Vector2(320, 705))
	check(game.modal != null, "Settings button did not open")
	check(game.sound.playing and not game.sound.stream_paused and game.sound.cue == "theme", "Settings interrupted menu music")
	check_tab()
	game.modal.choices.get_child(0).grab_focus()
	check_tab()
	var saved_motion: bool = game.reduce_motion
	game.reduce_motion = true
	var replay := game.modal.choices.get_child(2) as Button
	check(replay.text == "Replay intro", "No replay button")
	replay.pressed.emit()
	check(game.intro != null and game.sound.stream_paused, "Replay failed or menu music overlapped")
	game.end_intro()
	check(not game.modal and not game.sound.stream_paused, "Replay did not restore menu")
	game.reduce_motion = saved_motion
	game.move_pointer(Vector2(320, 500))
	step(game.DAY_ONE)
	step("574:88", "AFTER_TIMEOUT")
	step(game.BEDROOM, "AFTER_TIMEOUT")
	check(game.atmosphere.visible and game.sound.cue == "unease", "Missing first-day room treatment")
	check_bedroom()
	check_keyboard_walk()
	check_walk()
	await check_walk_frames()
	check(game.sound.foot.stream in game.sound.STEPS, "No footfalls triggered by walking")
	await check_idle()
	step("428:44")
	game.click_at(Vector2(950, 850))
	check(game.shown_id == "laptop:desktop" and not game.current_screen.has_node("ramka_dialoga_1_4"), "Laptop dialogue did not dismiss")
	game.click_at(Vector2(570, 340))
	check(game.current_screen.get_node("BandNote").visible, "Laptop note failed to open")
	game.click_at(Vector2(1270, 344))
	check(not game.current_screen.get_node("BandNote").visible, "Laptop note failed to close")
	step(game.BEDROOM)
	game.click_at(game.arthur.backdrop.to_global(Vector2(278, 550)))
	check(game.shown_id == game.BEDROOM and not game.pending_action.is_empty(), "Door opened before contact")
	game.click_at(game.arthur.backdrop.to_global(Vector2(1660, 930)))
	check(game.pending_action.is_empty(), "Floor click did not cancel door approach")
	game.click_at(game.arthur.backdrop.to_global(Vector2(2300, 570)))
	finish_approach()
	check(game.shown_id == "596:178", "Right door did not respond on day one")
	check(game.current_screen.get_node("you_tried_to_open_the_door_handle_but__8").text == "Not now.", "Day one living room line")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	game.get_viewport().push_input(space, true)
	check(game.shown_id == game.BEDROOM, "Space did not advance dialogue")
	game.move_pointer(game.arthur.backdrop.to_global(Vector2(1120, 905)))
	check(game.shown_id == "565:725", "Nightstand hover missed its artwork")
	game.move_pointer(game.arthur.backdrop.to_global(Vector2(2300, 570)))
	check(game.shown_id == game.BEDROOM, "Leaving the nightstand moved the camera")
	game.click_at(game.arthur.backdrop.to_global(Vector2(278, 550)))
	finish_approach()
	check(game.shown_id == "572:269", "Left door did not respond on day one")
	game.go_to(game.BEDROOM)
	step(game.PHONE_ONE)
	check(game.phone_icon != null and game.phone_icon.texture == game.OPEN_PHONE, "Open phone HUD missing")
	check_tab()
	step("560:642")
	check(game.sound.cue == "unease" and game.sound.pulse.playing, "Phone replaced room sound")
	step(game.PHONE_ONE)
	step("560:524")
	step(game.PHONE_ONE)
	step("560:678")
	game.click_at(Vector2(25, 25))
	check(game.phone_screen == null, "Phone did not close on an outside click")
	step("565:725", "ON_HOVER")
	step("472:12")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	game.get_viewport().push_input(escape, true)
	check(game.shown_id == game.BEDROOM and not game.modal, "Escape did not leave the nightstand")
	step("565:725", "ON_HOVER")
	step("472:12")
	step("472:14", "ON_HOVER")
	step("483:8")
	step("486:69")
	game.go_to("483:8")
	step("478:15")
	check(game.took_medicine, "Medicine choice was lost")
	check(not game.atmosphere.visible and game.sound.cue == "relief", "Medicine did not change mood")
	check(game.current_screen.has_node("mobile_close_3_2"), "Drawer phone missing")
	game.go_to("565:725")
	activate("472:12")
	check(game.shown_id == "478:5", "The medicine reappeared in the nightstand")
	game.go_to(game.BEDROOM)
	step("596:178")
	check(game.sound.effect.stream == preload("res://audio/handle.ogg"), "Door rattle missing")
	step("596:193")
	step(game.BEDROOM)
	game.arthur.world_x = 410
	game.arthur.target_x = 410
	game._process(0)
	check(game.door_hint.visible, "Missing bedroom door hint")
	Input.action_press("walk_left")
	game.use_nearby()
	finish_approach()
	Input.action_release("walk_left")
	check(game.shown_id == "572:269", "Held A cancelled door interaction")
	check_actor(&"kitchen")
	var actor = game.arthur
	actor.walk_to(actor.backdrop.to_global(Vector2(2196, 930)))
	actor.advance(10.0, false)
	check(is_equal_approx(actor.world_x, 1880.0), "Kitchen floor click crossed the doorway")
	game.go_to(game.BEDROOM)
	actor.positions[&"kitchen"] = 2022.0
	game.go_to("572:269")
	check(is_equal_approx(actor.world_x, 1880.0), "Legacy kitchen position crossed the doorway")
	step("572:356", "ON_HOVER")
	step("569:219")
	step("569:237")
	check(game.sound.effect.stream == preload("res://audio/fridge_open.ogg"), "Fridge opening sound missing")
	step(game.FOUND_KEY)
	check(game.has_key, "Key pickup failed")
	check(game.sound.effect.stream == preload("res://audio/pickup.ogg"), "Item sound missing")
	step("572:269")
	check(game.has_key and game.read_progress().key, "Leaving the fridge lost the key")
	step("572:356", "ON_HOVER")
	step("569:219")
	activate("569:237")
	check(game.shown_id == "569:231", "Collected key reappeared")
	step(game.FOUND_BEER)
	check(game.has_beer, "Beer pickup failed")
	step("569:229")
	step("572:269")
	step("572:265", "MOUSE_ENTER")
	step("572:251", "ON_HOVER")
	step("569:221")
	step("569:225", "ON_HOVER")
	step("574:123")
	step("574:159")
	check(game.sound.effect.stream == preload("res://audio/lighter.ogg"), "Missing lighter")
	step("574:182")
	step("574:194")
	step("574:202")
	step(game.DAY_TWO)
	step("584:268", "AFTER_TIMEOUT")
	step("586:334", "AFTER_TIMEOUT")
	check(game.day == 2 and game.sound.cue == "night", "Second day failed")
	step("586:345", "MOUSE_ENTER")
	step("586:368")
	check_bedroom()
	step(game.PHONE_TWO)
	game.close_phone()
	game.click_at(game.arthur.backdrop.to_global(Vector2(278, 550)))
	finish_approach()
	check(game.shown_id == "586:345", "Left door did not respond on day two")
	step("586:368")
	game.click_at(game.arthur.backdrop.to_global(Vector2(2300, 570)))
	finish_approach()
	check(game.shown_id == "596:209", "Could not use the key from the single bedroom view")
	game.use_nearby()
	check(game.shown_id == game.USE_KEY, "E failed to confirm the unlock")
	check(game.door_open and not game.has_key, "Key was not consumed")
	check(game.sound.effect.stream == preload("res://audio/bolt.ogg"), "Missing key turn")
	step("601:266", "AFTER_TIMEOUT")
	game.use_nearby()
	game.use_nearby()
	game.use_nearby()
	finish_approach()
	check(game.sound.effect.stream == preload("res://audio/hinge.ogg"), "Missing door creak")
	check(game.shown_id == "601:309" and game.door_hint.visible, "Keyboard entry or exit hint missing")
	game.use_nearby()
	finish_approach()
	check(game.shown_id == "586:368", "Living room keyboard exit failed")
	check(game.arthur.backdrop.texture == game.OPEN_ROOM, "Unlocked door reverted to closed")
	game.use_nearby()
	finish_approach()
	check(game.shown_id == "601:309", "Open door required two presses to re-enter")
	check_actor(&"living_room")
	var left_x: float = game.arthur.global_position.x
	step("601:320", "MOUSE_ENTER")
	check_actor(&"living_room")
	check(is_equal_approx(left_x, game.arthur.global_position.x), "Changing room view jumped the camera")
	var before: float = game.arthur.camera_offset
	game.arthur.target_x = 2250
	game._process(2.5)
	check(game.arthur.camera_offset > before + 100, "Living room camera did not follow")
	game.go_to(game.MENU)
	game.arthur.reset_walk()
	game.day = 1
	game.door_open = false
	game.has_key = true
	check(activate("@continue") or game.shown_id == "601:320", "Continue did not restore the room")
	check(game.door_open and game.day == 2 and not game.has_key and game.has_beer, "Continue lost progress")
	game.open_phone("586:300", false)
	check(game.phone_screen.get_node("find_a_key_living_room_6").text == "Completed: Living room unlocked", "Journal lost the completed objective")
	game.close_phone()
	game.start_game()
	check(not game.has_key and not game.has_beer and not game.door_open and game.day == 1, "A new game retained inventory")
	game.go_to(game.DAY_TWO)
	game.go_to("586:368")
	activate("596:209")
	check(game.shown_id == "596:178", "Locked door opened without a key")
	game.go_to(game.REFRIGERATOR_TWO)
	step(game.FOUND_KEY)
	game.open_phone("586:300", false)
	check(game.phone_screen.get_node("find_a_key_living_room_6").text.begins_with("Key found") and game.get_node("Stage").modulate.r < 0.81, "Phone journal or dimmer missing after key")
	game.close_phone()
	check(game.get_node("Stage").modulate == Color.WHITE, "Room remained dim after phone closed")
	activate("569:231")
	check(game.shown_id == game.REFRIGERATOR_TWO and game.has_key, "Second-day key recovery failed")
	step(game.FOUND_BEER)
	game.step_back()
	check(game.shown_id == "586:345" and game.has_beer, "Night pickup exit lost the item")
	game.go_to("601:309")
	step("586:368")
	step("586:345")
	for current_day in [1, 2]:
		game.day = current_day
		game.go_to("572:269" if current_day == 1 else "586:345")
		var point: Vector2 = game.arthur.backdrop.to_global(Vector2(290, 345))
		game.click_at(point)
		finish_approach()
		check(game.shown_id == ("569:241" if current_day == 1 else "586:357"), "Window click failed")
		game.step_back()
		check_no_door_input("Window")
	game.day = 1
	for reduced in [false, true]:
		game.reduce_motion = reduced
		game.go_to("569:241")
		step("572:390")
		step("572:247")
		check(game.sound.effect.stream == preload("res://audio/draw_left.ogg"), "Missing curtain pull")
		check_pull(0.0, 0.58)
		step("572:386", "AFTER_TIMEOUT")
		check(game.sound.effect.stream == preload("res://audio/draw_right.ogg"), "Missing second curtain pull")
		check_pull(0.58, 1.0)
		step("572:410", "AFTER_TIMEOUT")
		check(game.curtain_gather == 1.0, "Curtain closed again")
	game.reduce_motion = saved_motion
	for pair in [["560:449", 1300], ["565:725", 1050], ["572:356", 1270], ["572:251", 650], ["586:418", 1270]]:
		game.go_to(pair[0])
		game.arthur.world_x = pair[1]
		game.arthur.target_x = pair[1]
		game.arthur.place_on_floor()
		check_no_door_input(pair[0])
	game.reduce_motion = true
	game.go_to("586:368")
	step("586:345")
	step("586:368")
	game.reduce_motion = saved_motion
	game.go_to("421:10")
	step("472:101")
	step("472:49")
	step("517:20")
	step("472:49")
	game.go_to(game.MENU)
	await game.get_tree().process_frame
	game.sound.silence()
	await game.get_tree().create_timer(0.5).timeout
	DirAccess.remove_absolute(game.slot_path)
	if failed.is_empty(): print("ALA_NOCTIS_VERIFY_OK screens=", game.flow.size())
	else: print("ALA_NOCTIS_VERIFY_FAILED count=", failed.size())
	game.get_tree().quit(0 if failed.is_empty() else 1)

extends Node2D

const DEFAULT_REDUCED_MOTION := false
const FADE_OUT := 0.50
const FADE_HOLD := 0.16
const FADE_IN := 0.60
const CURTAIN_PULL := 0.76
const MENU := "490:147"
const DAY_ONE := "574:86"
const DAY_TWO := "584:266"
const BEDROOM := "560:449"
const PHONE_ONE := "560:701"
const PHONE_TWO := "586:398"
const PHONE_INVENTORIES := ["560:524", "586:277"]
const REFRIGERATOR_TWO := "586:412"
const FOUND_KEY := "574:231"
const FOUND_BEER := "574:234"
const USE_KEY := "596:226"
const UI := preload("res://game/panels.gd")
const TitleMenu := preload("res://game/title_menu.gd")

const ARROW := preload("res://art/navigation_arrow.png")
const OPEN_PHONE := preload("res://art/phone_open_hud.png")
const CLOSED_PHONE := preload("res://art/mobile_close_680e921.webp")
const INTRO := preload("res://cinematics/nightmare.ogv")
const OPEN_ROOM := preload("res://art/image_26ca444.webp")
var intro: VideoStreamPlayer
var intro_elapsed := 0.0
var crossing := false
var destination := ""
var fade_elapsed := 0.0
var atmosphere := ColorRect.new()
var curtain_gather := 0.0
var curtain_tween: Tween
var phone_icon: Sprite2D
var sound := preload("res://game/soundscape.gd").new()
var arthur := preload("res://game/arthur.gd").new()

var pending_action: Dictionary = {}
var keyboard_approach := false
var door_hint := Label.new()
var contact_zone := Rect2()

var flow: Dictionary
var current_id := ""
var shown_id := ""
var phone_id := ""
var phone_origin := Vector2.ZERO
var preview_stack: Array[Dictionary] = []
var current_screen: Node2D
var phone_screen: Node2D
var current_hits: Array = []
var phone_hits: Array = []
var last_pointer := Vector2(-1, -1)
var highlighted: Dictionary = {}
var day := 1
var has_key := false
var has_beer := false
var door_open := false
var took_medicine := false
var declined_medicine := false
var inspected_desk := false
var slot_path := "user://progress.json"
var testing := false
var reduce_motion := DEFAULT_REDUCED_MOTION
var modal: Control
var timer_serial := 0
var scene_cache: Dictionary = {}
@onready var windowed_size := Vector2i(
	ProjectSettings.get_setting("display/window/size/window_width_override"),
	ProjectSettings.get_setting("display/window/size/window_height_override"))

func _ready() -> void:
	door_hint.text = "[ E ]"
	door_hint.add_theme_font_size_override("font_size", 34)
	door_hint.add_theme_constant_override("outline_size", 8)
	door_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	door_hint.hide()
	$Interface.add_child(door_hint)
	add_child(sound)
	arthur.name = "Arthur"
	add_child(arthur)
	arthur.frame_changed.connect(_on_stride)
	atmosphere.name = "Atmosphere"
	atmosphere.size = Vector2(1920, 1080)
	atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atmosphere.material = ShaderMaterial.new()
	atmosphere.material.shader = preload("res://art/nightmare.gdshader")
	add_child(atmosphere)
	move_child(atmosphere, $Phone.get_index())
	atmosphere.hide()
	flow = JSON.parse_string(FileAccess.get_file_as_string("res://data/flow.json"))
	testing = "--verify" in OS.get_cmdline_user_args()
	if testing:
		slot_path = "user://verify-%d.json" % OS.get_process_id()
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		reduce_motion = bool(config.get_value("display", "reduce_motion", DEFAULT_REDUCED_MOTION))
		if config.has_section_key("display", "fullscreen"):
			set_fullscreen(bool(config.get_value("display", "fullscreen")))
	if DisplayServer.get_name() != "headless":
		for shape in [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND]:
			Input.set_custom_mouse_cursor(preload("res://art/inspect_cursor.png"), shape, Vector2(2, 3))
	if "--flow=1" in OS.get_cmdline_user_args() and not testing:
		go_to("421:10")
	elif "--skip-intro" not in OS.get_cmdline_user_args():
		play_intro()
	else:
		go_to(MENU)
	if testing:
		call_deferred("_run_verification")

func play_intro() -> void:
	if intro: return
	intro_elapsed = 0.0
	sound.stream_paused = true
	intro = VideoStreamPlayer.new()
	intro.stream = INTRO
	intro.expand = true
	intro.size = Vector2(1920, 1080)
	intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro.volume_db = -4
	$Interface.add_child(intro)
	intro.finished.connect(end_intro)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	intro.play()
	# Some Theora decoders hold the last black frame after the 14.68 s soundtrack.
	var watchdog := Timer.new()
	watchdog.one_shot = true
	intro.add_child(watchdog)
	watchdog.timeout.connect(end_intro)
	watchdog.start(14.8)

func end_intro() -> void:
	if not intro: return
	intro.stop()
	intro.queue_free()
	intro = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if current_id == MENU:
		sound.stream_paused = false
	else:
		go_to(MENU)

func _on_stride() -> void:
	if not modal and not phone_screen and arthur.backdrop and arthur.animation in [&"walk_left", &"walk_right"] and arthur.frame in [0, 6]:
		sound.footfall()

func _run_verification() -> void:
	var checks = load("res://game/verify.gd").new()
	await checks.run(self)

func make_scene(id: String) -> Node2D:
	if not scene_cache.has(id):
		var scene := load(String(flow[id].scene)) as PackedScene
		if scene == null:
			push_error("Cannot load screen " + id)
			return null
		if scene_cache.size() >= 12:
			scene_cache.erase(scene_cache.keys()[0])
		scene_cache[id] = scene
	return (scene_cache[id] as PackedScene).instantiate() as Node2D

func _clear_layer(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _process(delta: float) -> void:
	if intro:
		intro_elapsed += delta
		return
	if crossing:
		advance_crossing(delta)
		return
	var blocked := modal != null or phone_screen != null
	var manual := false
	var direction := 0.0
	if arthur.backdrop and not blocked and not (keyboard_approach and not pending_action.is_empty()):
		manual = Input.is_action_pressed("walk_left") or Input.is_action_pressed("walk_right")
		if manual:
			direction = Input.get_axis("walk_left", "walk_right")
			pending_action = {}
			arthur.target_x = arthur.floor_x(arthur.world_x + direction * arthur.WALK_SPEED)
	var previous_offset := arthur.camera_offset
	arthur.advance(delta, blocked)
	if not blocked and arthur.room == &"bedroom" and not is_equal_approx(previous_offset, arthur.camera_offset) and last_pointer.x >= 0 and pending_action.is_empty():
		for hit in current_hits:
			if hit.has("hover") and hit.get("space") == "panorama" and (highlighted == hit or pointer_hits(hit, last_pointer)):
				move_pointer(last_pointer)
				break
	if manual:
		arthur.target_x = arthur.world_x

	if not pending_action.is_empty() and not modal and not phone_screen:
		var feet := Rect2(arthur.world_x - 18, arthur.FEET_Y - 100, 36, 100)
		if feet.intersects(contact_zone, true):
			var action := pending_action
			pending_action = {}
			arthur.target_x = arthur.world_x
			if action.to in [BEDROOM, "586:368", "572:269", "586:345", "601:309"]:
				begin_crossing(action.to)
			else:
				dispatch(action, {})

	update_door_hint()

# One persistent overlay covers both rooms, including HUD and hover previews.
func begin_crossing(id: String) -> void:
	crossing = true
	destination = id
	fade_elapsed = 0.0
	clear_highlight()
	arthur.play(&"idle")
	$Interface/RoomFade.modulate.a = 0.0
	$Interface/RoomFade.show()

func advance_crossing(delta: float) -> void:
	var veil := $Interface/RoomFade as ColorRect
	fade_elapsed += delta
	if not destination.is_empty():
		veil.modulate.a = smoothstep(0.0, FADE_OUT, fade_elapsed)
		if fade_elapsed < FADE_OUT: return
		# Always render a fully dark frame, even on a slow disk or low frame rate.
		match destination:
			"601:309":
				arthur.positions[&"living_room"] = 300.0
			"572:269", "586:345":
				arthur.positions[&"kitchen"] = 1850.0
			_:
				arthur.positions[&"bedroom"] = 2260.0 if arthur.room == &"living_room" else 320.0
		go_to(destination)
		destination = ""
		fade_elapsed = 0.0
		return
	veil.modulate.a = 1.0 - smoothstep(FADE_HOLD, FADE_HOLD + FADE_IN, fade_elapsed)
	if fade_elapsed >= FADE_HOLD + FADE_IN:
		veil.hide()
		crossing = false
		update_door_hint()

func nearby_door() -> Dictionary:
	if crossing or modal or phone_screen or not arthur.backdrop:
		return {}
	for hit in current_hits:
		if hit.get("door", false):
			var zone := hit_rect(hit).grow(18)
			if arthur.global_position.x >= zone.position.x and arthur.global_position.x <= zone.end.x:
				return hit
	return {}

func update_door_hint() -> void:
	var hit := nearby_door()
	door_hint.visible = not hit.is_empty() and pending_action.is_empty()
	if door_hint.visible:
		var rect := hit_rect(hit)
		door_hint.position = Vector2(clampf(rect.get_center().x - door_hint.size.x / 2, 10, 1910 - door_hint.size.x), maxf(10.0, rect.position.y - 30.0))

func use_nearby() -> void:
	if crossing: return
	if shown_id == "596:209":
		for hit in current_hits:
			var unlock := find_action(hit, "ON_CLICK", "NAVIGATE")
			if unlock.get("to") == USE_KEY:
				dispatch(unlock, hit)
				return
	if shown_id in ["601:266", "601:279"] and advance_dialogue():
		return
	var hit := nearby_door()
	if not hit.is_empty():
		interact(find_action(hit, "ON_CLICK", "NAVIGATE"), hit)
		keyboard_approach = true

func step_back() -> void:
	if phone_screen:
		close_phone()
		return
	if not return_from_inspection():
		pending_action = {}
		arthur.target_x = arthur.world_x

func return_from_inspection() -> bool:
	if shown_id in [FOUND_BEER, FOUND_KEY]:
		go_to("586:345" if day == 2 else "572:269")
		return true
	if shown_id == "428:44":
		go_to("laptop:desktop")
		return true
	var screens := [shown_id]
	for i in range(preview_stack.size() - 1, -1, -1):
		screens.append(preview_stack[i].id)
	for id in screens:
		for hit in flow[id].hits:
			if hit.label == "Group 3":
				var action := find_action(hit, "ON_CLICK", "NAVIGATE")
				if not action.is_empty():
					dispatch(action, hit)
					return true
	return false

func interact(action: Dictionary, hit: Dictionary) -> void:
	keyboard_approach = false
	if not hit.get("approach", false) or arthur.backdrop == null:
		dispatch(action, hit)
		return
	var bounds: Rect2 = arthur.backdrop.global_transform.affine_inverse() * hit_rect(hit)
	bounds.position += arthur.camera_origin()
	# A tabletop is inspected from the same horizontal position on the floor.
	if action.to in ["428:44", "569:241", "586:357", "569:219", REFRIGERATOR_TWO, "569:221", "472:12"]:
		bounds.position.y = arthur.FEET_Y - 100
		# Approach the working area of wide furniture before switching to a close-up.
		if action.to in ["569:221", "472:12"]:
			bounds.position.x = bounds.get_center().x - 90
			bounds.size.x = 180
	contact_zone = bounds
	pending_action = action
	if hit.get("door", false) and door_open and action.to == "596:209":
		pending_action = action.duplicate()
		pending_action.to = "601:309"
	arthur.target_x = arthur.floor_x(bounds.get_center().x)


func start_game() -> void:
	arthur.reset_walk()
	day = 1
	has_key = false
	has_beer = false
	door_open = false
	took_medicine = false
	declined_medicine = false
	inspected_desk = false
	go_to(DAY_ONE)

func go_to(id: String, seconds: float = 0.0) -> void:
	pending_action = {}
	close_phone()
	preview_stack.clear()
	match id:
		DAY_TWO:
			day = 2
		FOUND_KEY:
			has_key = true
		FOUND_BEER:
			has_beer = true
		"478:15":
			took_medicine = true
		"486:69":
			declined_medicine = true
		"428:44":
			inspected_desk = true
		USE_KEY:
			has_key = false
			door_open = true
	current_id = id
	_show_screen(id, seconds)
	if id != MENU:
		save_progress()

func save_progress() -> bool:
	if current_id.is_empty() or current_id == MENU:
		return false
	var positions: Dictionary = arthur.positions.duplicate()
	if arthur.backdrop != null:
		positions[arthur.room] = arthur.world_x
	var state := {"version": 1, "screen": current_id, "day": day, "positions": positions,
		"key": has_key, "beer": has_beer, "door": door_open, "medicine": took_medicine,
		"declined": declined_medicine, "desk": inspected_desk}
	var temp := slot_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(state))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok and DirAccess.rename_absolute(temp, slot_path) == OK

func read_progress() -> Dictionary:
	if not FileAccess.file_exists(slot_path): return {}
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(slot_path))
	if not raw is Dictionary: return {}
	var data: Dictionary = raw
	if data.get("version") != 1 or not flow.has(data.get("screen")) or data.screen == MENU:
		return {}
	if data.get("day") not in [1.0, 2.0] or not data.get("positions") is Dictionary:
		return {}
	for key in ["key", "beer", "door", "medicine", "declined", "desk"]:
		if not data.get(key) is bool: return {}
	for x in data.positions.values():
		if typeof(x) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(x)): return {}
	return data

func continue_game() -> void:
	var data := read_progress()
	if data.is_empty(): return
	arthur.reset_walk()
	arthur.positions = data.positions
	day = int(data.day)
	has_key = data.key
	has_beer = data.beer
	door_open = data.door
	took_medicine = data.medicine
	declined_medicine = data.declined
	inspected_desk = data.desk
	go_to(data.screen)

func _show_screen(id: String, seconds: float) -> void:
	clear_highlight()
	timer_serial += 1
	var previous := shown_id
	var old := current_screen
	current_screen = make_scene(id)
	if current_screen == null:
		return
	for child in $Stage.get_children():
		if child != old:
			$Stage.remove_child(child)
			child.queue_free()
	$Stage.add_child(current_screen)
	arthur.enter_screen(current_screen, self)
	shown_id = id
	current_hits = flow[id].hits.duplicate(true)
	for hit in current_hits:
		if find_action(hit, "ON_CLICK").get("to") in ["569:219", REFRIGERATOR_TWO, "569:221", "472:12"]:
			hit.approach = true
	# The first refusal gives way to the recorded locked-door exchange after the pills.
	if id == "596:178" and day == 1 and not took_medicine:
		current_screen.get_node("you_tried_to_open_the_door_handle_but__8").text = "Not now."
		for hit in current_hits:
			var next := find_action(hit, "ON_CLICK", "NAVIGATE")
			if next.get("to") == "596:193": next.to = BEDROOM
	prepare_curtains(id)
	if id in ["472:12", "472:13", "472:14", "483:8", "486:69", "478:15", "486:27", "486:57", "478:5", "478:6"]:
		add_drawer_hud()
	var fading := prepare_mood(id, previous)
	prepare_door(id)
	sound.scene_changed(previous, id, day, took_medicine)
	if arthur.room == &"kitchen":
		var source := "586:345" if day == 2 else "572:269"
		if not current_hits.any(func(h: Dictionary) -> bool: return find_action(h, "ON_CLICK").get("to") in [BEDROOM, "586:368"]):
			for h in flow[source].hits:
				if h.get("door", false):
					var door: Dictionary = h.duplicate(true)
					door.r[0] += 277 - arthur.authored_origin
					current_hits.append(door)
		var window := _action_area(Rect2(24, 106, 478, 620), "569:241" if day == 1 else "586:357", "Window")
		window.space = "room_world"
		window.approach = true
		current_hits.append(window)
	# The fixed phone button is drawn above moving room hotspots.
	for hit in current_hits:
		if not find_action(hit, "ON_CLICK", "OVERLAY").is_empty():
			current_hits.erase(hit)
			current_hits.append(hit)
			break
	update_door_hint()
	add_navigation_arrows()
	sound.set_overlay(phone_id, modal != null)
	if id == MENU and not read_progress().is_empty():
		current_screen.add_continue(current_hits)
	if id == "421:10":
		# Both character HUD frames use the same camera and furniture positions.
		for extra in flow["472:49"].hits:
			if find_action(extra, "ON_CLICK").get("to", "") != "472:12":
				current_hits.append(extra)
	if reduce_motion:
		for sprite in current_screen.find_children("*", "AnimatedSprite2D", true, false):
			if sprite != arthur:
				(sprite as AnimatedSprite2D).stop()
	if id == REFRIGERATOR_TWO:
		var shelves := current_screen.get_node("kuhnya_sceny_1_1") as Sprite2D
		if not (has_key or door_open):
			shelves.texture = preload("res://art/kuhnya_scen_devr_6c8c71d.jpg")
			current_hits.append(_action_area(Rect2(960, 722, 376, 198), FOUND_KEY, "Living room key"))
		elif has_beer:
			shelves.texture = preload("res://art/kuhnya_sceny_pivo_4dfc6f7.jpg")
		else:
			shelves.texture = preload("res://art/kuhnya_scen_klyuch_6f02d18.jpg")
			current_hits.append(_action_area(Rect2(577, 540, 224, 364), FOUND_BEER, "Can of beer"))
	if old != null and is_instance_valid(old):
		if crossing or testing or reduce_motion or seconds <= 0 or id in ["572:247", "572:386", "572:410"] or fading:
			$Stage.remove_child(old)
			old.queue_free()
		else:
			_animate_change(old, current_screen, seconds)
	_schedule_timer(id)

func add_drawer_hud() -> void:
	var bedroom := make_scene(BEDROOM)
	for path in ["ikonka_portreta_nejtral_no_3_3", "mobile_close_3_2"]:
		var icon := bedroom.get_node(path)
		current_screen.add_child(icon.duplicate())
	bedroom.free()
	for hit in flow[BEDROOM].hits:
		if not find_action(hit, "ON_CLICK", "OVERLAY").is_empty():
			current_hits.append(hit.duplicate(true))
			break

func prepare_mood(id: String, previous: String) -> bool:
	if day == 2:
		var night := current_screen.find_child("rectangle_34_*", false, false) as Polygon2D
		if not night and id in ["596:178", "596:193", FOUND_KEY, FOUND_BEER]:
			night = Polygon2D.new()
			night.polygon = PackedVector2Array([Vector2.ZERO, Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)])
			current_screen.add_child(night)
			current_screen.move_child(night, 2)
		if night:
			night.color = Color(0.035, 0.01, 0.092, 0.54)
			var mobile := current_screen.find_child("mobile_close_*", false, false)
			if mobile and mobile.get_index() < night.get_index():
				current_screen.move_child(night, mobile.get_index())

	var smoke := id in ["574:182", "574:194", "574:202"]
	var dark := day == 1 and not took_medicine and id not in [MENU, DAY_ONE, "574:88", "574:159"]
	atmosphere.visible = dark or smoke
	if atmosphere.visible:
		var shader := atmosphere.material as ShaderMaterial
		shader.set_shader_parameter("density", 0.11 if smoke else 0.065)
		shader.set_shader_parameter("shade", 0.10 if smoke else 0.27)
		shader.set_shader_parameter("flicker", 0.0 if reduce_motion else 1.0)
	if reduce_motion or testing: return false
	if id in ["574:88", "584:268"]:
		var title := current_screen.get_child(1) as Node2D
		var timing := float(flow[id].timer.delay)
		title.create_tween().tween_property(title, "modulate:a", 0.0, 0.55).set_delay(timing - 0.55)
	if previous == "478:5" and id == BEDROOM:
		var veil := ColorRect.new()
		veil.color = Color("#020109")
		veil.size = atmosphere.size
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		current_screen.add_child(veil)
		var fade := veil.create_tween()
		fade.tween_property(veil, "modulate:a", 0.0, 0.45).set_delay(0.14)
		fade.tween_callback(veil.queue_free)
		return true
	return false

func prepare_door(id: String) -> void:
	if arthur.room != &"bedroom": return
	var room := arthur.backdrop
	if door_open and id in ["586:368", "601:292"]:
		room.texture = OPEN_ROOM
		return
	if id not in [BEDROOM, "586:368", "596:178", "596:193"]: return
	var focus := Sprite2D.new()
	focus.name = "DoorFocus"
	focus.texture = preload("res://art/door_focus.png")
	focus.centered = false
	focus.scale.x = -1
	focus.position.x = 2626
	room.add_child(focus)
	room.move_child(focus, 0)
	var eye := preload("res://screens/desk_inspect_eye.tscn").instantiate() as Node2D
	eye.position = Vector2(304, 421)
	eye.scale.x = -1
	focus.add_child(eye)
	focus.visible = id in ["596:178", "596:193"]
	for hit in current_hits:
		if hit.label == "Rectangle 35": hit.hover = ["Panorama/DoorFocus"]

func prepare_curtains(id: String) -> void:
	curtain_tween = null
	var panels := current_screen.find_children("kuhnya_sceny_sh_torva_*", "Sprite2D", false, false)
	if panels.is_empty():
		curtain_gather = 0.0
		return
	var target := 0.0
	if id == "572:247": target = 0.58
	elif id in ["572:386", "572:410", "574:103", "574:113", "572:425", "586:357"]: target = 1.0
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://art/curtain.gdshader")
	for panel in panels:
		panel.region_enabled = false
		panel.material = cloth
	var initial := curtain_gather
	curtain_gather = target
	# Both pulls follow the recorded cloth sounds, including in Reduced motion.
	if id in ["572:247", "572:386"]:
		cloth.set_shader_parameter("gathered", initial)
		curtain_tween = current_screen.create_tween()
		curtain_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		curtain_tween.tween_property(cloth, "shader_parameter/gathered", target, CURTAIN_PULL)
	else:
		cloth.set_shader_parameter("gathered", target)

func add_navigation_arrows() -> void:
	for node in current_screen.get_children():
		if node is Sprite2D and str(node.name).begins_with("arrow_"):
			node.texture = ARROW
			node.material = preload("res://art/arrow_contrast.tres")
	for hit in current_hits:
		if hit.label == "Group 3" and not find_action(hit, "ON_CLICK", "NAVIGATE").is_empty():
			var arrow := Sprite2D.new()
			arrow.texture = ARROW
			arrow.material = preload("res://art/arrow_contrast.tres")
			arrow.scale = Vector2(0.20, 0.20)
			arrow.position = hit_rect(hit).get_center()
			current_screen.add_child(arrow)

func _animate_change(old: Node2D, fresh: Node2D, seconds: float) -> void:
	var tween := fresh.create_tween().set_parallel(true)
	var duration := seconds
	var previous: Dictionary = {}
	for item in old.get_children():
		if item is Sprite2D and item.visible and item.texture:
			var key: String = item.texture.resource_path
			if not previous.has(key): previous[key] = []
			previous[key].append(item)
	for item in fresh.get_children():
		if item == arthur.backdrop or arthur.scenery.has(item): continue
		if item is not Sprite2D or not item.visible or not item.texture:
			continue
		var peers: Array = previous.get(item.texture.resource_path, [])
		if peers.is_empty(): continue
		var before := peers.pop_front() as Sprite2D
		if not before.transform.is_equal_approx(item.transform):
			var destination: Transform2D = item.transform
			item.transform = before.transform
			if arthur.room == &"kitchen":
				tween.tween_method(_spring_transform.bind(item, before.transform, destination), 0.0, 1.0, duration)
			else:
				tween.tween_property(item, "transform", destination, duration).set_trans(Tween.TRANS_SINE)
		if before.region_enabled and item.region_enabled and before.region_rect.size.is_equal_approx(item.region_rect.size) and not before.region_rect.position.is_equal_approx(item.region_rect.position):
			var target: Rect2 = item.region_rect
			item.region_rect = before.region_rect
			tween.tween_property(item, "region_rect", target, duration).set_trans(Tween.TRANS_SINE)
	fresh.modulate.a = 0.0
	tween.tween_property(fresh, "modulate:a", 1.0, duration)
	var previous_screen := weakref(old) as WeakRef
	tween.chain().tween_callback(func() -> void:
		var retired := previous_screen.get_ref() as Node2D
		if retired:
			retired.queue_free()
	)

# Figma Gentle Spring: mass 1, stiffness 100, damping 15.
func _spring_transform(t: float, sprite: Sprite2D, start: Transform2D, finish: Transform2D) -> void:
	var omega := sqrt(43.75)
	var weight := 1.0 - exp(-7.5 * t) * (cos(omega * t) + 7.5 / omega * sin(omega * t))
	sprite.transform = start.interpolate_with(finish, weight) if t < 1.0 else finish

func _schedule_timer(id: String) -> void:
	if testing or modal or not flow[id].has("timer"):
		return
	var serial := timer_serial
	var a: Dictionary = flow[id].timer
	get_tree().create_timer(float(a.delay)).timeout.connect(func() -> void:
		if serial == timer_serial and shown_id == id and not modal:
			dispatch(a, {})
	)

func _action_area(rect: Rect2, to: String, label: String) -> Dictionary:
	return {"r":[rect.position.x, rect.position.y, rect.size.x, rect.size.y], "label":label,
		"a":[{"event":"ON_CLICK", "type":"NAVIGATE", "to":to, "time":0.2}]}

func hit_rect(hit: Dictionary, screen: Node2D = null) -> Rect2:
	var area: Array = hit.r
	var rect := Rect2(float(area[0]), float(area[1]), float(area[2]), float(area[3]))
	if hit.get("space") == "room_world":
		if screen == null and arthur.backdrop:
			return arthur.backdrop.transform * rect
		return rect
	if hit.get("space", "") == "panorama":
		var view := screen if screen != null else current_screen
		var panorama := view.get_node("Panorama") as Sprite2D
		return panorama.transform * rect
	if screen == null and not phone_screen and arthur.room == &"kitchen" and not str(hit.label).begins_with("mobile") and find_action(hit, "MOUSE_ENTER").is_empty():
		rect.position.x += arthur.authored_origin - arthur.camera_offset
	return rect

# Silhouette in the desk outline texture, measured from its upper-left corner.
var desk_shape :=  PackedVector2Array([
	Vector2(15, 220), Vector2(20, 74), Vector2(59, 51), Vector2(235, 55),
	Vector2(239, 14), Vector2(375, 10), Vector2(378, 48), Vector2(444, 77),
	Vector2(449, 226), Vector2(432, 233), Vector2(383, 199), Vector2(385, 148),
	Vector2(375, 148), Vector2(372, 244), Vector2(258, 244), Vector2(256, 150),
	Vector2(83, 150), Vector2(76, 196), Vector2(33, 222)
])

func pointer_hits(hit: Dictionary, point: Vector2) -> bool:
	var rect := hit_rect(hit)
	if not rect.has_point(point):
		return false
	if hit.get("shape") == "desk":
		return Geometry2D.is_point_in_polygon(point - rect.position, desk_shape)
	return true

func targets() -> Array:
	return phone_hits if phone_screen else current_hits

func find_action(hit: Dictionary, event: String, kind: String = "") -> Dictionary:
	for action in hit.a:
		if action.event == event and (kind.is_empty() or action.type == kind):
			return action
	return {}

func clear_highlight() -> void:
	var active := phone_screen if phone_screen else current_screen
	if active and is_instance_valid(active) and not highlighted.is_empty():
		for name_in_scene in highlighted.get("normal", []):
			var node := active.get_node_or_null(NodePath(name_in_scene))
			if node: node.visible = true
		for name_in_scene in highlighted.get("hover", []):
			var node := active.get_node_or_null(NodePath(name_in_scene))
			if node: node.visible = false
	highlighted = {}

func highlight(hit: Dictionary) -> void:
	if hit == highlighted:
		return
	clear_highlight()
	var active := phone_screen if phone_screen else current_screen
	if active == null:
		return
	for name_in_scene in hit.get("normal", []):
		var node := active.get_node_or_null(NodePath(name_in_scene))
		if node: node.visible = false
	for name_in_scene in hit.get("hover", []):
		var node := active.get_node_or_null(NodePath(name_in_scene))
		if node: node.visible = true
	highlighted = hit

func move_pointer(pos: Vector2) -> void:
	last_pointer = pos
	if crossing or intro or modal or not pending_action.is_empty():
		return
	if current_screen is TitleMenu:
		current_screen.set_gaze(current_screen.gaze_at(pos), reduce_motion)
	if not phone_screen:
		while not preview_stack.is_empty() and not (preview_stack.back().rect as Rect2).has_point(pos):
			var prior: Dictionary = preview_stack.pop_back()
			_show_screen(prior.id, 0.12)
	var point := pos - phone_screen.position if phone_screen else pos
	var over: Dictionary = {}
	var hand := false
	var fields := targets()
	for index in range(fields.size() - 1, -1, -1):
		var h: Dictionary = fields[index]
		if not pointer_hits(h, point):
			continue
		hand = hand or not find_action(h, "ON_CLICK").is_empty()
		if not find_action(h, "ON_CLICK", "OVERLAY").is_empty():
			break
		if over.is_empty() and h.has("hover") and not h.hover.is_empty():
			over = h
			if h.get("shape") == "desk": break
		if not phone_screen:
			var pan := find_action(h, "MOUSE_ENTER", "NAVIGATE")
			if not pan.is_empty() and pan.to != shown_id:
				go_to(pan.to, pan.time)
				return
			var preview := find_action(h, "ON_HOVER", "NAVIGATE")
			if not preview.is_empty() and preview.to != shown_id:
				preview_stack.append({"id":shown_id, "rect":hit_rect(h)})
				_show_screen(preview.to, preview.time)
				return
	highlight(over)
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hand else Input.CURSOR_ARROW)

func click_at(pos: Vector2) -> void:
	if crossing or intro or modal:
		return
	if not pending_action.is_empty():
		arthur.target_x = arthur.world_x
		pending_action = {}
	if phone_icon and phone_icon.get_rect().has_point(phone_icon.to_local(pos)):
		close_phone()
		return
	var point := pos - phone_screen.position if phone_screen else pos
	var fields := targets()
	for index in range(fields.size() - 1, -1, -1):
		var h: Dictionary = fields[index]
		if pointer_hits(h, point):
			var a := find_action(h, "ON_CLICK")
			if not a.is_empty():
				interact(a, h)
				return
	if phone_screen and not Rect2(0, 97, 632, 1581).has_point(point):
		close_phone()
	elif not phone_screen:
		# A tap can reveal a hotspot that the desktop prototype opens on hover.
		var before := shown_id
		move_pointer(pos)
		if shown_id != before:
			for h in current_hits:
				var a := find_action(h, "ON_CLICK")
				if not a.is_empty() and pointer_hits(h, point):
					interact(a, h)
					return
		if shown_id == before:
			arthur.walk_to(pos)

func dispatch(a: Dictionary, h: Dictionary) -> void:
	var id := str(a.to)
	match str(a.type):
		"LAPTOP_NOTE":
			var note := current_screen.get_node("BandNote") as ColorRect
			note.visible = not note.visible
			current_screen.get_node("MusicFolder").visible = not note.visible
			h.r = [482, 310, 848, 332] if note.visible else [475, 310, 330, 90]
		"OVERLAY":
			if id == PHONE_ONE and day == 2:
				id = PHONE_TWO
			var ofs: Array = a.get("offset", [-632, -943])
			phone_origin = hit_rect(h).position + Vector2(float(ofs[0]), float(ofs[1]))
			open_phone(id, true, float(a.get("time", 1.022)))
		"PHONE":
			open_phone(id, false)
		"NAVIGATE":
			match id:
				"@settings": open_panel("settings")
				"@quit": get_tree().quit()
				"@continue": continue_game()
				DAY_ONE:
					if read_progress().is_empty(): start_game()
					else: open_panel("new_game")
				_:
					if id == "572:269" and day == 2:
						id = "586:345"
					elif id == "569:237" and (has_key or door_open):
						id = "569:229" if has_beer else "569:231"
					elif id == "472:12" and took_medicine:
						id = "478:5"
					elif id == "596:209" and door_open:
						id = "601:292"
					elif id == "596:209" and not has_key:
						id = "596:178"
					elif id == "560:449" and day == 2:
						id = "586:368"
					elif day == 2 and shown_id in [FOUND_KEY, FOUND_BEER] and id in ["569:231", "569:229"]:
						id = REFRIGERATOR_TWO
					elif id == FOUND_KEY and (has_key or door_open):
						id = "569:231" if day == 1 else REFRIGERATOR_TWO
					elif id == FOUND_BEER and has_beer:
						id = "569:229"
					go_to(id, float(a.get("time", 0)))

func open_phone(id: String, animate: bool, duration: float = 0.0) -> void:
	clear_highlight()
	_clear_layer($Phone)
	$Stage.modulate = Color(0.48, 0.48, 0.48)
	phone_id = id
	phone_screen = make_scene(id)
	$Phone.add_child(phone_screen)
	phone_screen.position = phone_origin
	phone_hits = flow[id].hits
	if id in [PHONE_ONE, PHONE_TWO]:
		for y in [420, 506, 591]:
			var rule := Line2D.new()
			rule.default_color = Color(0.16, 0.34, 0.29, 0.7)
			rule.width = 2.0
			rule.antialiased = true
			rule.points = PackedVector2Array([Vector2(149, y), Vector2(300, y + 1), Vector2(454, y)])
			phone_screen.add_child(rule)
	phone_icon = null
	for child in current_screen.get_children():
		if child is Sprite2D and child.texture == CLOSED_PHONE:
			phone_icon = Sprite2D.new()
			phone_icon.texture = OPEN_PHONE
			phone_icon.centered = child.centered
			$Phone.add_child(phone_icon)
			phone_icon.global_transform = child.global_transform
			child.hide()
			break
	sound.set_overlay(phone_id, modal != null)
	if id == "560:678":
		if inspected_desk: phone_screen.get_node("look_around_the_room_6").text = "Desk inspected"
		if took_medicine: phone_screen.get_node("take_antidepressants_7").text = "Medicine taken"
		elif declined_medicine: phone_screen.get_node("take_antidepressants_7").text = "Medicine postponed"
	elif id == "586:300":
		var entry := "Find the living room key"
		if door_open: entry = "Completed: Living room unlocked"
		elif has_key: entry = "Key found. Unlock the living room."
		var objective = phone_screen.get_node("find_a_key_living_room_6")
		objective.text = entry
		if took_medicine or declined_medicine:
			var note = objective.duplicate()
			note.position.y += 105
			note.text = "Day 1: Medicine taken" if took_medicine else "Day 1: Medicine postponed"
			phone_screen.add_child(note)
	if id in PHONE_INVENTORIES:
		_populate_inventory()
	if animate and not (testing or reduce_motion):
		phone_screen.position.y = get_viewport_rect().size.y
		phone_screen.create_tween().tween_property(phone_screen, "position", phone_origin, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _populate_inventory() -> void:
	var item_scene := make_scene("586:277")
	for item in item_scene.get_children():
		if item is not Sprite2D or not item.texture:
			continue
		var asset := String(item.texture.resource_path).get_file()
		if not (asset.begins_with("key_") or asset.begins_with("beer_")):
			continue
		var existing := phone_screen.get_node_or_null(NodePath(String(item.name)))
		if existing: existing.visible = false
		if (asset.begins_with("key_") and has_key) or (asset.begins_with("beer_") and has_beer):
			var copy := item.duplicate() as Sprite2D
			phone_screen.add_child(copy)
	item_scene.free()

func close_phone() -> void:
	$Stage.modulate = Color.WHITE
	if phone_screen:
		clear_highlight()
		_clear_layer($Phone)
	phone_icon = null
	if is_instance_valid(current_screen):
		for child in current_screen.get_children():
			if child is Sprite2D and child.texture == CLOSED_PHONE: child.show()
	phone_screen = null
	phone_id = ""
	phone_hits = []
	sound.set_overlay(phone_id, modal != null)

func open_panel(kind: String) -> void:
	if curtain_tween and curtain_tween.is_running(): curtain_tween.pause()
	timer_serial += 1
	if modal:
		modal.queue_free()
	modal = UI.new()
	$Interface.add_child(modal)
	modal.setup(self, kind)
	sound.set_overlay(phone_id, true)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func close_panel() -> void:
	if curtain_tween and curtain_tween.is_valid(): curtain_tween.play()
	if modal:
		$Interface.remove_child(modal)
		modal.queue_free()
		modal = null
	sound.set_overlay(phone_id, false)
	_schedule_timer(shown_id)

func set_fullscreen(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	var mode := Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
	if window.mode == mode:
		return
	if window.mode == Window.MODE_WINDOWED:
		windowed_size = window.size
	window.mode = mode
	if not enabled:
		window.size = windowed_size.min(DisplayServer.screen_get_usable_rect(window.current_screen).size)

func save_settings(fullscreen: bool) -> void:
	var config := ConfigFile.new()
	config.set_value("display", "fullscreen", fullscreen)
	config.set_value("display", "reduce_motion", reduce_motion)
	config.save("user://settings.cfg")

func _unhandled_input(event: InputEvent) -> void:
	if crossing:
		get_viewport().set_input_as_handled()
		return
	if intro:
		var skip: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_SPACE, KEY_ESCAPE]
		if skip or (intro_elapsed >= 0.85 and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			end_intro()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if modal:
			close_panel()
		elif phone_screen:
			close_phone()
		elif shown_id != MENU and not return_from_inspection():
			open_panel("pause")
		get_viewport().set_input_as_handled()
		return
	if modal:
		return
	if event is InputEventMouseMotion:
		move_pointer(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		click_at(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("step_back"):
			step_back()
		elif event.is_action_pressed("use_nearby") and not phone_screen:
			use_nearby()
		elif event.keycode == KEY_SPACE and not phone_screen and advance_dialogue():
			get_viewport().set_input_as_handled()
		elif not phone_screen and event.keycode in [KEY_ENTER, KEY_SPACE] and flow[shown_id].has("timer"):
			# Skip the wait between pulls, never jump the cloth to its end position.
			if not curtain_tween or not curtain_tween.is_running():
				dispatch(flow[shown_id].timer, {})


func advance_dialogue() -> bool:
	for hit in current_hits:
		if hit.label == "arrow 2":
			var action := find_action(hit, "ON_CLICK", "NAVIGATE")
			if not action.is_empty():
				dispatch(action, hit)
				return true
	return false

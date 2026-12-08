extends Node2D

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
var highlighted: Dictionary = {}
var focus_index := -1:
	set(value):
		focus_index = value
		if is_node_ready():
			_update_focus_mark()
var day := 1
var has_key := false
var has_beer := false
var door_open := false
var took_medicine := false
var testing := false
var reduce_motion := false
var modal: Control
var timer_serial := 0
var scene_cache: Dictionary = {}

func _ready() -> void:
	flow = JSON.parse_string(FileAccess.get_file_as_string("res://data/flow.json"))
	testing = "--verify" in OS.get_cmdline_user_args()
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		reduce_motion = bool(config.get_value("display", "reduce_motion", false))
		if not testing and bool(config.get_value("display", "fullscreen", false)):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(preload("res://art/inspect_cursor.png"), Input.CURSOR_POINTING_HAND, Vector2(2, 3))
	if "--flow=1" in OS.get_cmdline_user_args() and not testing:
		go_to("421:10")
	else:
		go_to(MENU)
	if testing:
		call_deferred("_run_verification")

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

func start_game() -> void:
	day = 1
	has_key = false
	has_beer = false
	door_open = false
	took_medicine = false
	go_to(DAY_ONE)

func go_to(id: String, seconds: float = 0.0) -> void:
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
		USE_KEY:
			has_key = false
			door_open = true
	current_id = id
	_show_screen(id, seconds)

func _show_screen(id: String, seconds: float) -> void:
	clear_highlight()
	timer_serial += 1
	var old := current_screen
	current_screen = make_scene(id)
	if current_screen == null:
		return
	for child in $Stage.get_children():
		if child != old:
			$Stage.remove_child(child)
			child.queue_free()
	$Stage.add_child(current_screen)
	shown_id = id
	current_hits = flow[id].hits.duplicate(true)
	if id == "421:10":
		# Both character HUD frames use the same camera and furniture positions.
		for extra in flow["472:49"].hits:
			if find_action(extra, "ON_CLICK").get("to", "") != "472:12":
				current_hits.append(extra)
	if reduce_motion:
		for layer in current_screen.get_children():
			if layer is AnimatedSprite2D:
				layer.stop()
	if id == REFRIGERATOR_TWO and not (has_key or door_open):
		current_hits.append(_action_area(Rect2(910, 590, 500, 360), FOUND_KEY, "Living room key"))
	if old != null and is_instance_valid(old):
		if testing or reduce_motion or seconds <= 0:
			$Stage.remove_child(old)
			old.queue_free()
		else:
			_animate_change(old, current_screen, seconds)
	focus_index = -1
	_schedule_timer(id)

func _animate_change(old: Node2D, fresh: Node2D, seconds: float) -> void:
	var tween := fresh.create_tween().set_parallel(true)
	var duration := minf(seconds, 0.60)
	var previous: Dictionary = {}
	for item in old.get_children():
		if item is Sprite2D and item.visible and item.texture:
			var key: String = item.texture.resource_path
			if not previous.has(key): previous[key] = []
			previous[key].append(item)
	for item in fresh.get_children():
		if item is not Sprite2D or not item.visible or not item.texture:
			continue
		var peers: Array = previous.get(item.texture.resource_path, [])
		if peers.is_empty(): continue
		var before := peers.pop_front() as Sprite2D
		if not before.transform.is_equal_approx(item.transform):
			var destination: Transform2D = item.transform
			item.transform = before.transform
			tween.tween_property(item, "transform", destination, duration).set_trans(Tween.TRANS_SINE)
		if before.region_enabled and item.region_enabled and before.region_rect.size.is_equal_approx(item.region_rect.size) and not before.region_rect.position.is_equal_approx(item.region_rect.position):
			var target: Rect2 = item.region_rect
			item.region_rect = before.region_rect
			tween.tween_property(item, "region_rect", target, duration).set_trans(Tween.TRANS_SINE)
	fresh.modulate.a = 0.0
	tween.tween_property(fresh, "modulate:a", 1.0, duration)
	tween.chain().tween_callback(func() -> void:
		if is_instance_valid(old):
			old.queue_free()
	)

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

func hit_rect(hit: Dictionary) -> Rect2:
	var area: Array = hit.r
	return Rect2(float(area[0]), float(area[1]), float(area[2]), float(area[3]))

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
	if modal:
		return
	if not phone_screen:
		while not preview_stack.is_empty() and not (preview_stack.back().rect as Rect2).has_point(pos):
			var prior: Dictionary = preview_stack.pop_back()
			_show_screen(prior.id, 0.12)
	var point := pos - phone_origin if phone_screen else pos
	var over: Dictionary = {}
	var hand := false
	var fields := targets()
	for index in range(fields.size() - 1, -1, -1):
		var h: Dictionary = fields[index]
		if not hit_rect(h).has_point(point):
			continue
		hand = hand or not find_action(h, "ON_CLICK").is_empty()
		if over.is_empty() and h.has("hover") and not h.hover.is_empty():
			over = h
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
	if modal:
		return
	var point := pos - phone_origin if phone_screen else pos
	var fields := targets()
	for index in range(fields.size() - 1, -1, -1):
		var h: Dictionary = fields[index]
		if hit_rect(h).has_point(point):
			var a := find_action(h, "ON_CLICK")
			if not a.is_empty():
				dispatch(a, h)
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
				if not a.is_empty() and hit_rect(h).has_point(point):
					dispatch(a, h)
					return

func dispatch(a: Dictionary, h: Dictionary) -> void:
	var id := str(a.to)
	match str(a.type):
		"OVERLAY":
			var ofs: Array = a.get("offset", [-632, -943])
			phone_origin = hit_rect(h).position + Vector2(float(ofs[0]), float(ofs[1]))
			open_phone(id, true)
		"PHONE":
			open_phone(id, false)
		"NAVIGATE":
			match id:
				"@settings": open_panel("settings")
				"@quit": get_tree().quit()
				DAY_ONE: start_game()
				_:
					if id == "472:12" and took_medicine:
						id = "478:5"
					elif id == "596:209" and door_open:
						id = "601:292"
					elif id == "596:209" and not has_key:
						id = "596:178"
					elif id == "560:718" and day == 2:
						id = "586:377"
					elif id == "560:449" and day == 2:
						id = "586:368"
					elif id == "569:231" and day == 2 and shown_id == FOUND_KEY:
						id = REFRIGERATOR_TWO
					elif id == FOUND_KEY and (has_key or door_open):
						id = "569:231" if day == 1 else REFRIGERATOR_TWO
					elif id == FOUND_BEER and has_beer:
						id = "569:229"
					go_to(id, float(a.get("time", 0)))

func open_phone(id: String, animate: bool) -> void:
	clear_highlight()
	_clear_layer($Phone)
	phone_id = id
	phone_screen = make_scene(id)
	$Phone.add_child(phone_screen)
	phone_screen.position = phone_origin
	phone_hits = flow[id].hits
	focus_index = -1
	if id in PHONE_INVENTORIES:
		_populate_inventory()
	if animate and not (testing or reduce_motion):
		phone_screen.position.y += 400
		phone_screen.create_tween().tween_property(phone_screen, "position", phone_origin, 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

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
	if phone_screen:
		clear_highlight()
		_clear_layer($Phone)
	phone_screen = null
	phone_id = ""
	phone_hits = []
	focus_index = -1

func open_panel(kind: String) -> void:
	timer_serial += 1
	if modal:
		modal.queue_free()
	modal = UI.new()
	$Interface.add_child(modal)
	modal.setup(self, kind)
	focus_index = -1
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func close_panel() -> void:
	if modal:
		$Interface.remove_child(modal)
		modal.queue_free()
		modal = null
	_schedule_timer(shown_id)

func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("display", "fullscreen", DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
	config.set_value("display", "reduce_motion", reduce_motion)
	config.save("user://settings.cfg")

func _focus_options() -> Array:
	var result: Array = []
	for h in targets():
		if not find_action(h, "ON_CLICK").is_empty() or not find_action(h, "ON_HOVER", "NAVIGATE").is_empty() or not find_action(h, "MOUSE_ENTER", "NAVIGATE").is_empty():
			result.append(h)
	return result

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if modal:
			close_panel()
		elif phone_screen:
			close_phone()
		else:
			open_panel("pause")
		get_viewport().set_input_as_handled()
		return
	if modal:
		return
	if event is InputEventMouseMotion:
		focus_index = -1
		queue_redraw()
		move_pointer(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		click_at(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		var options := _focus_options()
		if event.keycode == KEY_TAB and not options.is_empty():
			focus_index = posmod(focus_index + (-1 if event.shift_pressed else 1), options.size())
			highlight(options[focus_index])
			queue_redraw()
		elif event.keycode in [KEY_ENTER, KEY_SPACE]:
			if focus_index >= 0 and focus_index < options.size():
				var h: Dictionary = options[focus_index]
				var a := find_action(h, "ON_CLICK")
				if not a.is_empty(): dispatch(a, h)
				else: move_pointer(hit_rect(h).get_center() + (phone_origin if phone_screen else Vector2.ZERO))
			elif flow[shown_id].has("timer"):
				dispatch(flow[shown_id].timer, {})

func _update_focus_mark() -> void:
	var mark: ReferenceRect = $Interface/KeyboardFocus
	mark.visible = focus_index >= 0 and not modal
	if mark.visible:
		var options := _focus_options()
		if focus_index < options.size():
			var rect := hit_rect(options[focus_index])
			mark.position = rect.position + (phone_origin if phone_screen else Vector2.ZERO)
			mark.size = rect.size

extends RefCounted

var game: Node
var failed: Array[String] = []

func check(ok: bool, message: String) -> void:
	if not ok:
		failed.append(message)
		push_error(message)

func activate(target: String, event: String = "ON_CLICK") -> bool:
	var fields: Array = game.targets()
	for h in fields:
		for a in h.a:
			if a.event != event or a.to != target:
				continue
			var p: Vector2 = game.hit_rect(h).get_center()
			if game.phone_screen: p += game.phone_origin
			if event == "ON_CLICK": game.click_at(p)
			elif event == "AFTER_TIMEOUT": game.dispatch(a, h)
			else: game.move_pointer(p)
			return game.shown_id == target or game.phone_id == target
	return false

func step(target: String, event: String = "ON_CLICK") -> void:
	var from := str(game.shown_id)
	check(activate(target, event), "Cannot take %s from %s to %s (got %s)" % [event, from, target, game.shown_id])

func run(owner_game: Node) -> void:
	game = owner_game
	for id in game.flow:
		var screen: Node2D = game.make_scene(id)
		check(screen != null and screen.get_child_count() > 0, "Empty screen " + id)
		if screen == null: continue
		for h in game.flow[id].hits:
			var rect: Rect2 = game.hit_rect(h)
			check(rect.has_area(), "Empty hotspot in " + id)
			for a in h.a:
				if a.type in ["NAVIGATE", "OVERLAY", "PHONE"] and not str(a.to).begins_with("@"):
					check(game.flow.has(a.to), "Missing target " + a.to)
			for path in h.get("normal", []) + h.get("hover", []):
				check(screen.has_node(NodePath(path)), "Missing visual state " + path)
		screen.free()
	game.go_to(game.MENU)
	game.move_pointer(Vector2(320, 705))
	game.click_at(Vector2(320, 705))
	check(game.modal != null, "Settings button did not open")
	game.close_panel()
	game.move_pointer(Vector2(320, 500))
	step(game.DAY_ONE)
	step("574:88", "AFTER_TIMEOUT")
	step(game.BEDROOM, "AFTER_TIMEOUT")
	step(game.PHONE_ONE)
	step("560:642")
	step(game.PHONE_ONE)
	step("560:524")
	step(game.PHONE_ONE)
	step("560:678")
	game.click_at(Vector2(25, 25))
	check(game.phone_screen == null, "Phone did not close on an outside click")
	step("565:725", "ON_HOVER")
	step("472:12")
	step("472:14", "ON_HOVER")
	step("483:8")
	step("486:69")
	game.go_to("483:8")
	step("478:15")
	check(game.took_medicine, "Medicine choice was lost")
	game.go_to("565:725")
	activate("472:12")
	check(game.shown_id == "478:5", "The medicine reappeared in the nightstand")
	game.go_to(game.BEDROOM)
	step("572:269")
	step("572:356", "ON_HOVER")
	step("569:219")
	step("569:237")
	step(game.FOUND_KEY)
	check(game.has_key, "Key pickup failed")
	step("569:231")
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
	step("574:182")
	step("574:194")
	step("574:202")
	step(game.DAY_TWO)
	step("584:268", "AFTER_TIMEOUT")
	step("586:334", "AFTER_TIMEOUT")
	check(game.day == 2, "Second day failed")
	step("586:345", "MOUSE_ENTER")
	step("586:368")
	step("586:377", "MOUSE_ENTER")
	step("596:209")
	step(game.USE_KEY)
	check(game.door_open and not game.has_key, "Key was not consumed")
	step("601:266", "AFTER_TIMEOUT")
	step("601:279")
	step("601:292")
	step("601:309")
	step("601:320", "MOUSE_ENTER")
	game.start_game()
	check(not game.has_key and not game.has_beer and not game.door_open and game.day == 1, "A new game retained inventory")
	game.go_to(game.DAY_TWO)
	game.go_to("586:377")
	activate("596:209")
	check(game.shown_id == "596:178", "Locked door opened without a key")
	game.go_to(game.REFRIGERATOR_TWO)
	step(game.FOUND_KEY)
	activate("569:231")
	check(game.shown_id == game.REFRIGERATOR_TWO and game.has_key, "Second-day key recovery failed")
	game.go_to("421:10")
	step("472:101")
	step("472:49")
	step("517:20")
	step("472:49")
	game.go_to(game.MENU)
	await game.get_tree().process_frame
	if failed.is_empty(): print("ALA_NOCTIS_VERIFY_OK screens=", game.flow.size())
	else: print("ALA_NOCTIS_VERIFY_FAILED count=", failed.size())
	game.get_tree().quit(0 if failed.is_empty() else 1)

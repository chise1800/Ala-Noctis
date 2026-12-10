extends AnimatedSprite2D

const FRAMES := preload("res://art/arthur/arthur.tres")
const WALK_SPEED := 460.0
const FEET_Y := 917.0
# Horizontal travel limits at sole height in each original room texture.
const FLOOR_LIMITS := {
	&"bedroom": Vector2(300, 2300),
	&"kitchen": Vector2(175, 1880),
	&"living_room": Vector2(280, 2310),
}

var backdrop: Sprite2D
var room: StringName
var positions: Dictionary = {}
var world_x := 0.0
var target_x := 0.0
var camera_offset := 0.0
var authored_origin := 0.0
var scenery: Dictionary = {}
var facing := 0.0

func _ready() -> void:
	sprite_frames = FRAMES
	centered = false
	# All source frames share a canvas. Anchor that canvas at the soles.
	offset = Vector2(-192, -739)
	scale = Vector2.ONE * (0.88 * 0.90)
	hide()

func reset_walk() -> void:
	positions.clear()
	room = &""
	target_x = world_x

func enter_screen(screen: Node2D, parking: Node2D) -> void:
	var next_room: StringName = &"bedroom"
	var next := screen.get_node_or_null("Panorama") as Sprite2D
	var start_x := 1380.0
	if next == null:
		next_room = &"kitchen"
		next = screen.get_node_or_null("rooms_kuhnya_1_1") as Sprite2D
		start_x = 1080.0
	if next == null:
		next_room = &"living_room"
		next = screen.get_node_or_null("rooms_gostinaya_2_0") as Sprite2D
		start_x = 1250.0
	scenery.clear()
	backdrop = next
	if backdrop == null:
		room = &""
		if get_parent() != parking:
			reparent(parking, false)
		hide()
		stop()
		return
	var entered := room != next_room
	if entered:
		room = next_room
		world_x = floor_x(float(positions.get(room, start_x)))
		target_x = world_x
		play(&"idle")
	reparent(backdrop, false)
	backdrop.move_child(self, 1 if backdrop.has_node("DeskOutline") else 0)
	authored_origin = backdrop.region_rect.position.x if backdrop.region_enabled else -backdrop.position.x
	backdrop.region_enabled = false
	if room == &"kitchen":
		for node in screen.get_children():
			if node == backdrop or not (node is Sprite2D or node is AnimatedSprite2D):
				continue
			if str(node.name).begins_with("mobile_") or str(node.name).begins_with("ikonka_"):
				continue
			scenery[node] = node.position.x + authored_origin
	if entered:
		facing = 0.0
		camera_offset = camera_target()
	apply_camera()
	show()
	place_on_floor()

func apply_camera() -> void:
	backdrop.position.x = -camera_offset
	for node in scenery:
		node.position.x = float(scenery[node]) - camera_offset

func camera_origin() -> Vector2:
	return backdrop.region_rect.position if backdrop.region_enabled else Vector2.ZERO

func camera_target() -> float:
	var width := get_viewport_rect().size.x
	return clampf(world_x + facing * 175.0 - width * 0.5, 0.0, maxf(0, backdrop.texture.get_width() - width))

func place_on_floor() -> void:
	position = Vector2(world_x, FEET_Y) - camera_origin()

func floor_x(x: float) -> float:
	var limits: Vector2 = FLOOR_LIMITS[room]
	return clampf(x, limits.x, limits.y)

func walk_to(point: Vector2) -> void:
	if backdrop == null:
		return
	var local := backdrop.to_local(point) + camera_origin()
	if local.y >= 790.0 and local.y <= backdrop.texture.get_height():
		target_x = floor_x(local.x)

func advance(delta: float, blocked: bool) -> void:
	if backdrop == null:
		return
	speed_scale = 0.0 if blocked else 1.0
	if not blocked:
		var direction := signf(target_x - world_x)
		if direction != 0.0: facing = direction
		world_x = move_toward(world_x, target_x, delta * WALK_SPEED)
		var clip: StringName = &"idle"
		if not is_equal_approx(world_x, target_x):
			clip = &"walk_left" if direction < 0.0 else &"walk_right"
		if animation != clip or not is_playing():
			play(clip)
		positions[room] = world_x
		camera_offset = lerpf(camera_offset, camera_target(), 1.0 - exp(-5.0 * delta))
		apply_camera()
	place_on_floor()

extends Node2D

var gaze_tween: Tween

func gaze_at(point: Vector2) -> Vector2:
	var delta := point - Vector2(1485, 590)
	return (delta / Vector2(730, 450)).limit_length(1.0) * Vector2(45, 18)

func set_gaze(offset: Vector2, reduced_motion: bool) -> void:
	if gaze_tween:
		gaze_tween.kill()
	if reduced_motion:
		$Eyes.position = offset
		return
	gaze_tween = create_tween()
	gaze_tween.tween_property($Eyes, "position", offset, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func add_continue(hits: Array) -> void:
	# Fit four rows beneath the title while retaining the illustrated brushwork.
	for child in get_children():
		if child is Node2D and (str(child.name).contains("Brush") or child.get_script() == preload("res://game/lettering.gd")):
			child.position.y = 585.0 + (child.position.y - 402.0) * 0.72
			child.scale *= 0.85
	for hit in hits:
		hit.r[1] = 585.0 + (float(hit.r[1]) - 402.0) * 0.72
		hit.r[2] *= 0.85
		hit.r[3] *= 0.72
	for pair in [["NewGameBrush", "ContinueBrush"], ["NewGameBrushRed", "ContinueBrushRed"], ["new_game_7", "ContinueLabel"]]:
		var copy := get_node(pair[0]).duplicate() as Node2D
		copy.name = pair[1]
		copy.position.y -= 166.0
		if copy.name == &"ContinueLabel": copy.set("text", "Continue")
		add_child(copy)
	var action: Dictionary = hits[0].duplicate(true)
	action.r[1] -= 166.0
	action.label = "Continue"
	action.hover = ["ContinueBrushRed"]
	action.a[0].to = "@continue"
	hits.append(action)

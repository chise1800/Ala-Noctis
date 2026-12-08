extends Node2D

var gaze_tween: Tween

func set_gaze(offset: Vector2, reduced_motion: bool) -> void:
	if gaze_tween:
		gaze_tween.kill()
	if reduced_motion:
		$Eyes.position = offset
		return
	gaze_tween = create_tween()
	gaze_tween.tween_property($Eyes, "position", offset, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

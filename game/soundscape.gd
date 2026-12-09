extends AudioStreamPlayer

const TRACKS := {
	"theme": preload("res://audio/theme.ogg"), "birds": preload("res://audio/birds.ogg"),
	"riser": preload("res://audio/riser.ogg"), "heartbeat": preload("res://audio/heartbeat.ogg"),
	"monitor": preload("res://audio/monitor.ogg"), "racing": preload("res://audio/racing.ogg"),
	"static": preload("res://audio/static.ogg"), "breath": preload("res://audio/breath.ogg")
}
var cue := ""

func _ready() -> void:
	finished.connect(func() -> void:
		if cue in ["theme", "birds", "monitor"]: play()
	)

func select(screen: String, phone: String, paused: bool) -> void:
	var next := ""
	if phone in ["560:642", "586:285"]:
		next = "monitor"
	elif phone.is_empty():
		match screen:
			"490:147": next = "theme"
			"574:88", "584:268": next = "riser"
			"572:257", "586:442", "569:241", "572:390": next = "birds"
			"478:15", "486:27", "486:57": next = "heartbeat"
			"574:159", "574:182": next = "static"
			"574:194", "574:202": next = "racing"
			"574:217", "574:147": next = "breath"
	if next != cue:
		stop()
		cue = next
		if not cue.is_empty():
			stream = TRACKS[cue]
			volume_db = -18.0 if cue in ["theme", "static"] else -12.0
			play()
	stream_paused = paused and cue != "theme"

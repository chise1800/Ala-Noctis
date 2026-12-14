extends AudioStreamPlayer

# The ambient bed survives room changes, hovers and phone navigation.
const BEDS := {
	"theme": preload("res://audio/theme.ogg"),
	"unease": preload("res://audio/unease.ogg"),
	"relief": preload("res://audio/relief.ogg"),
	"night": preload("res://audio/nocturne.ogg"),
}
const STEPS := [preload("res://audio/step0.ogg"), preload("res://audio/step1.ogg"),
	preload("res://audio/step2.ogg"), preload("res://audio/step3.ogg")]
const CUES := {
	"574:86": preload("res://audio/chapter.ogg"),
	"584:266": preload("res://audio/night_hit.ogg"),
	"596:178": preload("res://audio/handle.ogg"),
	"574:231": preload("res://audio/pickup.ogg"),
	"574:234": preload("res://audio/pickup.ogg"),
	"572:247": preload("res://audio/draw_left.ogg"),
	"572:386": preload("res://audio/draw_right.ogg"),
	"574:159": preload("res://audio/lighter.ogg"),
	"574:182": preload("res://audio/voices.ogg"),
	"574:194": preload("res://audio/voices_rise.ogg"),
	"574:202": preload("res://audio/blackout.ogg"),
	"596:226": preload("res://audio/bolt.ogg"),
	"601:292": preload("res://audio/hinge.ogg"),
}
const OPEN_FRIDGE := ["569:237", "569:231", "569:229", "574:231", "574:234", "586:412"]
const SMOKE := ["574:159", "574:182", "574:194", "574:202"]
var cue := ""
var effect := AudioStreamPlayer.new()
var foot := AudioStreamPlayer.new()
var pulse := AudioStreamPlayer.new()
var tail := AudioStreamPlayer.new()
var mix: Tween
var next_step := 0

func _ready() -> void:
	for channel in [effect, foot, pulse, tail]:
		add_child(channel)
	pulse.stream = preload("res://audio/monitor.ogg")
	pulse.volume_db = -15
	pulse.finished.connect(pulse.play)
	finished.connect(func() -> void:
		if cue == "theme": play()
	)

func _change_bed(next: String) -> void:
	if cue == next: return
	if mix: mix.kill()
	tail.stop()
	mix = null
	if playing and cue != "theme" and next != "theme":
		mix = create_tween().set_parallel(true)
		tail.stream = stream
		tail.volume_db = volume_db
		tail.play(get_playback_position())
		mix.tween_property(tail, "volume_db", -60.0, 0.85)
		mix.tween_callback(tail.stop).set_delay(0.86)
	stop()
	cue = next
	if cue.is_empty(): return
	stream = BEDS[cue]
	volume_db = -18 if cue == "theme" else -38
	play()
	if cue != "theme":
		if not mix: mix = create_tween()
		mix.parallel().tween_property(self, "volume_db", -2.0, 0.85)

func scene_changed(previous: String, screen: String, day: int, medicated: bool) -> void:
	var bed := "night" if day == 2 else ("relief" if medicated else "unease")
	if screen == "490:147":
		bed = "theme"
		effect.stop()
		foot.stop()
	elif screen in ["574:86", "574:88", "584:266", "584:268"] or screen in SMOKE:
		bed = ""
	_change_bed(bed)
	if previous == screen: return
	var clip := CUES.get(screen) as AudioStream
	if (previous == "569:219" and screen in OPEN_FRIDGE) or (screen == "586:412" and previous not in OPEN_FRIDGE):
		clip = preload("res://audio/fridge_open.ogg")
	elif previous in OPEN_FRIDGE and screen in ["572:269", "586:345"]:
		clip = preload("res://audio/fridge_shut.ogg")
	elif screen == "601:292" and previous != "601:279":
		clip = null
	if clip:
		effect.stream = clip
		effect.volume_db = -4 if screen in ["574:86", "584:266"] else 0
		effect.play()
	elif previous in ["574:88", "584:268"] or previous in SMOKE:
		effect.stop()

func silence() -> void:
	if mix: mix.kill()
	for channel in [self, effect, foot, pulse, tail]:
		channel.stop()
		channel.stream = null

func footfall() -> void:
	foot.stream = STEPS[next_step]
	next_step = (next_step + 1) % STEPS.size()
	foot.play()

func set_overlay(phone: String, paused: bool) -> void:
	if phone in ["560:642", "586:285"]:
		if not pulse.playing: pulse.play()
	else:
		pulse.stop()
	var freeze := paused and cue != "theme"
	for channel in [self, effect, foot, pulse, tail]:
		channel.stream_paused = freeze
	if mix and mix.is_valid():
		if freeze: mix.pause()
		else: mix.play()

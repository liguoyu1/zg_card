## 音效资源自检：确认 assets/audio/sfx 下每个对局音效都能被 Audio 加载并播放。
## 无头运行：godot --headless --path . tests/audio_probe.tscn
extends Node

const NEEDED := [
	"click", "draw", "play_card", "attack_sword", "attack_hit", "damage_heavy",
	"death", "hero_death", "turn_you", "turn_enemy", "win", "lose", "gold", "power",
]


func _ready() -> void:
	var ok := 0
	for n in NEEDED:
		var hit: bool = Audio.play_sfx(n)
		if hit:
			ok += 1
		print("[sfx] %-13s %s" % [str(n), "OK" if hit else "MISS"])
	print("SFX READY %d/%d" % [ok, NEEDED.size()])
	get_tree().quit(0 if ok == NEEDED.size() else 1)
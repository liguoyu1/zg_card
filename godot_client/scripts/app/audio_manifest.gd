# 由 tools/gen_audio_manifest.py 生成，勿手改。
# 用途：导出包里的音频资源表。DirAccess 在导出包里扫不到源音频，
# 只能靠这张静态表 + 显式 load()（见 scripts/app/audio_bus.gd 顶部说明）。
extends RefCounted

# 界面/战斗音效：name -> res:// 路径
const SFX := {
	"attack": "res://assets/audio/sfx/attack.wav",
	"attack_hit": "res://assets/audio/sfx/attack_hit.wav",
	"attack_sword": "res://assets/audio/sfx/attack_sword.wav",
	"click": "res://assets/audio/sfx/click.wav",
	"damage_heavy": "res://assets/audio/sfx/damage_heavy.wav",
	"death": "res://assets/audio/sfx/death.wav",
	"draw": "res://assets/audio/sfx/draw.wav",
	"gold": "res://assets/audio/sfx/gold.wav",
	"hero_death": "res://assets/audio/sfx/hero_death.wav",
	"lose": "res://assets/audio/sfx/lose.wav",
	"play_card": "res://assets/audio/sfx/play_card.wav",
	"power": "res://assets/audio/sfx/power.wav",
	"tap": "res://assets/audio/sfx/tap.wav",
	"tick": "res://assets/audio/sfx/tick.wav",
	"turn_enemy": "res://assets/audio/sfx/turn_enemy.wav",
	"turn_you": "res://assets/audio/sfx/turn_you.wav",
	"warning": "res://assets/audio/sfx/warning.wav",
	"win": "res://assets/audio/sfx/win.wav",
}

# 背景音乐与小段落（victory/defeat）
const MUSIC := {
	"adventure": "res://assets/audio/music/adventure.ogg",
	"battle": "res://assets/audio/music/battle.ogg",
	"defeat": "res://assets/audio/music/defeat.ogg",
	"menu": "res://assets/audio/music/menu.ogg",
	"victory": "res://assets/audio/music/victory.ogg",
}

# 英雄台词 + 旁白：<hero_id>_intro / <hero_id>_power / N_*
const VOICE := {
	"H_B001_intro": "res://assets/audio/voice/H_B001_intro.ogg",
	"H_B001_power": "res://assets/audio/voice/H_B001_power.ogg",
	"H_B002_intro": "res://assets/audio/voice/H_B002_intro.ogg",
	"H_B002_power": "res://assets/audio/voice/H_B002_power.ogg",
	"H_B003_intro": "res://assets/audio/voice/H_B003_intro.ogg",
	"H_B003_power": "res://assets/audio/voice/H_B003_power.ogg",
	"H_D001_intro": "res://assets/audio/voice/H_D001_intro.ogg",
	"H_D001_power": "res://assets/audio/voice/H_D001_power.ogg",
	"H_D002_intro": "res://assets/audio/voice/H_D002_intro.ogg",
	"H_D002_power": "res://assets/audio/voice/H_D002_power.ogg",
	"H_D003_intro": "res://assets/audio/voice/H_D003_intro.ogg",
	"H_D003_power": "res://assets/audio/voice/H_D003_power.ogg",
	"H_F001_intro": "res://assets/audio/voice/H_F001_intro.ogg",
	"H_F001_power": "res://assets/audio/voice/H_F001_power.ogg",
	"H_F002_intro": "res://assets/audio/voice/H_F002_intro.ogg",
	"H_F002_power": "res://assets/audio/voice/H_F002_power.ogg",
	"H_F003_intro": "res://assets/audio/voice/H_F003_intro.ogg",
	"H_F003_power": "res://assets/audio/voice/H_F003_power.ogg",
	"H_M001_intro": "res://assets/audio/voice/H_M001_intro.ogg",
	"H_M001_power": "res://assets/audio/voice/H_M001_power.ogg",
	"H_M002_intro": "res://assets/audio/voice/H_M002_intro.ogg",
	"H_M002_power": "res://assets/audio/voice/H_M002_power.ogg",
	"H_M003_intro": "res://assets/audio/voice/H_M003_intro.ogg",
	"H_M003_power": "res://assets/audio/voice/H_M003_power.ogg",
	"H_R001_intro": "res://assets/audio/voice/H_R001_intro.ogg",
	"H_R001_power": "res://assets/audio/voice/H_R001_power.ogg",
	"H_R002_intro": "res://assets/audio/voice/H_R002_intro.ogg",
	"H_R002_power": "res://assets/audio/voice/H_R002_power.ogg",
	"H_R003_intro": "res://assets/audio/voice/H_R003_intro.ogg",
	"H_R003_power": "res://assets/audio/voice/H_R003_power.ogg",
	"H_Y001_intro": "res://assets/audio/voice/H_Y001_intro.ogg",
	"H_Y001_power": "res://assets/audio/voice/H_Y001_power.ogg",
	"H_Y002_intro": "res://assets/audio/voice/H_Y002_intro.ogg",
	"H_Y002_power": "res://assets/audio/voice/H_Y002_power.ogg",
	"H_Y003_intro": "res://assets/audio/voice/H_Y003_intro.ogg",
	"H_Y003_power": "res://assets/audio/voice/H_Y003_power.ogg",
	"H_Z001_intro": "res://assets/audio/voice/H_Z001_intro.ogg",
	"H_Z001_power": "res://assets/audio/voice/H_Z001_power.ogg",
	"H_Z002_intro": "res://assets/audio/voice/H_Z002_intro.ogg",
	"H_Z002_power": "res://assets/audio/voice/H_Z002_power.ogg",
	"H_Z003_intro": "res://assets/audio/voice/H_Z003_intro.ogg",
	"H_Z003_power": "res://assets/audio/voice/H_Z003_power.ogg",
}

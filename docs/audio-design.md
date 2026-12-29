# 声音设计（BGM / 音效 / 配音）

面向海外发行的整体声音方案。素材全部由本地 MediaForge 生成，代码侧只有 `scripts/app/audio_bus.gd` 一个入口。

## 一、分层结构

| 层 | 总线 | 音量 | 说明 |
| --- | --- | --- | --- |
| 音乐 | `Music` | 默认 0.35（约 -9 dB） | 每屏一首，切屏交叉淡化 0.6s，同名曲目幂等不重启 |
| 音效 | `SFX` | 默认 0.8（约 -2 dB） | 36 个复音播放器轮转，带随机音高抖动 |
| 配音 | `SFX` | 同上 | 英雄台词，播放时自动压 BGM 2 dB 再回弹 |

三条总线在 `default_bus_layout.tres` 里**设计期**声明，`project.godot` 的
`audio/buses/default_bus_layout` 指向它。

> ⚠️ 不要在运行时 `AudioServer.add_bus()`。实测在 Web 导出里加完总线后整条混音链
> 会静音：播放器 `playing=true`、位置照走、总线峰值恒 -200 dB，而且不报任何错。
> 线上表现就是「素材都在、游戏一声不响」，极难查。缺总线时 `_verify_buses()` 只报错不补救。

## 二、各阶段声音

| 阶段 | BGM | 音效 | 配音 |
| --- | --- | --- | --- |
| 启动 / 主菜单 | `menu`（中速鼓点 + 古琴，118s 循环） | `tap` 主按钮、`click` 次级按钮 | 英雄选中时 `intro` |
| 冒险地图 | `adventure`（稀疏拨弦 + 风声，108s 循环） | `click` 进入关卡、`gold` 领奖 | — |
| 对局 | `battle`（战鼓 + 低音弦，118s 循环） | `draw` 抽牌、`play_card` 出牌、`attack*` 三种攻击、`damage_heavy` 重击、`power` 技能、`death` / `hero_death` 阵亡、`turn_you` / `turn_enemy` 换回合、`tick` 最后 5 秒每秒、`warning` 归零 | 技能触发时 `power` |
| 结算 | `victory`（14s 一次性）/ `defeat`（14s 一次性） | `win` / `lose` | — |
| 商店 / 卡牌库 / 战绩 | 沿用 `menu` | `click`、`gold` | — |

## 三、素材规格

- BGM：44.1 kHz 立体声 Vorbis，约 -16 LUFS，循环曲首尾各 2s 交叠淡化。
- 音效：44.1 kHz 立体声 WAV，峰值约 -3 dB，时长短于 1.5s。
- 配音：44.1 kHz 立体声 Vorbis，**英式英语女声**（Qwen3-TTS voice_design 设计音色
  `ttv-voice-20261229153706-26519349`），每英雄 `intro` / `power` 各一句，共 42 条。

## 四、改素材与重新生成

```bash
# BGM：改提示词后
python3 /tmp/audio_new/gen_music.py && python3 /tmp/audio_new/process_music.py
# 配音：改 tools/gen_hero_voices_en.py 的 LINES 后
python3 godot_client/tools/gen_hero_voices_en.py          # 合成 mp3 到 /tmp/voice_en
ffmpeg -i in.mp3 -c:a vorbis -strict -2 -q:a 3 -ar 44100 -ac 2 out.ogg
# 任何音频素材增删后，必须重建清单，否则导出包里找不到文件：
python3 godot_client/tools/gen_audio_manifest.py
```

清单 `scripts/app/audio_manifest.gd` 是**静态表**：导出包不打 `res://assets/audio`
的目录索引，运行时 `DirAccess` 扫目录会得到空列表，所以只能靠这张表显式 `load()`。
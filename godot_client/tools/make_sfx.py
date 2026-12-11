#!/usr/bin/env python3
"""对局音效合成器（纯程序化，产物直接进 assets/audio/sfx/）。

为什么不用采样素材：卡牌游戏一场对局要几十次打击反馈，音色必须彼此分得开、
时长必须可控（不能拖住操作），而且同一套音色要在手机扬声器上也不糊。
程序化合成可以精确控制包络、频段与尾巴长度，改一版只要几秒。

取材方向：古战棋 —— 木、皮革、青铜，全部低饱和，不用电音那种高频扫频。

用法：
    python3 tools/make_sfx.py            # 全部重生成
    python3 tools/make_sfx.py attack_hit # 只生成一个
"""
import os
import sys
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "assets", "audio", "sfx")


# ── 基础工具 ────────────────────────────────────────────────

def t_axis(dur):
    return np.linspace(0, dur, int(SR * dur), endpoint=False)


def env_exp(n, attack=0.004, decay=0.25):
    """指数衰减包络；attack 段避免爆音（所有音效都要过这个）。"""
    a = max(1, int(SR * attack))
    e = np.ones(n)
    e[:a] = np.linspace(0, 1, a)
    rest = np.exp(-np.linspace(0, 1, n - a) / max(1e-6, decay))
    e[a:] = rest
    return e


def noise(n, seed=0):
    rng = np.random.default_rng(seed)
    return rng.uniform(-1.0, 1.0, n)


def lowpass(x, cutoff):
    """one-pole 低通：给合成音一层「木头壳」，去掉刺耳的高频。"""
    a = np.exp(-2.0 * np.pi * cutoff / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    return y


def bandpass(x, lo, hi):
    return lowpass(x, hi) - lowpass(x, lo)


def soft_clip(x, drive=1.0):
    return np.tanh(x * drive)


def normalize(x, peak=0.85):
    m = np.max(np.abs(x))
    if m < 1e-9:
        return x
    return x * (peak / m)


def fade_tail(x, ms=12):
    k = min(len(x), int(SR * ms / 1000))
    x[-k:] *= np.linspace(1, 0, k)
    return x


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    x = fade_tail(normalize(np.nan_to_num(x)))
    data = np.int16(np.clip(x, -1, 1) * 32767)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(data.tobytes())
    return path, len(x) / SR


# ── 音效 ────────────────────────────────────────────────────

def sfx_click():
    """UI 点击：木牌轻叩，极短。"""
    n = int(SR * 0.05)
    t = t_axis(0.05)
    body = np.sin(2 * np.pi * 1180 * t) * 0.5 + np.sin(2 * np.pi * 790 * t) * 0.3
    tick = bandpass(noise(n, 1), 1500, 5200) * 0.5
    return (body + tick) * env_exp(n, 0.001, 0.05)


def sfx_draw():
    """抽牌：纸/皮革摩擦，短促上滑。"""
    n = int(SR * 0.16)
    t = t_axis(0.16)
    nz = bandpass(noise(n, 2), 900, 4200)
    sweep = 0.6 + 0.4 * np.sin(2 * np.pi * 28 * t)          # 轻微刷动感
    return nz * sweep * env_exp(n, 0.01, 0.16)


def sfx_play_card():
    """出牌：木牌落到桌面，低频 thud 为主。"""
    n = int(SR * 0.20)
    t = t_axis(0.20)
    thud = np.sin(2 * np.pi * (110 - 40 * t / 0.20) * t) * 0.9
    slap = bandpass(noise(n, 3), 300, 2600) * 0.5
    body = lowpass(thud + slap, 2600)
    return body * env_exp(n, 0.002, 0.10)


def sfx_attack_sword():
    """挥击：青铜刃破空，带金属泛音。"""
    n = int(SR * 0.26)
    t = t_axis(0.26)
    wind = bandpass(noise(n, 4), 700, 7000) * np.exp(-t / 0.06)
    ring = (np.sin(2 * np.pi * 1850 * t) * 0.35
            + np.sin(2 * np.pi * 2730 * t) * 0.22
            + np.sin(2 * np.pi * 4120 * t) * 0.12)
    ring *= env_exp(n, 0.003, 0.11)
    return wind * 0.9 + ring


def sfx_attack_hit():
    """命中：皮革闷响 + 短促木裂。"""
    n = int(SR * 0.22)
    t = t_axis(0.22)
    punch = np.sin(2 * np.pi * (150 - 60 * t / 0.22) * t) * 0.8
    slap = bandpass(noise(n, 5), 250, 1800) * 0.7
    return lowpass(punch + slap, 3800) * env_exp(n, 0.001, 0.07)


def sfx_damage_heavy():
    """英雄掉血：比随从更沉、尾巴更长。"""
    n = int(SR * 0.42)
    t = t_axis(0.42)
    boom = np.sin(2 * np.pi * (95 - 55 * t / 0.42) * t) * 0.95
    grit = bandpass(noise(n, 6), 120, 900) * 0.45
    return lowpass(boom + grit, 1600) * env_exp(n, 0.002, 0.16)


def sfx_death():
    """随从阵亡：木甲碎裂 + 短促下坠。"""
    n = int(SR * 0.38)
    t = t_axis(0.38)
    crack = bandpass(noise(n, 7), 400, 6000) * np.exp(-t / 0.03)
    fall = np.sin(2 * np.pi * (220 - 150 * t / 0.38) * t) * 0.5
    return lowpass(crack + fall, 5200) * env_exp(n, 0.001, 0.12)


def sfx_hero_death():
    """英雄陨落：钟 + 低频轰鸣，是整局最长的音。"""
    n = int(SR * 1.40)
    t = t_axis(1.40)
    bell = (np.sin(2 * np.pi * 196 * t) * 0.5
            + np.sin(2 * np.pi * 392 * t) * 0.22
            + np.sin(2 * np.pi * 587 * t) * 0.12
            + np.sin(2 * np.pi * 784 * t) * 0.06)
    bell *= env_exp(n, 0.004, 0.55)
    rumble = np.sin(2 * np.pi * 55 * t) * 0.35 * env_exp(n, 0.02, 0.7)
    return lowpass(bell + rumble, 4200)


def _triad(freqs, step=0.085, tail=0.5, low=4200):
    total = step * len(freqs) + tail
    n = int(SR * total)
    out = np.zeros(n)
    for i, f in enumerate(freqs):
        start = int(SR * step * i)
        seg_n = n - start
        tt = np.arange(seg_n) / SR
        seg = (np.sin(2 * np.pi * f * tt) * 0.7
               + np.sin(2 * np.pi * f * 2 * tt) * 0.2)
        seg *= env_exp(seg_n, 0.004, 0.22)
        out[start:] += seg
    return lowpass(out, low)


def sfx_turn_you():
    """玩家回合：上行三音，明亮、干脆。"""
    return _triad([523.25, 659.25, 783.99], 0.08, 0.34)


def sfx_turn_enemy():
    """敌方回合：下行三音，压暗（和玩家回合同节奏，只是方向相反）。"""
    return _triad([392.00, 311.13, 261.63], 0.08, 0.34, low=2400)


def sfx_win():
    return _triad([523.25, 659.25, 783.99, 1046.50], 0.10, 0.9)


def sfx_lose():
    return _triad([392.00, 329.63, 261.63, 196.00], 0.12, 0.9, low=2200)


def sfx_gold():
    """金币入袋：两声金属叮。"""
    n = int(SR * 0.30)
    t = t_axis(0.30)
    a = np.sin(2 * np.pi * 1620 * t) * np.exp(-t / 0.05)
    b = np.sin(2 * np.pi * 2440 * t) * np.exp(-np.maximum(0, t - 0.07) / 0.05)
    b[: int(SR * 0.07)] = 0
    return lowpass(a + b * 0.8, 6500)


def sfx_power():
    """英雄技能：低频上扬的能量感。"""
    n = int(SR * 0.45)
    t = t_axis(0.45)
    sweep = np.sin(2 * np.pi * (180 + 320 * t / 0.45) * t) * 0.7
    air = bandpass(noise(n, 8), 1200, 6000) * 0.25
    return lowpass(sweep + air, 5000) * env_exp(n, 0.02, 0.25)


BUILDERS = {
    "click": sfx_click,
    "draw": sfx_draw,
    "play_card": sfx_play_card,
    "attack_sword": sfx_attack_sword,
    "attack_hit": sfx_attack_hit,
    "damage_heavy": sfx_damage_heavy,
    "death": sfx_death,
    "hero_death": sfx_hero_death,
    "turn_you": sfx_turn_you,
    "turn_enemy": sfx_turn_enemy,
    "win": sfx_win,
    "lose": sfx_lose,
    "gold": sfx_gold,
    "power": sfx_power,
    # 旧名字保留，避免已有调用点静默失效
    "attack": sfx_attack_sword,
}


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    total = 0
    for name, fn in BUILDERS.items():
        if only and name != only:
            continue
        path, dur = write(name, fn())
        total += 1
        print(f"  {name:14s} {dur*1000:6.0f} ms  {os.path.basename(path)}")
    print(f"完成 {total} 个音效 → assets/audio/sfx/")


if __name__ == "__main__":
    main()
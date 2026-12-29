#!/usr/bin/env python3
"""生成英文英雄语音（英式英语女声）—— 供 Godot 客户端使用。

背景：旧版本 42 条英雄台词是中文（Uncle_Fu/Dylan/Eric 等中文/方言男声），
与海外发行、欧美审美（英式英语女声）不符，因此整体重做为英文台词。

流程：
  1. 用 /v1/voice_design 设计一个英式女声音色（结果落盘复用，VOICE_ID 文件）；
  2. 用 /v1/t2a_v2 逐条合成 21 位英雄的 intro / power 两句；
  3. 输出 mp3 到 OUT 目录，随后由 tools/convert_voices_to_ogg.sh 转 ogg。

用法：
  python3 tools/gen_hero_voices_en.py            # 全量
  OUT=/tmp/voice_en python3 tools/gen_hero_voices_en.py H_B001  # 只跑某个英雄
"""
import json, os, sys, time, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # godot_client/
OUT = Path(os.environ.get('OUT', '/tmp/voice_en'))
VOICE_CACHE = Path(os.environ.get('VOICE_CACHE', str(OUT / 'voice_id.txt')))

LINES = {
    # id: (intro, power)
    'H_B001': ('Sun Bin. I win before the swords are drawn.', 'Strike where they must defend.'),
    'H_B002': ('Wu Qi. Discipline wins wars.', 'No mercy in the ranks.'),
    'H_B003': ('Lian Po. Old bones, iron will.', 'I hold the line.'),
    'H_D001': ('Laozi. The soft outlasts the hard.', 'Let it flow.'),
    'H_D002': ('Zhuangzi. I dream, therefore I am free.', 'Nothing binds me.'),
    'H_D003': ('Liezi. I ride the wind.', 'On the wind.'),
    'H_F001': ('Shang Yang. Law is the blade.', 'The law is absolute.'),
    'H_F002': ('Han Fei. Order is power.', 'Method and might.'),
    'H_F003': ('Shen Buhai. Rule by method.', 'Names to deeds.'),
    'H_M001': ('Mozi. I love all, I yield none.', 'Hold the wall.'),
    'H_M002': ('Gongshu Ban. I build the impossible.', 'Raise the engines.'),
    'H_M003': ('Qin Huali. Steel has a heartbeat.', 'Hold the gate.'),
    'H_R001': ('Confucius. Teach, and all may rise.', 'By virtue alone.'),
    'H_R002': ('Mencius. The people come first.', 'Righteous breath.'),
    'H_R003': ('Xunzi. Ritual shapes the man.', 'Rite and law.'),
    'H_Y001': ('Zou Yan. The five elements turn.', 'The cycle turns.'),
    'H_Y002': ('Gan De. I read the sky.', 'The stars are clear.'),
    'H_Y003': ('Shi Shen. The heavens keep score.', 'It is written.'),
    'H_Z001': ('Su Qin. Six states, one blade.', 'Six banners, one oath.'),
    'H_Z002': ('Zhang Yi. I break all alliances.', 'Qin will remember.'),
    'H_Z003': ('Guiguzi. Words are weapons.', 'Open, and close.'),
}

VOICE_PROMPT = (
    'British English female voice, late twenties, low warm mezzo-contralto, '
    'refined Received Pronunciation, calm and commanding, faint husk, '
    'restrained theatricality, like a Shakespearean stage actress announcing a duel'
)
PREVIEW_TEXT = 'The board is set. Choose your general, and let the old kingdoms wake.'


def _cfg():
    cands = []
    if os.environ.get('MEDIAFORGE_ENV'):
        cands.append(Path(os.environ['MEDIAFORGE_ENV']))
    cands += [Path.home() / 'Library/Application Support/mediaforge/env',
              Path.home() / '.config/mediaforge/env']
    for p in cands:
        if p.exists():
            d = dict(l.split('=', 1) for l in p.read_text(encoding='utf-8').splitlines()
                     if '=' in l and not l.lstrip().startswith('#'))
            return (d.get('MEDIAFORGE_BASE', '').strip(), d.get('MEDIAFORGE_API_KEY', '').strip())
    raise SystemExit('找不到 MediaForge 配置')


BASE, KEY = _cfg()
HDR = {'Authorization': 'Bearer ' + KEY, 'Content-Type': 'application/json'}


def post(path, body, timeout=900):
    req = urllib.request.Request(BASE + path, data=json.dumps(body).encode('utf-8'), headers=HDR)
    last = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return json.loads(r.read().decode('utf-8'))
        except Exception as e:                       # 引擎繁忙 / 重启
            last = e
            time.sleep(20 * (attempt + 1))
    raise SystemExit('请求失败 %s: %s' % (path, last))


def ensure_voice():
    if VOICE_CACHE.exists():
        vid = VOICE_CACHE.read_text(encoding='utf-8').strip()
        if vid:
            return vid
    r = post('/v1/voice_design', {'prompt': VOICE_PROMPT, 'preview_text': PREVIEW_TEXT,
                                 'language_boost': 'English'})
    if r.get('base_resp', {}).get('status_code') != 0:
        raise SystemExit('音色设计失败 %s' % r.get('base_resp'))
    vid = r['voice_id']
    OUT.mkdir(parents=True, exist_ok=True)
    VOICE_CACHE.write_text(vid, encoding='utf-8')
    print('designed voice:', vid)
    return vid


def download(url, path):
    req = urllib.request.Request(url, headers={'Authorization': 'Bearer ' + KEY})
    with urllib.request.urlopen(req, timeout=300) as r, open(path, 'wb') as f:
        f.write(r.read())


def main():
    vid = ensure_voice()
    only = set(sys.argv[1:])
    OUT.mkdir(parents=True, exist_ok=True)
    for hid, (intro, power) in LINES.items():
        if only and hid not in only:
            continue
        for kind, text in (('intro', intro), ('power', power)):
            dst = OUT / f'{hid}_{kind}.mp3'
            if dst.exists() and dst.stat().st_size > 2000:
                print('skip', dst.name)
                continue
            body = {'text': text,
                    'voice_setting': {'voice_id': vid, 'speed': 0.92, 'vol': 1.0, 'pitch': 0},
                    'output_format': 'url', 'language_boost': 'English',
                    'model': 'qwen3-tts-1.7b-base'}
            r = post('/v1/t2a_v2', body)
            if r.get('base_resp', {}).get('status_code') != 0:
                print('FAIL', hid, kind, r.get('base_resp'))
                continue
            download(r['data']['audio'], dst)
            print('ok', dst.name, dst.stat().st_size)


if __name__ == '__main__':
    main()
import json,os,requests,time
K=[l.split('=',1)[1].strip() for l in open('/Users/guoyuli/.config/mediaforge/env') if l.startswith('MEDIAFORGE_API_KEY')][0]
B='http://10.255.254.196:58010'
h={'Authorization':'Bearer '+K,'Content-Type':'application/json','X-Client-Name':'zg-card'}
LINES={
 'H_B001':('Uncle_Fu','围魏，则赵自解。','攻其必救。'),
 'H_B002':('Uncle_Fu','耕战并重，国乃强。','赏罚分明。'),
 'H_B003':('Uncle_Fu','老将在此，何惧一战。','以身为盾。'),
 'H_D001':('Uncle_Fu','道法自然，无为而无不为。','顺其自然。'),
 'H_D002':('Uncle_Fu','天地与我并生，万物与我为一。','逍遥自在。'),
 'H_D003':('Uncle_Fu','御风而行，其乐无穷。','乘风而起。'),
 'H_F001':('Dylan','法者，国之权衡。','变法不避贵。'),
 'H_F002':('Dylan','术、势、法，缺一不可。','以术驭人。'),
 'H_F003':('Dylan','循名责实，百官自正。','名实相符。'),
 'H_M001':('Eric','兼相爱，交相利。','守而不攻。'),
 'H_M002':('Eric','机关在手，巧夺天工。','起械。'),
 'H_M003':('Eric','城在人在。','死守不退。'),
 'H_R001':('Uncle_Fu','有教无类，仁者爱人。','以德服人。'),
 'H_R002':('Uncle_Fu','民为贵，社稷次之。','浩然之气。'),
 'H_R003':('Uncle_Fu','隆礼重法，天下归心。','礼法并举。'),
 'H_Y001':('Uncle_Fu','五行相生，循环不息。','五行流转。'),
 'H_Y002':('Uncle_Fu','观星知变，察微见著。','星象已明。'),
 'H_Y003':('Uncle_Fu','天象所示，胜负已定。','卜之，吉。'),
 'H_Z001':('Dylan','合纵诸侯，共抗强秦。','六国同心。'),
 'H_Z002':('Dylan','连横之策，破其合纵。','愿为秦谋。'),
 'H_Z003':('Dylan','捭阖之道，阴阳其变。','纵横在我。'),
}
# 用法：MEDIAFORGE_API_KEY=... python3 tools/gen_hero_voices.py
# 台词与音色见文件顶部 LINES；改完重跑，再用 ffmpeg 转 ogg：
#   ffmpeg -i in.mp3 -c:a vorbis -strict -2 -q:a 1 -ar 32000 -ac 2 out.ogg
# 输出目录可用 OUT 环境变量覆盖（默认 /tmp/voice_raw）
OUT = os.environ.get('OUT', '/tmp/voice_raw')
outdir = OUT; os.makedirs(outdir, exist_ok=True)
# 注意：Godot 4 不支持 Ogg Opus，必须用 Vorbis（且 ffmpeg 内置 vorbis 只支持 2 声道）
def tts(text,voice,path):
    body={'text':text,'voice_setting':{'voice_id':voice,'speed':0.92,'vol':1.0,'pitch':0},
          'output_format':'url','language_boost':'Chinese'}
    for attempt in range(3):
        try:
            r=requests.post(B+'/v1/t2a_v2',headers=h,json=body,timeout=300)
            if r.status_code!=200: raise RuntimeError(r.text[:120])
            url=r.json()['data']['audio']
            a=requests.get(url,headers=h,timeout=180)
            open(path,'wb').write(a.content)
            return len(a.content)
        except Exception as e:
            time.sleep(2)
            err=e
    raise RuntimeError(str(err))
meta={}
for hid,(voice,intro,power) in LINES.items():
    for kind,text in (('intro',intro),('power',power)):
        p=f'{outdir}/{hid}_{kind}.mp3'
        if os.path.exists(p) and os.path.getsize(p)>1000:
            meta[f'{hid}_{kind}']={'text':text,'voice':voice}
            continue
        n=tts(text,voice,p)
        meta[f'{hid}_{kind}']={'text':text,'voice':voice,'bytes':n}
        print(hid,kind,len(text),'bytes',n,flush=True)
json.dump(meta,open('/tmp/voice_meta.json','w'),ensure_ascii=False,indent=1)
print('done',len(meta))

#!/usr/bin/env python3
"""线上（生产 Railway）全链路验证：账号 / 档案 / 存档 / 匹配 / 动作中继 / 战绩 / 账本 / 排行。"""
import json, os, sys, time, uuid, urllib.request, urllib.error

BASE = os.environ.get("ZG_API_BASE", "https://app-server-production-39d1.up.railway.app")
ACC = os.path.expanduser("~/Library/Application Support/Godot/app_userdata/Warring States Card/account.json")
A = json.load(open(ACC))
RESULTS = []


def rec(name, ok, detail=""):
    RESULTS.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + (" | " + detail if detail else ""))


import subprocess
def call(method, path, body=None, token=None, timeout=20):
    cmd = ["curl", "-sS", "-m", str(timeout), "-X", method, "-o", "/tmp/e2e_resp.bin", "-w", "%{http_code} %{time_total}"]
    cmd += ["-H", "Content-Type: application/json", "-H", "Accept: application/json",
            "-H", "X-Device-Id: e2e_verify_desktop", "-H", "X-Client-Version: 1.1.9", "-H", "X-Client-Platform: desktop"]
    if token:
        cmd += ["-H", "Authorization: Bearer " + token]
    if body is not None:
        cmd += ["--data-binary", json.dumps(body)]
    cmd += [BASE + path]
    r = subprocess.run(cmd, capture_output=True, text=True)
    out = (r.stdout or "").strip().split()
    if len(out) < 2:
        return -1, {"error": (r.stderr or "curl failed").strip()[:200]}, 0
    code = int(out[0]); ms = int(float(out[1]) * 1000)
    raw = open("/tmp/e2e_resp.bin", "rb").read().decode("utf-8", "replace")
    try:
        return code, json.loads(raw), ms
    except Exception:
        return code, {"_raw": raw[:300]}, ms

print("BASE =", BASE)
# 1) 健康 / 版本 / 公告
code, j, ms = call("GET", "/api/health")
rec("健康检查 /api/health", code == 200 and j.get("status") == "ok", f"{code} {ms}ms")
code, j, ms = call("GET", "/api/version")
rec("版本 /api/version", code == 200 and "version" in j, f"{j.get('version')} {ms}ms")
code, j, ms = call("GET", "/api/announcements?lang=zh")
ann = j if isinstance(j, list) else (j.get("announcements") if isinstance(j, dict) else None)
rec("公告 /api/announcements", code == 200 and isinstance(ann, list), f"{len(ann) if isinstance(ann, list) else 'n/a'} 条 {ms}ms")

# 2) 现有测试账号
TA = A["token"]; IDA = A["player_id"]
code, j, ms = call("GET", f"/api/player/{IDA}")
rec("账号档案 /api/player/{id}", code == 200 and j.get("id") == IDA, f"name={j.get('name')} elo={j.get('elo')} wins={j.get('wins')} losses={j.get('losses')} {ms}ms")
code, j, ms = call("GET", f"/api/balance/get/{IDA}")
print("     balance:", json.dumps(j, ensure_ascii=False)[:200])
rec("余额 /api/balance/get/{id}", code == 200 and "gold" in j, f"gold={j.get('gold')} gems={j.get('gems')} {ms}ms")
code, j, ms = call("GET", "/api/leaderboard?limit=5")
rec("排行榜 /api/leaderboard", code == 200 and isinstance(j, list) and len(j) > 0, f"{len(j)} rows")
code, j, ms = call("GET", f"/api/rank/{IDA}")
rec("个人排名 /api/rank/{id}", code == 200 and "rank" in j, f"rank={j.get('rank')}")
code, j, ms = call("GET", "/api/hero-stats?scope=all")
rec("英雄统计 /api/hero-stats", code == 200 and isinstance(j, (dict, list)), f"{ms}ms")

# 3) 云存档：版本 / 读取 / 原样回传
code, j, ms = call("GET", "/api/save/version", token=TA)
rec("云存档版本 /api/save/version", code == 200, f"{json.dumps(j, ensure_ascii=False)[:120]}")
code, j, ms = call("GET", "/api/save", token=TA)
save = j.get("save") if isinstance(j, dict) else None
rec("云存档下载 /api/save", code == 200, f"keys={list(save.keys()) if isinstance(save, dict) else type(save).__name__}")

# 3b) 云存档回写（内容原样 + baseVersion）
if isinstance(save, dict):
    ver = 0
    try:
        import datetime
        ver = int(datetime.datetime.fromisoformat(j.get("updatedAt", "").replace("Z", "+00:00")).timestamp()) if isinstance(j, dict) and j.get("updatedAt") else 0
    except Exception:
        ver = 0
    code, ju, ms = call("PUT", "/api/save", {"odID": IDA, "save": save, **({"baseVersion": ver} if ver else {})}, token=TA)
    rec("云存档回写 /api/save PUT", code == 200 and (ju.get("success") is True or "error" not in ju), json.dumps(ju, ensure_ascii=False)[:140])

# 4) 第二账号（游客）：真实线上对手
gname = "测试陪练" + uuid.uuid4().hex[:4]
code, j, ms = call("POST", "/api/auth/guest", {"name": gname})
TB = (j or {}).get("token", ""); IDB = ((j or {}).get("player") or {}).get("id", "")
rec("游客建号 /api/auth/guest", code == 200 and TB != "", f"id={IDB} name={gname}")

# 5) 真实线上匹配（A 入队；B 查询触发配对；A 再查拿结果）
call("POST", "/api/match/leave", {"odID": IDA})
call("POST", "/api/match/leave", {"odID": IDB})
code, j, ms = call("POST", "/api/match/join", {"odID": IDA, "odName": A.get("player_name", ""), "odHeroId": "H_B001", "rating": 1000})
rec("A 入匹配队列 /api/match/join", code == 200 and j.get("status") == "queued", json.dumps(j, ensure_ascii=False)[:100])
time.sleep(0.5)
code, jb, ms = call("POST", "/api/match/check", {"odID": IDB, "odHeroId": "H_B002", "rating": 1010})
matched_b = bool(jb.get("matched"))
rec("B 查询触发配对 /api/match/check", matched_b, json.dumps(jb, ensure_ascii=False)[:180])
room = jb.get("roomId", "")
if matched_b:
    time.sleep(0.4)
    code, ja, ms = call("POST", "/api/match/check", {"odID": IDA, "odHeroId": "H_B001", "rating": 1000})
    matched_a = bool(ja.get("matched")) and ja.get("roomId") == room
    rec("A 再查拿到同一房间（跨请求/实例一致）", matched_a, f"A={json.dumps(ja, ensure_ascii=False)[:140]} roomB={room[:8]}")
else:
    rec("A 再查拿到同一房间（跨请求/实例一致）", False, "B 没有配对成功，跳过")

# 6) 动作中继：A/B 互发并存取
if room:
    seq = int(time.time() * 1000)
    okA = call("POST", "/api/game/submit-action", {"matchId": room, "odID": IDA, "seq": seq, "action": {"type": "play", "data": {"uid": "e2e_a"}}})
    okB = call("POST", "/api/game/submit-action", {"matchId": room, "odID": IDB, "seq": seq + 1, "action": {"type": "attack", "data": {"attacker": "e2e_b"}}})
    rec("A 提交动作 /api/game/submit-action", okA[0] == 200 and okA[1].get("success") is True, json.dumps(okA[1], ensure_ascii=False)[:120])
    rec("B 提交动作 /api/game/submit-action", okB[0] == 200 and okB[1].get("success") is True, json.dumps(okB[1], ensure_ascii=False)[:120])
    code, jp, ms = call("POST", "/api/game/poll-actions", {"matchId": room, "after": 0})
    acts = jp.get("actions", []) if isinstance(jp, dict) else []
    got_a = any(isinstance(a, dict) and (a.get("action") or {}).get("type") == "play" for a in acts)
    got_b = any(isinstance(a, dict) and (a.get("action") or {}).get("type") == "attack" for a in acts)
    rec("B 轮询收到 A 的动作（含自己）", got_a and got_b, f"n={len(acts)} room={'ok' if jp.get('room') else 'null'} {ms}ms")
    code, jp2, ms = call("POST", "/api/game/poll-actions", {"matchId": room, "after": seq})
    acts2 = jp2.get("actions", []) if isinstance(jp2, dict) else []
    rec("A 轮询 after=seq 只拿到 B 的新动作", len(acts2) == 1 and (acts2[0].get("action") or {}).get("type") == "attack", f"n={len(acts2)}")
else:
    rec("B 轮询收到 A 的动作（含自己）", False, "无房间")
    rec("A 轮询 after=seq 只拿到 B 的新动作", False, "无房间")

# 7) 战绩上报 + 幂等 + 列表
mid = "e2e-" + uuid.uuid4().hex[:12]
body = {"won": True, "draw": False, "heroId": "H_B001", "opponentId": IDB, "damage": 9, "duration": 61,
        "mode": "online", "matchId": mid, "rewardGold": 0}
code, jm, ms = call("POST", "/api/match/record", body, token=TA)
rec("战绩上报 /api/match/record", code == 200 and jm.get("success") is True, json.dumps(jm, ensure_ascii=False)[:160])
code, jm2, ms = call("POST", "/api/match/record", body, token=TA)
rec("同 matchId 重放幂等", code == 200 and jm2.get("alreadyProcessed") is True, json.dumps(jm2, ensure_ascii=False)[:140])
code, jl, ms = call("GET", "/api/match/list", token=TA)
rows = jl.get("matches", []) if isinstance(jl, dict) else []
hit = [r for r in rows if r.get("mode") == "online"][:1]
rec("战绩列表 /api/match/list 可见", code == 200 and len(rows) >= 1, f"rows={len(rows)} 最新online={json.dumps(hit[0], ensure_ascii=False)[:180] if hit else 'none'}")

# 8) 奖励账本：+1 金币幂等入账（测试号，可回收意义不大，金额 1）
rid = "reward:e2e:" + uuid.uuid4().hex[:10]
code, b0, ms = call("GET", f"/api/balance/get/{IDA}")
gold0 = b0.get("gold") or 0
code, g1, ms = call("POST", "/api/balance/add-gold", {"odID": IDA, "amount": 1, "detail": rid}, token=TA)
rec("奖励入账 /api/balance/add-gold (reward: 幂等)", code == 200 and isinstance(g1.get("gold"), int) and g1["gold"] == gold0 + 1, json.dumps(g1, ensure_ascii=False)[:140])
code, g2, ms = call("POST", "/api/balance/add-gold", {"odID": IDA, "amount": 1, "detail": rid}, token=TA)
rec("同 rewardId 重放不重复加钱", code == 200 and g2.get("gold") == gold0 + 1 and g2.get("alreadyProcessed") is True, json.dumps(g2, ensure_ascii=False)[:140])

# 9) 流水
code, jt, ms = call("GET", "/api/transactions?days=1", token=TA)
rec("流水 /api/transactions", code == 200, f"{type(jt).__name__} {ms}ms")

# 清理匹配队列
call("POST", "/api/match/leave", {"odID": IDA})
call("POST", "/api/match/leave", {"odID": IDB})

passed = sum(1 for _, ok, _ in RESULTS if ok)
print("\n=== SUMMARY %d/%d passed ===" % (passed, len(RESULTS)))
json.dump({"base": BASE, "passed": passed, "total": len(RESULTS),
           "results": [{"name": n, "ok": o, "detail": d} for n, o, d in RESULTS]},
          open("/tmp/online_e2e_result.json", "w"), ensure_ascii=False, indent=2)
sys.exit(0 if passed == len(RESULTS) else 1)

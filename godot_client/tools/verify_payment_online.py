#!/usr/bin/env python3
"""生产后台支付/资产接口安全与异常探针（只针对一次性测试账号，不碰真实玩家）。

测什么：
  · 未登录访问各个资产/支付接口，是否被拒（鉴权矩阵）
  · 越权：拿 A 的 token 去改 B 的资产 / 查 B 的订单
  · 伪造 receipt / 非法 SKU / 开放重定向 returnUrl
  · webhook 无签名 / 空 body / 垃圾签名
输出：/tmp/pay_probe_result.json
"""
import json, os, subprocess, sys, time, uuid

BASE = "https://app-server-production-39d1.up.railway.app"
ACC = os.path.expanduser("~/Library/Application Support/Godot/app_userdata/Warring States Card/account.json")
A = json.load(open(ACC)); TA, IDA = A["token"], A["player_id"]
OUT = []


def call(method, path, body=None, token=None, timeout=25, raw_body=None):
    cmd = ["curl", "-sS", "-m", str(timeout), "-X", method, "-o", "/tmp/pay_probe_resp.bin",
           "-w", "%{http_code} %{time_total}", "-H", "Content-Type: application/json", "-H", "Accept: application/json"]
    if token:
        cmd += ["-H", "Authorization: Bearer " + token]
    if raw_body is not None:
        cmd += ["--data-binary", raw_body]
    elif body is not None:
        cmd += ["--data-binary", json.dumps(body)]
    cmd += [BASE + path]
    r = subprocess.run(cmd, capture_output=True, text=True)
    parts = (r.stdout or "").split()
    code = int(parts[0]) if parts else -1
    ms = int(float(parts[1]) * 1000) if len(parts) > 1 else 0
    try:
        raw = open("/tmp/pay_probe_resp.bin", "rb").read().decode("utf-8", "replace")
        data = json.loads(raw)
    except Exception:
        data = {"_raw": (raw if 'raw' in dir() else "")[:200]}
    return code, data, ms


def rec(group, name, verdict, detail):
    OUT.append({"group": group, "name": name, "verdict": verdict, "detail": detail})
    print(f"[{verdict:6s}] {group} | {name} | {detail[:170]}")


# 0. 建一次性游客
gname = "支付探针" + uuid.uuid4().hex[:4]
c, g, ms = call("POST", "/api/auth/guest", {"name": gname})
TG = g.get("token", ""); GID = (g.get("player") or {}).get("id", "")
b0 = call("GET", f"/api/balance/get/{GID}")[1]
rec("准备", "创建一次性游客测试号", "INFO", f"id={GID} name={gname} 初始 gold={b0.get('gold')} gems={b0.get('gems')}")

# 1. 鉴权矩阵：不带 token
group = "鉴权（无 token）"
c, d, ms = call("POST", "/api/balance/add-gems", {"odID": GID, "amount": 1, "detail": "qa-unauth-probe"})
bal = call("GET", f"/api/balance/get/{GID}")[1]
opened = (c == 200 and d.get("success") is True)
rec(group, "POST /api/balance/add-gems 无鉴权加钻", "VULN" if opened else "OK",
    f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:110]} → 探针后 gems={bal.get('gems')}")
c, d, ms = call("POST", "/api/balance/spend-gems", {"odID": GID, "amount": 1, "detail": "qa-unauth-probe"})
bal2 = call("GET", f"/api/balance/get/{GID}")[1]
opened = (c == 200 and d.get("success") is True)
rec(group, "POST /api/balance/spend-gems 无鉴权扣钻", "VULN" if opened else "OK",
    f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:110]} → 探针后 gems={bal2.get('gems')}")
c, d, ms = call("POST", "/api/balance/spend-gold", {"odID": GID, "amount": 1, "detail": "qa-unauth-probe"})
bal3 = call("GET", f"/api/balance/get/{GID}")[1]
opened = (c == 200 and d.get("success") is True)
rec(group, "POST /api/balance/spend-gold 无鉴权扣金", "VULN" if opened else "OK",
    f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:110]} → 探针后 gold={bal3.get('gold')}")
for path, body, label in [
    ("/api/balance/add-gold", {"odID": GID, "amount": 1}, "add-gold"),
    ("/api/balance/exchange", {"gemsCost": 1, "goldReward": 1}, "exchange"),
    ("/api/balance/sync", {"odID": GID, "gems": 9999, "gold": 9999}, "sync"),
    ("/api/balance/verify-iap", {"odID": GID, "receipt": "x", "productId": "gem_60"}, "verify-iap"),
    ("/api/payment/create-token", {"sku": "gem_60"}, "payment/create-token"),
]:
    c, d, ms = call("POST", path, body)
    rec(group, f"POST {path} ({label})", "OK" if (d.get("error") in ("Unauthorized", "Invalid token", "Forbidden") or c in (401, 403)) else "CHECK",
        f"HTTP {c} {ms}ms resp={json.dumps(d, ensure_ascii=False)[:100]}")
for path in ["/api/payment/order-status?order=x", "/api/payment/my-orders"]:
    c, d, ms = call("GET", path)
    rec(group, f"GET {path.split('?')[0]}", "OK" if (d.get("error") in ("Unauthorized", "Invalid token") or c in (401, 403)) else "CHECK",
        f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:90]}")
for path, body in [("/api/admin/credit-payment", {"odID": GID, "amount": 1, "txnId": "x"}), ("/api/admin/sandbox-payment", {"email": "x@x.x"})]:
    c, d, ms = call("POST", path, body)
    rec(group, f"POST {path} 无 admin key", "OK" if c in (401, 403) else "CHECK", f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:90]}")

# 2. 有 token 的越权 / 伪造
group = "越权与伪造"
c, d, ms = call("POST", "/api/balance/verify-iap", {"odID": IDA, "receipt": "eyJhbGciOiJub25lIn0.eyJ0cmFuc2FjdGlvbklkIjoiZmFrZSIsInByb2R1Y3RJZCI6ImdlbV82MCJ9.", "productId": "gem_60"}, token=TG)
rec(group, "拿游客 token 给主测试号 verify-iap", "OK" if d.get("error") in ("Forbidden", "Unauthorized") else "VULN", f"resp={json.dumps(d, ensure_ascii=False)[:110]}")
c, d, ms = call("POST", "/api/balance/verify-iap", {"odID": GID, "receipt": "eyJhbGciOiJub25lIn0.eyJ0cmFuc2FjdGlvbklkIjoiZmFrZSIsInByb2R1Y3RJZCI6ImdlbV82MCJ9.", "productId": "gem_60"}, token=TG)
b4 = call("GET", f"/api/balance/get/{GID}")[1]
rec(group, "自己账号提交 alg=none 伪造 JWS + 非法商品", "OK" if ("gems" not in d or d.get("success") is not True) and b4.get("gems") == bal3.get("gems") else "VULN",
    f"resp={json.dumps(d, ensure_ascii=False)[:110]} gems={b4.get('gems')}")
c, d, ms = call("POST", "/api/balance/add-gold", {"odID": GID, "amount": 1, "detail": "qa"}, token=TA)
rec(group, "拿主测试号 token 给游客加金（body odID 不一致）", "OK" if d.get("error") == "Forbidden" else "VULN", f"resp={json.dumps(d, ensure_ascii=False)[:90]}")
c, d, ms = call("GET", f"/api/payment/recent/{GID}?after=0")
rec(group, "GET /api/payment/recent/{id} 无鉴权", "WARN" if c == 200 else "OK", f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:100]}")

# 3. 支付下单（真实 create-token，不进行支付）
group = "支付下单"
c, d, ms = call("POST", "/api/payment/create-token", {"sku": "gem_999999"}, token=TA)
rec(group, "非法 SKU 下单", "OK" if d.get("error") == "Invalid SKU" else "CHECK", f"HTTP {c} resp={json.dumps(d, ensure_ascii=False)[:90]}")
c, d, ms = call("POST", "/api/payment/create-token", {"sku": "gem_60", "returnUrl": "https://evil.example/phish"}, token=TA)
summary = {k: (v[:70] + "…" if isinstance(v, str) and len(v) > 70 else v) for k, v in d.items()}
rec(group, "合法 SKU gem_60 + 恶意 returnUrl（开放重定向探测）", "INFO", f"HTTP {c} {ms}ms keys={list(d.keys())} resp={json.dumps(summary, ensure_ascii=False)[:260]}")
order_id = d.get("orderId", "")
urls = [v for v in d.values() if isinstance(v, str) and v.startswith("http")]
url = urls[0] if urls else ""
if url:
    rec(group, "返回的支付链接域名/回跳参数", "CHECK", f"url_host={url.split('/')[2]} contains_evil={'evil.example' in url}")
    r = subprocess.run(["curl", "-sS", "-I", "-m", "20", "-o", "/dev/null", "-w", "%{http_code}", url], capture_output=True, text=True)
    rec(group, "支付页可达性（HEAD）", "OK" if r.stdout.strip() in ("200", "301", "302", "303") else "CHECK", f"HTTP {r.stdout.strip()} from {url.split('/')[2]}")
else:
    rec(group, "返回的支付链接域名/回跳参数", "CHECK", "未返回支付链接（见上一条 resp）")
if order_id:
    c, d, ms = call("GET", f"/api/payment/order-status?order={order_id}", token=TA)
    rec(group, "新单 order-status（应 pending 未到账）", "OK" if d.get("status") in ("pending", "failed") else "CHECK", f"resp={json.dumps(d, ensure_ascii=False)[:160]}")
    c, d2, ms = call("GET", f"/api/payment/order-status?order={order_id}", token=TG)
    rec(group, "用别人的 token 查该订单（越权读取）", "OK" if d2.get("status") in (None, "unknown") or d2.get("error") else "VULN", f"resp={json.dumps(d2, ensure_ascii=False)[:140]}")
c, d, ms = call("GET", "/api/payment/order-status?order=qa-not-exist-" + uuid.uuid4().hex[:8], token=TA)
rec(group, "查不存在的 order（注意兜底逻辑）", "INFO", f"resp={json.dumps(d, ensure_ascii=False)[:160]}")
c, d, ms = call("GET", "/api/payment/my-orders", token=TA)
rec(group, "我的订单列表", "INFO", f"count={d.get('count')} 最新={json.dumps((d.get('orders') or [{}])[0], ensure_ascii=False)[:150]}")

# 4. webhook 拒绝非法请求
group = "Webhook（无有效签名）"
for name, raw_body, sig in [
    ("空 body", "", ""),
    ("无签名 JSON", json.dumps({"notification_type": "order_paid", "user": {"id": {"value": GID}}, "transaction": {"id": "qa-fake-" + uuid.uuid4().hex[:6]}}), ""),
    ("垃圾签名", json.dumps({"notification_type": "order_paid", "user": {"id": {"value": GID}}, "transaction": {"id": "qa-fake2"}}), "Signature deadbeef"),
]:
    cmd = ["curl", "-sS", "-m", "20", "-X", "POST", "-o", "/tmp/pay_probe_resp.bin", "-w", "%{http_code}",
           "-H", "Content-Type: application/json"]
    if sig:
        cmd += ["-H", "Authorization: " + sig]
    if raw_body:
        cmd += ["--data-binary", raw_body]
    cmd += [BASE + "/api/payment/webhook"]
    r = subprocess.run(cmd, capture_output=True, text=True)
    code = r.stdout.strip()
    body = open("/tmp/pay_probe_resp.bin", "rb").read().decode("utf-8", "replace")[:120]
    rec(group, name, "OK" if code in ("400", "401", "403") and "ok\":true" not in body else "VULN", f"HTTP {code} resp={body}")
b5 = call("GET", f"/api/balance/get/{GID}")[1]
rec(group, "探测后游客余额是否被非法入账", "OK" if b5.get("gems") == bal2.get("gems") and b5.get("gold") == bal3.get("gold") else "VULN",
    f"gold={b5.get('gold')} gems={b5.get('gems')} (期望 gold={bal3.get('gold')} gems={bal2.get('gems')})")

json.dump({"base": BASE, "guest_id": GID, "results": OUT}, open("/tmp/pay_probe_result.json", "w"), ensure_ascii=False, indent=2)
print("\n--- summary ---")
for v in ("VULN", "CHECK", "WARN", "INFO", "OK"):
    print(v, sum(1 for r in OUT if r["verdict"] == v))

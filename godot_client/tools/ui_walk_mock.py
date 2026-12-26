#!/usr/bin/env python3
"""UI 按钮走查专用本地 mock 后端（127.0.0.1:8792）。
只在自动化走查时通过 ZG_API_BASE 指向它，绝不接触生产数据。"""
import json, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
LOG = open("/tmp/ui_walk_mock_requests.log", "a", buffering=1)

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n).decode() if n else ""
    def _send(self, obj, code=200, ctype="application/json"):
        raw = obj if isinstance(obj, bytes) else json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code); self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def handle_any(self, method):
        p = self.path.split("?")[0]; body = self._body()
        LOG.write(json.dumps({"m": method, "p": self.path, "auth": bool(self.headers.get("Authorization")), "b": body[:160]}, ensure_ascii=False) + "\n")
        if p == "/api/health": return self._send({"status": "ok"})
        if p in ("/api/auth/device", "/api/auth/guest"):
            return self._send({"token": "mock_token_abc", "player": {"id": "mock_player", "name": "测试玩家", "elo": 1000, "rank": 1, "email": "mock@example.com"}})
        if p == "/api/auth/login":
            return self._send({"token": "mock_token_abc", "player": {"id": "mock_player", "name": "测试玩家", "rank": 1, "email": "mock@example.com"}})
        if p == "/api/auth/register":
            return self._send({"token": "mock_token_abc", "player": {"id": "mock_player", "name": "测试玩家", "elo": 1000, "email": "mock@example.com"}})
        if p.startswith("/api/player/"):
            return self._send({"id": "mock_player", "name": "测试玩家", "elo": 1000, "wins": 0, "losses": 0, "gems": 100, "gold": 1000, "balanceVersion": 1, "sandboxPayment": False})
        if p == "/api/announcements": return self._send([])
        if p == "/api/version": return self._send({"version": "1.1.9", "url": ""})
        if p == "/api/leaderboard": return self._send([])
        if p == "/api/hero-stats": return self._send({})
        if p.startswith("/api/rank/"): return self._send({"rank": 1})
        if p == "/api/rankings": return self._send({"rows": [], "myRank": 1})
        if p.startswith("/api/balance/get/"): return self._send({"gems": 100, "gold": 1000, "balanceVersion": 1})
        if p.startswith("/api/balance/transactions/"): return self._send([])
        if p == "/api/balance/add-gold": return self._send({"success": True, "gold": 1100})
        if p in ("/api/balance/spend-gems", "/api/balance/spend-gold"): return self._send({"success": True, "gems": 90, "gold": 900})
        if p == "/api/balance/exchange": return self._send({"success": True, "gems": 80, "gold": 1500})
        if p == "/api/card/disenchant": return self._send({"success": True, "gems": 105, "gold": 1010})
        if p == "/api/checkin": return self._send({"success": True, "gold": 1010, "gems": 100, "day": 1})
        if p == "/api/save/version": return self._send({"success": True, "updatedAt": "2026-12-26T00:00:00.000Z"})
        if p == "/api/save": return self._send({"save": {}, "updatedAt": "2026-12-26T00:00:00.000Z", "success": True})
        if p == "/api/payment/my-orders": return self._send({"count": 0, "orders": []})
        if p == "/api/payment/order-status": return self._send({"status": "unknown", "credited": False, "gems": 0})
        if p.startswith("/api/payment/recent/"): return self._send({"credited": False, "amount": 0})
        if p == "/api/payment/create-token": return self._send({"error": "mock: payment disabled in UI walk"})
        if p == "/api/match/join": return self._send({"status": "queued", "queueSize": 1})
        if p == "/api/match/check": return self._send({"matched": False})
        if p == "/api/match/leave": return self._send({"success": True})
        if p == "/api/match/list": return self._send({"matches": []})
        if p == "/api/game/poll-actions": return self._send({"actions": [], "room": None})
        if p.startswith("/api/ad-event") or p.startswith("/api/analytics"): return self._send({"success": True})
        if p == "/api/support/tickets": return self._send({"success": True, "tickets": []})
        if p == "/api/player/update-stats": return self._send({"success": True})
        return self._send({})

    def do_GET(self): self.handle_any("GET")
    def do_POST(self): self.handle_any("POST")
    def do_PUT(self): self.handle_any("PUT")
    def do_DELETE(self): self.handle_any("DELETE")

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8792), H).serve_forever()

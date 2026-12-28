#!/usr/bin/env python3
"""支付/资产客户端弱网与异常响应注入用的本地 mock（只用于故障注入测试，绝不指向真实数据）。"""
import json, time, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
LOG = open("/tmp/paymock/requests.log", "a", buffering=1)
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def _read(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n).decode() if n else ""
    def _send(self, code, raw: bytes, ctype="application/json"):
        self.send_response(code); self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def _json(self, code, obj): self._send(code, json.dumps(obj, ensure_ascii=False).encode())
    def handle_any(self, method):
        p = self.path.split("?")[0]; body = self._read()
        LOG.write(json.dumps({"m": method, "p": self.path, "auth": bool(self.headers.get("Authorization")), "body": body[:300]}, ensure_ascii=False) + "\n")
        if p == "/api/health": return self._json(200, {"status": "ok", "ts": time.time()})
        if p == "/api/test/nonjson": return self._send(200, b"false")
        if p == "/api/test/html500": return self._send(500, b"<html><body>502 Bad Gateway</body></html>", "text/html")
        if p == "/api/test/slow":
            import urllib.parse
            q = urllib.parse.parse_qs(self.path.split("?",1)[1] if "?" in self.path else "")
            time.sleep(float(q.get("s", ["3"])[0])); return self._json(200, {"status": "slow"})
        if p == "/api/test/echo": return self._json(200, {"method": method, "auth": bool(self.headers.get("Authorization")), "body": json.loads(body) if body else None, "path": self.path})
        if p == "/api/payment/create-token":
            b = json.loads(body) if body else {}
            return self._json(200, {"url": "https://sandbox-secure.xsolla.com/paystation4/?token=mock-token", "orderId": "mock-order-001", "_echo": b})
        if p.startswith("/api/balance/get/"): return self._json(200, {"gems": 100, "gold": 1000, "balanceVersion": 1})
        if p == "/api/payment/order-status": return self._json(200, {"status": "pending", "credited": False, "gems": 0})
        if p.startswith("/api/payment/recent/"): return self._json(200, {"credited": False, "amount": 0, "auth": bool(self.headers.get("Authorization"))})
        if p.startswith("/api/balance/transactions/"):
            return self._json(200 if self.headers.get("Authorization") else 401, ([] if self.headers.get("Authorization") else {"error": "Unauthorized"}))
        if p == "/api/game/poll-actions": return self._send(200, b"false")
        if p == "/api/balance/verify-iap": return self._json(200, {"error": "Apple verify status 21002"})
        return self._json(404, {"error": "mock not found", "path": p})
    def do_GET(self): self.handle_any("GET")
    def do_POST(self): self.handle_any("POST")
    def do_PUT(self): self.handle_any("PUT")
if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8791), H).serve_forever()

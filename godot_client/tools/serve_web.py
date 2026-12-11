#!/usr/bin/env python3
"""本地预览 Web 构建：带 no-store 头的静态服务器。

用 `python3 -m http.server` 预览时它不发 Cache-Control，浏览器会按启发式缓存
去缓存 index.pck（十几 MB），结果改完代码刷新还是旧版本，每次都得 ⌘⇧R。
这里统一给 no-store，刷新即最新。

用法：python3 tools/serve_web.py [--port 8123] [--root build/web]
"""
from __future__ import annotations

import argparse
import functools
import http.server
import pathlib
import socketserver


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store, must-revalidate")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        # Godot Web 的线程版需要 COOP/COEP；单线程构建加了也无害
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()

    def log_message(self, fmt: str, *args) -> None:  # 安静一点
        pass


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8123)
    ap.add_argument("--root", default="build/web")
    ns = ap.parse_args()
    root = pathlib.Path(__file__).resolve().parent.parent / ns.root
    handler = functools.partial(Handler, directory=str(root))
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.ThreadingTCPServer(("127.0.0.1", ns.port), handler) as srv:
        print(f"serving {root} at http://127.0.0.1:{ns.port}/ (no-store)")
        srv.serve_forever()


if __name__ == "__main__":
    main()
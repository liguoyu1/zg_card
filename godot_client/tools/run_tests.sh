#!/usr/bin/env bash
# 无头自测：不开窗口、不抢焦点
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
exec "${GODOT:-godot}" --headless --path . tests/test_runner.tscn

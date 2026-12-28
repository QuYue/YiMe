#!/usr/bin/env bash
# YiMe 构建脚本：编译 Release + 预构建 SharedSupport + ad-hoc 签名
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/../Makefile" && -d "$SCRIPT_DIR/../sources" ]]; then
  ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
elif [[ -f "$SCRIPT_DIR/../upstream/squirrel/Makefile" && -d "$SCRIPT_DIR/../upstream/squirrel/sources" ]]; then
  ROOT="$(cd "$SCRIPT_DIR/../upstream/squirrel" && pwd)"
else
  echo "找不到 Squirrel 源码根目录（需要 Makefile 与 sources/）" >&2
  exit 1
fi
cd "$ROOT"

echo "== 1/3 make release =="
make release

APP="$ROOT/build/Build/Products/Release/YiMe.app"
[[ -d "$APP" ]] || { echo "找不到构建产物: $APP" >&2; exit 1; }

echo "== 2/3 预构建 SharedSupport（必须在签名前） =="
( cd "$APP/Contents/SharedSupport" && "../MacOS/YiMe" --build )

echo "== 3/3 ad-hoc 签名 =="
codesign --force --deep --sign - --entitlements resources/Squirrel.entitlements "$APP"
codesign --verify --deep --strict "$APP"

echo "构建完成: $APP"

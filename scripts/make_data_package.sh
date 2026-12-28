#!/usr/bin/env bash
# 生成首次启动下载用的 YiMe-data.zip（小鹤音形静态数据 + 编译词典）
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC="$ROOT/flypy-data"
OUT="${1:-$ROOT/package/YiMe-data.zip}"

[[ -d "$SRC" ]] || { echo "找不到 $SRC" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/build"
for f in flypy.prism.bin flypy.reverse.bin flypy.table.bin; do
  [[ -f "$SRC/$f" ]] || { echo "缺少 $SRC/$f" >&2; exit 1; }
  cp "$SRC/$f" "$TMP/build/$f"
done
for f in flypy_shape.dict.yaml flypydz.dict.yaml flypy_sys.txt "flypy_full全码字.txt" flypy_top.txt flypy_user.txt custom_phrase_double.txt "模式切换&补充简码方案.txt"; do
  [[ -f "$SRC/$f" ]] || { echo "缺少 $SRC/$f" >&2; exit 1; }
  cp "$SRC/$f" "$TMP/$f"
done
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
( cd "$TMP" && /usr/bin/zip -r -X "$OUT" . -x '.*' >/dev/null )
mkdir -p "$ROOT/dist"
cp "$OUT" "$ROOT/dist/YiMe-data.zip"
echo "已生成: $OUT"
echo "已同步: $ROOT/dist/YiMe-data.zip"

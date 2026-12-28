#!/usr/bin/env bash
# 更新 YiMe 的词库与音形数据
#  - 小鹤音形数据包（YiMe-data.zip）：flypy.*.bin、形码/反查表、基础文本
#  - 雾凇词库（rime_ice）：cn_dicts/en_dicts/opencc + 词典声明文件
# 由 YiMe 右键菜单「更新词库…」与首次启动引导调用：update-rime-ice.sh --apply
# 也可手动运行：./update-rime-ice.sh [--dry-run|--apply] [--reload]
# 不动 schema、*.custom.yaml 与用户词库/词频（flypy_user/top、custom_phrase_double 仅缺失时创建）。
set -euo pipefail

DST="${RIME_DIR:-$HOME/Library/Yime}"
MODE="dry-run"
RELOAD=0
RIME_URL="${UPDATE_URL:-https://mirror.nju.edu.cn/github-release/iDvel/rime-ice/LatestRelease/full.zip}"
DATA_URL_OVERRIDE="${YIME_DATA_URL:-}"
if [[ -n "$DATA_URL_OVERRIDE" ]]; then
  DATA_URLS=("$DATA_URL_OVERRIDE")
else
  DATA_URLS=(
    "https://cdn.jsdelivr.net/gh/QuYue/YiMe@yime/dist/YiMe-data.zip?v=yime-1.1.2-r4"
    "https://ghproxy.net/https://github.com/QuYue/YiMe/releases/latest/download/YiMe-data.zip"
    "https://github.com/QuYue/YiMe/releases/latest/download/YiMe-data.zip"
  )
fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PROGRESS_FILE="${YIME_UPDATE_PROGRESS:-}"

progress() {
  if [[ -n "$PROGRESS_FILE" ]]; then
    printf '%s\t%s\n' "$1" "${2:-}" > "${PROGRESS_FILE}.tmp" 2>/dev/null && \
      mv "${PROGRESS_FILE}.tmp" "$PROGRESS_FILE" 2>/dev/null || true
  fi
}

fail() {
  echo "$1"
  progress error ""
  exit 1
}

download_with_progress() {
  local url="$1" dest="$2" stage="$3"
  local total pid size pct
  progress "$stage" 0
  total=$(/usr/bin/curl -sIL --max-time 30 "$url" 2>/dev/null | tr -d '\r' | awk 'tolower($1)=="content-length:"{v=$2} END{print v+0}')
  /usr/bin/curl -fsSL --connect-timeout 10 --max-time 300 --retry 2 -o "$dest" "$url" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [[ -s "$dest" && "${total:-0}" -gt 0 ]]; then
      size=$(/usr/bin/stat -f%z "$dest" 2>/dev/null || echo 0)
      pct=$(( size * 100 / total ))
      if [[ $pct -gt 99 ]]; then pct=99; fi
      progress "$stage" "$pct"
    fi
    sleep 0.2
  done
  if ! wait "$pid"; then
    return 1
  fi
  progress "$stage" 100
  return 0
}

download_first_available() {
  local dest="$1" stage="$2"
  shift 2
  local url
  for url in "$@"; do
    echo "尝试下载: $url"
    if download_with_progress "$url" "$dest" "$stage"; then
      return 0
    fi
    echo "该来源失败，尝试下一个..."
    rm -f "$dest"
    progress "$stage" 0
  done
  fail "下载失败：所有来源均不可用"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) MODE="apply"; shift ;;
    --dry-run) MODE="dry-run"; shift ;;
    --reload) RELOAD=1; shift ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 1 ;;
  esac
done

mkdir -p "$DST" 2>/dev/null || fail "无法创建 YiMe 数据目录: $DST"

progress prepare 0
echo "[$(date '+%F %T')] 更新 YiMe 数据（小鹤音形 + 雾凇词库）"
echo "音形数据: ${DATA_URLS[*]}"
echo "雾凇词库: $RIME_URL"
echo "目标:     $DST"
echo "模式:     $MODE"
echo

echo "== 1/2 小鹤音形数据 =="
DATA_ZIP="$TMP/YiMe-data.zip"
download_first_available "$DATA_ZIP" "flypy-download" "${DATA_URLS[@]}"
echo "下载完成。"
progress flypy-verify ""
if ! /usr/bin/unzip -q "$DATA_ZIP" -d "$TMP/yime-data"; then
  fail "小鹤音形数据包解压失败。"
fi
DSRC="$TMP/yime-data"
[[ -f "$DSRC/flypy_shape.dict.yaml" && -f "$DSRC/build/flypy.table.bin" ]] || fail "小鹤音形数据包结构异常。"

if [[ "$MODE" == "apply" ]]; then
  progress flypy-sync ""
  mkdir -p "$DST/build"
  for f in flypy.prism.bin flypy.reverse.bin flypy.table.bin; do
    [[ -f "$DSRC/build/$f" ]] || fail "小鹤音形数据包缺少 build/$f"
    cp "$DSRC/build/$f" "$DST/build/$f"
  done
  for f in flypy_shape.dict.yaml flypydz.dict.yaml flypy_sys.txt "flypy_full全码字.txt" "模式切换&补充简码方案.txt"; do
    [[ -f "$DSRC/$f" ]] && cp "$DSRC/$f" "$DST/$f"
  done
  # 用户可编辑词库：只在缺失时创建空白/默认模板，不覆盖已有内容
  for f in flypy_user.txt flypy_top.txt custom_phrase_double.txt; do
    if [[ -f "$DSRC/$f" && ! -f "$DST/$f" ]]; then
      cp "$DSRC/$f" "$DST/$f"
    fi
  done
  echo "已写入小鹤音形数据（保留已有用户词库/短语文件）。"
  echo
else
  echo "dry-run：将写入小鹤音形数据（flypy.*.bin、形码/反查表与基础文本）。"
  echo
fi

echo "== 2/2 雾凇词库 =="
RIME_ZIP="$TMP/rime-ice.zip"
if ! download_with_progress "$RIME_URL" "$RIME_ZIP" "download"; then
  fail "雾凇词库下载失败：$RIME_URL"
fi
echo "下载完成。"
progress verify ""
if ! /usr/bin/unzip -q "$RIME_ZIP" -d "$TMP/rime-ice"; then
  fail "雾凇词库压缩包解压失败。"
fi
SRC="$TMP/rime-ice"
[[ -f "$SRC/cn_dicts/8105.dict.yaml" ]] || fail "压缩包结构异常，缺 cn_dicts/8105.dict.yaml"

DIRS=(cn_dicts en_dicts opencc)
FILES=(rime_ice.dict.yaml melt_eng.dict.yaml radical_pinyin.dict.yaml custom_phrase.txt)

if [[ "$MODE" == "apply" ]]; then
  progress backup ""
  BK="$DST/backups/rime-ice-update-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$BK"
  for d in "${DIRS[@]}"; do
    if [[ -d "$DST/$d" ]]; then
      cp -R "$DST/$d" "$BK/"
    fi
  done
  for f in "${FILES[@]}"; do
    if [[ -f "$DST/$f" ]]; then
      cp "$DST/$f" "$BK/"
    fi
  done
  echo "已备份当前词库: $BK"
  echo
fi

if [[ "$MODE" == "apply" ]]; then
  progress sync ""
fi
for d in "${DIRS[@]}"; do
  mkdir -p "$DST/$d"
  if [[ "$MODE" == "apply" ]]; then
    /usr/bin/rsync -a "$SRC/$d/" "$DST/$d/"
    echo "  已同步 $d/"
  else
    n=$(/usr/bin/rsync -an --itemize-changes "$SRC/$d/" "$DST/$d/" 2>/dev/null | wc -l | tr -d ' ')
    echo "  $d/  预计变更 $n 项"
  fi
done

for f in "${FILES[@]}"; do
  if [[ ! -f "$SRC/$f" ]]; then
    echo "  上游缺 $f，跳过"
    continue
  fi
  if [[ "$MODE" == "apply" ]]; then
    cp "$SRC/$f" "$DST/$f"
    echo "  已更新 $f"
  else
    if [[ -f "$DST/$f" ]] && cmp -s "$SRC/$f" "$DST/$f"; then
      echo "  相同   $f"
    else
      echo "  替换   $f"
    fi
  fi
done

if [[ "$MODE" == "apply" ]]; then
  mkdir -p "$DST/backups"
  date '+%F %T' > "$DST/backups/rime-ice-last-update.txt"
  progress done 100
  echo
  echo "数据同步完成。"
  if [[ "$RELOAD" == "1" ]]; then
    if [[ -x "/Library/Input Methods/YiMe.app/Contents/MacOS/YiMe" ]]; then
      "/Library/Input Methods/YiMe.app/Contents/MacOS/YiMe" --reload || true
      echo "已发送重新部署通知。"
    fi
  fi
else
  echo
  echo "试运行结束。确认后执行：$0 --apply"
fi

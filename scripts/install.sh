#!/usr/bin/env bash
# YiMe 安装脚本：只安装并注册/启用 /Library/Input Methods/YiMe.app
# 不触碰官方 /Library/Input Methods/Squirrel.app 或 ~/Library/Rime。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="/Library/Input Methods/YiMe.app"
APP=""
SELECT=0
CHECK=0

usage() {
  cat <<'USAGE'
用法: ./scripts/install.sh [--app APP路径] [--select] [--check]
  --app PATH   指定 YiMe.app 路径（默认 build/Build/Products/Release/YiMe.app）
  --select     安装后立即切换为 YiMe（默认只注册并启用，不打断当前输入法）
  --check      只做校验，不安装
  -h, --help   显示本帮助
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) [[ $# -ge 2 ]] || { echo "--app 需要路径" >&2; exit 1; }; APP="$2"; shift 2 ;;
    --select) SELECT=1; shift ;;
    --check) CHECK=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ -z "$APP" ]]; then
  if [[ -f "$SCRIPT_DIR/../Makefile" && -d "$SCRIPT_DIR/../sources" ]]; then
    ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
  elif [[ -f "$SCRIPT_DIR/../upstream/squirrel/Makefile" ]]; then
    ROOT="$(cd "$SCRIPT_DIR/../upstream/squirrel" && pwd)"
  else
    echo "找不到 Squirrel 源码根目录，请用 --app 指定 YiMe.app" >&2
    exit 1
  fi
  APP="$ROOT/build/Build/Products/Release/YiMe.app"
fi
APP="$(cd "$(dirname "$APP")" 2>/dev/null && pwd)/$(basename "$APP")" || true

[[ -d "$APP" ]] || { echo "找不到 app: $APP（请先运行 scripts/build.sh）" >&2; exit 1; }
PLIST="$APP/Contents/Info.plist"
[[ -f "$PLIST" ]] || { echo "缺少 Info.plist: $PLIST" >&2; exit 1; }

plist_get() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
fail() { echo "校验失败: $1" >&2; exit 1; }

[[ "$(plist_get CFBundleIdentifier)" == "com.quyue.inputmethod.yime" ]] || fail "CFBundleIdentifier 不是 com.quyue.inputmethod.yime"
[[ "$(plist_get CFBundleExecutable)" == "YiMe" ]] || fail "CFBundleExecutable 不是 YiMe"
[[ "$(plist_get TISInputSourceID)" == "com.quyue.inputmethod.yime" ]] || fail "TISInputSourceID 不是 com.quyue.inputmethod.yime"
[[ "$(plist_get InputMethodConnectionName)" == "com.quyue.inputmethod.yime_Connection" ]] || fail "InputMethodConnectionName 不是 com.quyue.inputmethod.yime_Connection"
[[ "$(plist_get InputMethodServerControllerClass)" == "YiMe.SquirrelInputController" ]] || fail "InputMethodServerControllerClass 不符"
grep -q "im.rime.inputmethod.Squirrel" "$PLIST" && fail "Info.plist 仍含官方 Squirrel 输入源 ID"
[[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]] && fail "app 仍包含 Sparkle.framework"

LOGIN_USER="$(stat -f%Su /dev/console 2>/dev/null || true)"
if [[ -z "$LOGIN_USER" || "$LOGIN_USER" == "root" ]]; then
  LOGIN_USER="${SUDO_USER:-$(id -un)}"
fi

echo "源 app:   $APP"
echo "安装目标: $DEST"
echo "登录用户: $LOGIN_USER"

if [[ "$CHECK" == "1" ]]; then
  echo "校验通过（--check，不安装）。"
  exit 0
fi

if [[ $EUID -eq 0 ]]; then SUDO=(); else SUDO=(sudo); fi

run_as_user() {
  if [[ $EUID -eq 0 ]]; then
    if [[ "$LOGIN_USER" == "root" ]]; then "$@"; else /usr/bin/sudo -u "$LOGIN_USER" "$@"; fi
  else
    sudo -u "$LOGIN_USER" "$@"
  fi
}

killall YiMe 2>/dev/null || true
"${SUDO[@]}" rm -rf "$DEST"
"${SUDO[@]}" ditto "$APP" "$DEST"
"${SUDO[@]}" chown -R root:wheel "$DEST"

echo "== 注册输入源 =="
"${SUDO[@]}" "$DEST/Contents/MacOS/YiMe" --register-input-source
echo "== 启用输入源（登录用户） =="
run_as_user "$DEST/Contents/MacOS/YiMe" --enable-input-source
if [[ "$SELECT" == "1" ]]; then
  echo "== 切换为 YiMe =="
  run_as_user "$DEST/Contents/MacOS/YiMe" --select-input-source || true
fi

echo "安装完成。若旧应用里按键无反应，请重启该应用或注销重新登录。"

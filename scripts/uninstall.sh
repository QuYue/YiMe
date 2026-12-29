#!/usr/bin/env bash
# YiMe 卸载脚本：只删除 /Library/Input Methods/YiMe.app；默认保留 ~/Library/Yime。
# 不触碰官方 /Library/Input Methods/Squirrel.app 或 ~/Library/Rime。
set -euo pipefail

DEST="/Library/Input Methods/YiMe.app"
PURGE=0

usage() {
  cat <<'USAGE'
用法: ./scripts/uninstall.sh [--purge-data]
  --purge-data  同时删除用户数据 ~/Library/Yime（不可恢复，默认保留）
  -h, --help    显示本帮助
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --purge-data) PURGE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ "$DEST" == "/Library/Input Methods/YiMe.app" ]] || { echo "目标路径异常，拒绝执行" >&2; exit 1; }

LOGIN_USER="$(stat -f%Su /dev/console 2>/dev/null || true)"
if [[ -z "$LOGIN_USER" || "$LOGIN_USER" == "root" ]]; then
  LOGIN_USER="${SUDO_USER:-$(id -un)}"
fi
USER_HOME="$(eval echo "~$LOGIN_USER")"
DATA_DIR="$USER_HOME/Library/Yime"

killall YiMe 2>/dev/null || true

run_root() {
  if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi
}
if [[ -e "$DEST" ]]; then
  run_root rm -rf "$DEST"
  echo "已删除 $DEST"
else
  echo "未找到 $DEST（可能已卸载）"
fi

if [[ "$PURGE" == "1" ]]; then
  if [[ "$DATA_DIR" == "$USER_HOME/Library/Yime" && -d "$DATA_DIR" ]]; then
    rm -rf "$DATA_DIR"
    echo "已删除用户数据 $DATA_DIR"
  else
    echo "未找到用户数据 $DATA_DIR"
  fi
else
  echo "已保留用户数据 $DATA_DIR（如需删除请加 --purge-data）"
fi

echo "官方 Squirrel.app 与 ~/Library/Rime 未改动。请注销重新登录以刷新输入法菜单。"

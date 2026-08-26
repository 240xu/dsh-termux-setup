#!/usr/bin/env bash
# dsh Termux 一键更新：先刷新补丁器到最新 → 再跑安装器（幂等）
set -uo pipefail
RAW="https://raw.githubusercontent.com/240xu/dsh-termux-setup/main"
MIRROR="https://cdn.jsdelivr.net/gh/240xu/dsh-termux-setup@main"
FIX="$HOME/.dsh/fix-termux.sh"
FIX_TMP="$FIX.tmp"

warn() { printf '\033[1;33m[update]\033[0m %s\n' "$*"; }

refresh() {
  for try in "$RAW" "$MIRROR"; do
    curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 \
      "$try/fix-termux.sh" -o "$FIX_TMP" 2>/dev/null && [ -s "$FIX_TMP" ] || { rm -f "$FIX.tmp"; continue; }
    mv "$FIX.tmp" "$FIX"; return 0
  done
  rm -f "$FIX.tmp"; return 1
}

if refresh; then
  echo "[update] fix-termux.sh 已刷新到最新版"
else
  warn "在线刷新失败（网络原因），将使用本地现有补丁器继续更新"
fi

curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 180 \
  "$RAW/install.sh" -o /dev/stdout </dev/null | bash
RC=${PIPESTATUS[1]:-0}
[ "$RC" = 0 ] && echo "[update] 完成" || warn "install.sh 退出码 $RC——按其输出处理"
exit "$RC"

#!/usr/bin/env bash
# dsh Termux 一键更新 = 拉取最新安装器并执行（补丁器由安装器自行校验刷新）
set -uo pipefail
RAW="https://raw.githubusercontent.com/240xu/dsh-termux-setup/main"
MIRROR="https://cdn.jsdelivr.net/gh/240xu/dsh-termux-setup@main"
TMP="$HOME/.dsh/install.latest.tmp"
DEST="$HOME/.dsh/install.latest.sh"

warn() { printf '\033[1;33m[update]\033[0m %s\n' "$*"; }
mkdir -p "$HOME/.dsh"

OK=0
for BASE in "$RAW" "$MIRROR"; do
  echo "[update] 拉取最新安装器: $BASE ..."
  if curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 120 \
       "$BASE/install.sh" -o "$TMP" 2>/dev/null && [ -s "$TMP" ]; then
    mv "$TMP" "$DEST"; OK=1; break
  fi
  rm -f "$TMP"
done

if [ "$OK" != 1 ]; then
  warn "下载失败——检查网络后重试；或直接执行本地旧版: bash ~/.dsh/fix-termux.sh"
  exit 1
fi

bash "$DEST" </dev/null
RC=$?
[ $RC -eq 0 ] && echo "[update] 完成" || warn "install.sh 退出码 $RC ——按其输出处理"
exit $RC

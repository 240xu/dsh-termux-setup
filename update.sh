#!/usr/bin/env bash
# dsh Termux 一键更新：重跑安装器（幂等）= 拉新版本 + 重打全部补丁
set -uo pipefail
RAW="https://raw.githubusercontent.com/240xu/dsh-termux-setup/main"
FIX="$HOME/.dsh/fix-termux.sh"
curl -fsSL "$RAW/install.sh" | bash || exit 1
# 刷新本地补丁脚本到最新版
curl -fsSL "$RAW/fix-termux.sh" -o "$FIX" && echo "[update] fix-termux.sh 已刷新"
echo "[update] 完成"

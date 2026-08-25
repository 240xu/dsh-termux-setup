#!/usr/bin/env bash
# =============================================================
# DeepSeek Harness (dsh) — Termux 一键安装 v2
# 用法:  curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/install.sh | bash
# 幂等：重复执行 = 重新安装/修复。
# 非 Termux 桌面机：自动退化为普通 npx 安装。
# =============================================================
set -uo pipefail

PREFIX=${PREFIX:-/data/data/com.termux/files/usr}
DSH_BIN="$PREFIX/bin/dsh"
FIX="$HOME/.dsh/fix-termux.sh"
RAW="https://raw.githubusercontent.com/240xu/dsh-termux-setup/main"

log()  { printf '\033[1;32m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*"; exit 1; }

is_termux() { [ -d /data/data/com.termux ] && [ -x "$PREFIX/bin/pkg" ]; }

# ---------- 0) 非 Termux ----------
if ! is_termux; then
  log "非 Termux 环境：直接 npx 安装（无需兼容补丁）"
  command -v node >/dev/null 2>&1 || die "请先安装 Node.js >= 20"
  npx -y @deepseek-ai/dsh --version || die "npx 安装失败"
  log "完成！启动: npx -y @deepseek-ai/dsh web"
  exit 0
fi

# ---------- 1) 依赖 ----------
command -v node >/dev/null 2>&1 || { log "安装 nodejs..."; pkg install -y nodejs || die "nodejs 失败"; }
command -v clang >/dev/null 2>&1 || pkg install -y clang || true
command -v make >/dev/null 2>&1 || pkg install -y make || true
command -v python3 >/dev/null 2>&1 || pkg install -y python || true
log "node $(node -v 2>/dev/null) / npm $(npm -v 2>/dev/null)"

# ---------- 2) 安装 dsh ----------
log "安装 @deepseek-ai/dsh（全局，--ignore-scripts）..."
npm install -g --ignore-scripts @deepseek-ai/dsh 2>&1 | tail -2 || die "npm 安装失败"
BINJS="$PREFIX/lib/node_modules/@deepseek-ai/dsh/lib/bin.js"
sed -i '1s|.*|#!'"$PREFIX"'/bin/node --expose-internals|' "$BINJS"
"$DSH_BIN" --version >/dev/null 2>&1 || npx -y @deepseek-ai/dsh --version >/dev/null 2>&1 || die "dsh 不可用"

# ---------- 3) 物化 profile bundles ----------
PP="$HOME/.dsh/profiles/node_modules/@deepseek-ai/dsh-permission-presets/lib/index.js"
if [ ! -f "$PP" ]; then
  log "首次启动以下载 profile bundles（下载量大；koffi 报错属预期）..."
  for i in 1 2 3; do
    timeout 420 "$DSH_BIN" --profile headless "bootstrap" >/dev/null 2>&1
    [ -f "$PP" ] && break
    warn "第 ${i} 轮未完成，重试..."
  done
  [ -f "$PP" ] || die "bundles 下载失败，检查网络后重跑"
fi

# ---------- 4) Termux 兼容补丁（9 组，幂等） ----------
log "应用 Termux 兼容补丁..."
if [ ! -f "$FIX" ]; then
  mkdir -p "$(dirname "$FIX")"
  curl -fsSL "$RAW/fix-termux.sh" -o "$FIX" || die "fix-termux.sh 下载失败"
fi
bash "$FIX" || die "fix-termux.sh 执行失败"

# ---------- 5) 可选：联网搜索插件（公开仓库，开箱即用） ----------
if dsh --profile headless "ping" >/dev/null 2>&1 || true; then :; fi
if ! ls "$HOME/.dsh/profiles/web/node_modules/@240xu/dsh-websearch" >/dev/null 2>&1; then
  log "安装联网搜索插件 dsh-websearch（可选增强）..."
  timeout 300 npm install --prefix "$HOME/.dsh-plugins-src" "github:240xu/dsh-websearch" >/dev/null 2>&1 \
    && log "插件已下载。启动后在 插件市场 或重启 dsh 生效。" \
    || warn "搜索插件跳装失败（不影响主功能），可稍后手动装"
fi

# ---------- 6) 验证 ----------
log "验证启动..."
OUT=$(timeout 120 "$DSH_BIN" --profile headless "ping" 2>&1 || true)
if echo "$OUT" | grep -qE "MISSING_CREDENTIAL|no API key"; then
  log "启动验证通过（只差 API key）"
elif echo "$OUT" | grep -qiE "Error:|failed to load"; then
  warn "仍有错误:"; echo "$OUT" | tail -12
  warn "可重跑本脚本修复"
else
  log "启动验证通过"
fi

# ---------- 7) 启动 Web UI ----------
WEB_URL=$(curl -s -m 3 http://127.0.0.1:3080/ -o /dev/null -w "%{http_code}" 2>/dev/null)
if [ "$WEB_URL" != "200" ]; then
  log "启动 Web UI ..."
  setsid nohup "$DSH_BIN" web > "$HOME/dsh-web-3080.log" 2>&1 < /dev/null &
  sleep 12
  curl -s -o /dev/null -m 5 http://127.0.0.1:3080/ && log "Web UI 已启动: http://127.0.0.1:3080" \
    || warn "未就绪，日志 ~/dsh-web-3080.log"
else
  log "Web UI 已在运行: http://127.0.0.1:3080"
fi

cat <<'EOF'

================ 安装完成 ================
浏览器打开:  http://127.0.0.1:3080
终端问答:    dsh --profile headless "你的问题"

配置 API key:
  export DEEPSEEK_API_KEY=sk-xxxx   （写入 ~/.bashrc 可持久化）
  或 Web UI -> Settings -> Models 填写

更新:        bash <(curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/update.sh)
==========================================
EOF

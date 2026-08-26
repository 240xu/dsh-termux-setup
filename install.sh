#!/usr/bin/env bash
# =============================================================
# DeepSeek Harness (dsh) — Termux 一键安装 v2.1
# 用法:  curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/install.sh | bash
# 幂等：重复执行 = 重新安装/修复。全程约 10-25 分钟（视网络与机型）。
# 非 Termux 桌面机：自动退化为普通 npx 安装。
# =============================================================
set -uo pipefail

PREFIX=${PREFIX:-/data/data/com.termux/files/usr}
DSH_BIN="$PREFIX/bin/dsh"
FIX="$HOME/.dsh/fix-termux.sh"
FIX_TMP="$FIX.tmp"
RAW="https://raw.githubusercontent.com/240xu/dsh-termux-setup/main"
MIRROR="https://cdn.jsdelivr.net/gh/240xu/dsh-termux-setup@main"
NPM_LOG="$HOME/.dsh/npm-install.log"

log()  { printf '\033[1;32m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

is_termux() { [ -d /data/data/com.termux ] && [ -x "$PREFIX/bin/pkg" ]; }

# 防并发（flock 不可用时退化为 mkdir 锁）
LOCK_DIR="$HOME/.dsh"
mkdir -p "$LOCK_DIR"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK_DIR/.setup.lock"
  flock -n 9 || die "已有另一个安装/更新在进行中。若确认没有，删除 $LOCK_DIR/.setup.lock 后重试。"
else
  LOCKD="$LOCK_DIR/.setup.lockd"
  mkdir "$LOCKD" 2>/dev/null || die "已有另一个安装/更新在进行中（锁: $LOCKD）。若确认没有，删除该目录后重试。"
  trap 'rmdir "$LOCKD" 2>/dev/null' EXIT
fi

# 带重试与镜像回退的下载：dl <远端路径> <本地目标>
dl() {
  local path="$1" out="$2" try url
  for try in 1 2; do
    url="$RAW/$path"; [ "$try" = 2 ] && url="$MIRROR/$path"
    log "下载 $url (尝试 $try/2)"
    if curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 \
         $( [ "$try" = 1 ] || echo "--connect-timeout 20" ) "$url" -o "$out.tmp" 2>/dev/null \
       && [ -s "$out.tmp" ]; then
      mv "$out.tmp" "$out"; return 0
    fi
    rm -f "$out.tmp"
  done
  return 1
}

# ---------- 0) 非 Termux ----------
if ! is_termux; then
  log "非 Termux 环境：直接 npx 安装（无需兼容补丁）"
  command -v node >/dev/null 2>&1 || die "未检测到 Node.js —— 请先安装 Node.js >= 20: https://nodejs.org"
  npx -y @deepseek-ai/dsh --version </dev/null || die "npx 安装失败——检查网络后重试"
  log "完成！启动: npx -y @deepseek-ai/dsh web"
  exit 0
fi

# ---------- 1) 依赖 ----------
log "[1/6] 刷新软件源并安装依赖（约 1-3 分钟）..."
pkg update -y </dev/null >/dev/null 2>&1 || warn "pkg update 失败——若后续报 404，先单独执行: pkg update -y"
command -v node    >/dev/null 2>&1 || pkg install -y nodejs </dev/null || die "nodejs 安装失败——执行 pkg install -y nodejs 手动排查；报 404 则先跑 pkg update -y"
command -v clang   >/dev/null 2>&1 || pkg install -y clang </dev/null || warn "clang 缺失——node-pty 编译会失败，可稍后补装"
command -v make    >/dev/null 2>&1 || pkg install -y make </dev/null || true
command -v python3 >/dev/null 2>&1 || { pkg install -y python </dev/null || die "python3 是必需依赖且安装失败——执行 pkg install -y python 排查"; }
command -v ripgrep >/dev/null 2>&1 || pkg install -y ripgrep </dev/null || true

NODE_MAJOR=$(node -v 2>/dev/null | sed 's/^v//' | cut -d. -f1)
[ "${NODE_MAJOR:-0}" -ge 20 ] 2>/dev/null || die "Node.js 版本过低（$(node -v 2>/dev/null)），需要 >= 20。执行: pkg install -y nodejs 升级"
log "node $(node -v) / npm $(npm -v) / python3 $(python3 -V 2>&1 | cut -d' ' -f2)"

# ---------- 2) 安装 dsh ----------
log "[2/6] 安装 @deepseek-ai/dsh（全局；国内慢可先: npm config set registry https://registry.npmmirror.com）..."
if ! npm install -g --ignore-scripts @deepseek-ai/dsh </dev/null >"$NPM_LOG" 2>&1; then
  warn "npm 安装失败，日志尾部如下（完整日志: $NPM_LOG）:"
  tail -15 "$NPM_LOG"
  die "修复后重跑本脚本。常见原因：网络超时(换源命令见上)/存储不足(df -h 查看)"
fi
BINJS="$PREFIX/lib/node_modules/@deepseek-ai/dsh/lib/bin.js"
sed -i '1s|.*|#!'"$PREFIX"'/bin/node --expose-internals|' "$BINJS" 2>/dev/null \
  || die "bin.js 写入失败——$BINJS 不存在？"
"$DSH_BIN" --version >/dev/null 2>&1 || npx -y @deepseek-ai/dsh --version </dev/null >/dev/null 2>&1 || die "dsh 仍不可用——查看 $NPM_LOG"

# ---------- 3) 物化 profile bundles ----------
PP="$HOME/.dsh/profiles/node_modules/@deepseek-ai/dsh-permission-presets/lib/index.js"
if [ ! -f "$PP" ]; then
  log "[3/6] 首次启动以下载 profile bundles（每轮最多 7 分钟，共 3 轮；koffi 报错属预期勿中断）..."
  for i in 1 2 3; do
    log "  第 $i/3 轮..."
    timeout 420 "$DSH_BIN" --profile headless "bootstrap" </dev/null >/dev/null 2>&1
    [ -f "$PP" ] && break
    warn "  第 $i 轮未完成${i=3 && break}..."
  done
  [ -f "$PP" ] || die "bundles 下载失败——多为网络问题。挂代理或换网络后重跑本脚本（已完成步骤会自动跳过）"
fi

# ---------- 4) 兼容补丁（每次强制刷新到最新版再执行） ----------
log "[4/6] 应用 Termux 兼容补丁（9 组，幂等）..."
SUMS_OK=0
if dl "SHA256SUMS" "$FIX.sum"; then
  if dl "fix-termux.sh" "$FIX_TMP"; then
    (cd "$(dirname "$FIX_TMP")" && sha256sum -c "$(basename "$FIX").sum" >/dev/null 2>&1) \
      && SUMS_OK=1 && mv "$FIX_TMP" "$FIX" \
      || { warn "校验和不匹配！已丢弃下载（供应链防护生效）。回退用本地旧版（若有）。"; rm -f "$FIX.tmp"; }
  fi
fi
if [ "$SUMS_OK" != 1 ]; then
  if dl "fix-termux.sh" "$FIX_TMP"; then mv "$FIX_TMP" "$FIX"; SUMS_OK=1; fi
fi
if [ ! -f "$FIX" ]; then
  warn "在线获取补丁器失败，尝试使用本地旧版..."
  [ -f "$FIX" ] || die "本地也没有 fix-termux.sh——检查网络（raw.githubusercontent 可能需代理）后重试"
else
  [ "$SUMS_OK" = 1 ] || warn "本次使用的 fix-termux.sh 未通过校验和验证（旧版/无校验），功能不受影响"
fi
bash "$FIX" || die "补丁执行失败——按上方 [fail] 行指引处理（其余补丁已生效，可直接先用）"

# ---------- 5) 验证 ----------
log "[5/6] 验证启动..."
OUT=$(timeout 120 "$DSH_BIN" --profile headless "ping" </dev/null 2>&1 || true)
if echo "$OUT" | grep -qE "MISSING_CREDENTIAL|no API key"; then
  log "启动验证通过（只差 API key——下一步配置即可）"
elif echo "$OUT" | grep -qiE "Error:|failed to load"; then
  warn "启动仍有错误，输出尾部:"
  echo "$OUT" | tail -12
  warn "可重跑本脚本；持续失败请附此输出提 issue: github.com/240xu/dsh-termux-setup/issues"
else
  log "启动验证通过"
fi

# ---------- 6) 启动 Web UI ----------
WEB_URL=$(curl -s -m 3 http://127.0.0.1:3080/ -o /dev/null -w "%{http_code}" 2>/dev/null)
if [ "$WEB_URL" != "200" ]; then
  log "[6/6] 启动 Web UI ..."
  setsid nohup "$DSH_BIN" web > "$HOME/dsh-web-3080.log" 2>&1 < /dev/null &
  sleep 12
  curl -s -o /dev/null -m 5 http://127.0.0.1:3080/ && log "Web UI 已启动: http://127.0.0.1:3080" \
    || warn "12s 未就绪（首次可能较慢），稍后浏览器打开 http://127.0.0.1:3080；日志 ~/dsh-web-3080.log"
else
  log "Web UI 已在运行: http://127.0.0.1:3080"
fi

cat <<'EOF'

================ 安装完成 ================
① 浏览器打开:  http://127.0.0.1:3080
② 配置 key（推荐顺序）:
   a) Web UI -> Settings -> Models 界面里填（最安全）
   b) 或建文件存 key（避免粘贴进终端历史）:
        install -m 600 /dev/null ~/.dsh/env
        echo 'export DEEPSEEK_API_KEY=sk-你的key' >> ~/.dsh/env
        echo '[ -f ~/.dsh/env ] && . ~/.dsh/env' >> ~/.bashrc
③ 终端问答:  dsh --profile headless "你的问题"
④ 安全须知:  Web UI 只监听本机，但 Android 上同机其他
   App 理论上可达 127.0.0.1——勿把地址改成 0.0.0.0，
   不常用时在 Termux 里 pkill -f 'dsh web' 关闭。

更新:  bash <(curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/update.sh)
卸载:  npm rm -g @deepseek-ai/dsh && rm -rf ~/.dsh ~/dsh-web-3080.log
       （.bashrc 里 dsh() 包装块可手动删除）
==========================================
EOF

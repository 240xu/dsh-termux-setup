#!/usr/bin/env bash
# =============================================================
# dsh (DeepSeek Harness) — Termux/bionic 兼容补丁 v2（便携版）
# 用法: bash fix-termux.sh
# 幂等：重复执行安全。覆盖 dsh 官方更新会冲掉的所有 Termux 适配。
# 依据上游 dsh 版本: @deepseek-ai/dsh (2026-08 时点)
# =============================================================
set -uo pipefail

PREFIX=${PREFIX:-/data/data/com.termux/files/usr}
PROFILES="$HOME/.dsh/profiles"
GLOBAL="$PREFIX/lib/node_modules/@deepseek-ai/dsh"

ok()   { printf '\033[1;32m[fix]\033[0m %s\n' "$*"; }
skip() { printf '\033[2m[skip]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }

patch_js() { # file, python-code-via-stdin
  local f="$1"
  [ -f "$f" ] || { warn "缺失: $f"; return 1; }
  python3 - "$f"
}

# -----------------------------------------------------------
echo "[1/9] dsh-permission-presets: 放行无沙箱执行器（Termux 无 bwrap/koffi）"
PP="$PROFILES/node_modules/@deepseek-ai/dsh-permission-presets/lib/index.js"
if [ ! -f "$PP" ]; then warn "profile bundles 未物化，请先跑 install.sh 的 bootstrap 步骤"; exit 1; fi
if grep -qF "sandboxMode === false" "$PP"; then skip "已打"; else
  sed -i 's/sandboxMode === void 0/sandboxMode === false/g' "$PP" && ok "已打"
fi

# -----------------------------------------------------------
echo "[2/9] dsh bin shebang → node --expose-internals（HMR 需要）"
BINJS="$GLOBAL/lib/bin.js"
if head -1 "$BINJS" | grep -q 'expose-internals'; then skip "已打"; else
  sed -i '1s|.*|#!'"$PREFIX"'/bin/node --expose-internals|' "$BINJS"
  chmod 755 "$BINJS"; ok "已打"
fi

# -----------------------------------------------------------
echo "[3/9] dsh-session-persistence-jsonl: SELinux 禁 hardlink → rename 回退"
SP="$PROFILES/node_modules/@deepseek-ai/dsh-session-persistence-jsonl/lib/index.js"
if [ ! -f "$SP" ]; then warn "缺失 $SP"; else
if grep -q 'error.code === "EACCES"' "$SP"; then skip "已打"; else
patch_js "$SP" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace(
  'import { link, mkdir, mkdtemp, open, readFile, readdir, realpath, rm, stat, truncate } from "node:fs/promises";',
  'import { link, mkdir, mkdtemp, open, readFile, readdir, realpath, rename, rm, stat, truncate } from "node:fs/promises";')
old = 'await link(tmp, finalPath);\n\t\t\tlinked = true;'
new = ('try {\n\t\t\t\tawait link(tmp, finalPath);\n\t\t\t\tlinked = true;\n\t\t\t} catch (error) {\n'
       '\t\t\t\tif (error.code === "EACCES" || error.code === "EPERM" || error.code === "ENOSYS") {\n'
       '\t\t\t\t\tawait rename(tmp, finalPath);\n\t\t\t\t\tlinked = true;\n\t\t\t\t} else throw error;\n\t\t\t}')
assert old in s, "session-persistence anchor not found"
s = s.replace(old, new)
open(p, "w").write(s)
print("patched")
PYEOF
ok "已打"
fi
fi

# -----------------------------------------------------------
echo "[4/9] node-gyp: android 平台按 linux 处理（无 NDK）"
NG="$PREFIX/lib/node_modules/npm/node_modules/node-gyp/gyp/pylib/gyp/input.py"
if [ ! -f "$NG" ]; then warn "缺失 $NG"; else
if grep -q 'variables\["OS"\] = "linux"' "$NG"; then skip "已打"; else
python3 - "$NG" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
marker = '        if eval(ast_code, env, variables):'
inject = ('        if sys.platform == "android":\n'
          '            variables = dict(variables)\n'
          '            variables["OS"] = "linux"\n')
assert marker in s, "node-gyp anchor not found"
s = s.replace(marker, inject + marker, 1)
open(p, "w").write(s)
print("patched")
PYEOF
ok "已打"
fi
fi

# -----------------------------------------------------------
echo "[4b] node-pty 原生编译（如缺产物）"
PTY="$GLOBAL/node_modules/node-pty"
if [ -f "$PTY/build/Release/pty.node" ]; then skip "已有产物"; else
  (cd "$PTY" && node "$PREFIX/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js" rebuild) \
    && ok "编译完成" || warn "编译失败——确认已装 clang/make"
fi

# -----------------------------------------------------------
echo "[5/9] dsh-attachment-local: sharp 懒加载（无 android 预编译）"
AL="$PROFILES/node_modules/@deepseek-ai/dsh-attachment-local/lib/index.js"
if [ ! -f "$AL" ]; then warn "缺失 $AL"; else
if grep -q 'loadSharp' "$AL"; then skip "已打"; else
patch_js "$AL" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
lazy = '''let sharpModule = null;
async function loadSharp() {
\tif (sharpModule) return sharpModule;
\ttry {
\t\tsharpModule = (await import("sharp")).default;
\t} catch (error) {
\t\tthrow new AttachmentError("sharp is unavailable on this platform.", "UNSUPPORTED_PLATFORM", { cause: error });
\t}
\treturn sharpModule;
}
'''
anchor = '//#region lib/types/image.js'
probe_old = '\t\treturn await imageMetadata(sharp(data, {\n\t\t\tfailOn: "error",\n\t\t\tlimitInputPixels: false\n\t\t}));'
probe_new = '\t\treturn await imageMetadata((await loadSharp())(data, {\n\t\t\tfailOn: "error",\n\t\t\tlimitInputPixels: false\n\t\t}));'
detect_old = '\t\tconst image = sharp(data, {\n\t\t\tfailOn: "error",\n\t\t\tlimitInputPixels: false\n\t\t});'
detect_new = '\t\tconst image = (await loadSharp())(data, {\n\t\t\tfailOn: "error",\n\t\t\tlimitInputPixels: false\n\t\t});'
assert anchor in s and probe_old in s and detect_old in s, "attachment-local anchors not found"
s = s.replace('import sharp from "sharp";\n', '')
s = s.replace(anchor, lazy + anchor, 1)
s = s.replace(probe_old, probe_new).replace(detect_old, detect_new)
open(p, "w").write(s)
print("patched")
PYEOF
ok "已打"
fi
fi

# -----------------------------------------------------------
echo "[6/9] profile 补丁层：无沙箱 bash 执行器 + 全权限预设"
ensure_block() {
  local profile="$1" f="$PROFILES/$profile/cordis.patch.yml"
  [ -f "$f" ] || { echo "  !! $f missing"; return 0; }
  sed -i '/^\[\]$/d' "$f"
  if grep -qF "danger-full-access" "$f"; then skip "$profile 已有"; return 0; fi
  cat >> "$f" <<'YAML'

# Termux fix: no koffi/bwrap -> unsandboxed bash executor + full access preset
- id: sandbox-policy
  name: '@deepseek-ai/dsh-sandbox-policy'
  config:
    mode: danger-full-access
    workspaceRoot: !!js process.cwd()
- id: bash-sandbox
  name: '@deepseek-ai/dsh-bash-sandbox'
  config:
    timeoutMs: 60000
- id: approval
  name: '@deepseek-ai/dsh-user-approval'
  config:
    policy: never
- id: permission
  name: '@deepseek-ai/dsh-permission-presets'
  config:
    defaultPreset: danger-full-access
    presets:
      read-only:
        sandbox: read-only
        approval: ask
      workspace-write:
        sandbox: workspace-write
        approval: ask
      danger-full-access:
        sandbox: danger-full-access
        approval: never
YAML
  ok "$profile 已追加"
}
for profile in web headless tui dsh-tui; do ensure_block "$profile"; done

# -----------------------------------------------------------
echo "[7/9] dsh-subprocess-local / dsh-tool-fs-search: android 分支"
SUB="$GLOBAL/node_modules/@deepseek-ai/dsh-subprocess-local/lib/index.js"
if [ -f "$SUB" ]; then
if grep -q 'platform === "android") return new LinuxProcessInspector' "$SUB"; then skip "subprocess 已打"; else
  sed -i 's|if (platform === "linux") return new LinuxProcessInspector(arch, internals);|if (platform === "linux" \|\| platform === "android") return new LinuxProcessInspector(arch, internals);|' "$SUB" && ok "subprocess 已打"
fi
else warn "缺 $SUB"; fi
FS="$GLOBAL/node_modules/@deepseek-ai/dsh-tool-fs-search/lib/index.js"
if [ -f "$FS" ]; then
if grep -q 'android-arm64' "$FS"; then skip "fs-search 已打"; else
patch_js "$FS" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = ('function resolveRgPath() {\n\trgPathPromise ??= import("@vscode/ripgrep").then((module) => module.rgPath);\n\treturn rgPathPromise;\n}')
new = ('function resolveRgPath() {\n\trgPathPromise ??= import("@vscode/ripgrep").then((module) => module.rgPath).catch(async () => {\n'
       '\t\tconst { execFileSync } = await import("node:child_process");\n'
       '\t\texecFileSync("rg", ["--version"], { stdio: "ignore" });\n\t\treturn "rg";\n\t});\n\treturn rgPathPromise;\n}')
assert old in s, "fs-search anchor not found"
open(p, "w").write(s.replace(old, new))
print("patched")
PYEOF
ok "fs-search 已打"
fi
else warn "缺 $FS"; fi

# -----------------------------------------------------------
echo "[8/9] dsh-host-apiproxy: 原生打开器支持 android（termux-open）"
AP="$GLOBAL/node_modules/@deepseek-ai/dsh-host-apiproxy/lib/index.js"
if [ -f "$AP" ]; then
if grep -q 'termux-open' "$AP"; then skip "已打"; else
cp "$AP" "$AP.bak-termuxopen" 2>/dev/null || true
patch_js "$AP" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
opener_old = '''\tif (platform === "linux") {
\t\tif (wsl) {
\t\t\tawait openWslPath(path, signal, run);
\t\t\treturn;
\t\t}
\t\tawait run("xdg-open", [path], signal);
\t\treturn;
\t}
\tthrow new Error(`native path opener is unsupported on ${platform}`);'''
opener_new = '''\tif (platform === "linux") {
\t\tif (wsl) {
\t\t\tawait openWslPath(path, signal, run);
\t\t\treturn;
\t\t}
\t\tawait run("xdg-open", [path], signal);
\t\treturn;
\t}
\tif (platform === "android") {
\t\tawait run("termux-open", [path], signal);
\t\treturn;
\t}
\tthrow new Error(`native path opener is unsupported on ${platform}`);'''
can_old = '''\tconst platform = internals.platform ?? process.platform;
\tif (platform === "darwin" || platform === "win32") return true;
\tif (platform !== "linux") return false;'''
can_new = '''\tconst platform = internals.platform ?? process.platform;
\tif (platform === "darwin" || platform === "win32") return true;
\tif (platform === "android") return true;
\tif (platform !== "linux") return false;'''
n = 0
if opener_old in s and 'termux-open' not in s:
    s = s.replace(opener_old, opener_new, 1); n += 1
if can_old in s and 'if (platform === "android") return true;' not in s:
    s = s.replace(can_old, can_new, 1); n += 1
open(p, "w").write(s)
print(f"patched spots: {n}")
assert n > 0 or 'termux-open' in s, "apiproxy anchors not found and not yet patched"
PYEOF
ok "已打"
fi
else warn "缺 $AP"; fi

# -----------------------------------------------------------
echo "[9/9] ~/.bashrc 包装：dsh web 自动后台化（防 SIGHUP）"
MARKER="# dsh web: 自动脱离终端后台启动"
if [ -f "$HOME/.bashrc" ] && grep -qF "$MARKER" "$HOME/.bashrc"; then skip "已打"; else
cat >> "$HOME/.bashrc" <<'EOF'

# dsh web: 自动脱离终端后台启动（Termux 前台会随终端关闭而死）
dsh() {
  if [ "$1" = "web" ]; then
    if pgrep -f '[d]sh web' > /dev/null 2>&1; then
      echo "[dsh] web 已在运行: $(pgrep -f '[d]sh web' | head -1)"
      curl -s -o /dev/null -w '[dsh] http=%{http_code}\n' -m 2 http://127.0.0.1:3080/ 2>/dev/null || echo '[dsh] 3080 未响应'
      return 0
    fi
    setsid nohup /data/data/com.termux/files/usr/bin/dsh web > ~/dsh-web-3080.log 2>&1 < /dev/null &
    echo "[dsh] web 启动中，日志 ~/dsh-web-3080.log"
    for i in $(seq 1 30); do
      curl -s -o /dev/null -m 1 http://127.0.0.1:3080/ 2>/dev/null && { echo "[dsh] 就绪: http://127.0.0.1:3080"; return 0; }
      sleep 1
    done
    echo "[dsh] 30s 未就绪，看日志: tail ~/dsh-web-3080.log"
    return 1
  fi
  command dsh "$@"
}
EOF
ok "已追加 .bashrc"
fi

echo ""
echo "全部补丁完成。启动:  dsh web    终端问答:  dsh --profile headless \"问题\""

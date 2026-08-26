# dsh-dist v2.1 第二轮安全复审报告（differential-review）

- 审查对象: `/usr/tmp/opencode/dsh-dist-v2/{install.sh,fix-termux.sh,update.sh,README.md,SHA256SUMS}`
- 基线: 第一轮 7.5 分（NEEDS-FIX），三条核心建议
- 方法: 全量精读 + 状态机路径模拟（已实证）+ 凭据模式扫描 + git 历史核对（0c1b62d）
- 结论: **NEEDS-FIX（7.4/10）** —— 建议①落地存在致命实现缺陷，防护实际不生效

---

## 一、三条核心建议核对表

### ① 原子写 + SHA256SUMS 校验链路 — ❌ 部分落地，链路断裂（HIGH×2）

| 检查项 | 结果 |
|---|---|
| 原子写（tmp + 同目录 mv） | ✅ `dl()` 写 `$out.tmp` 成功后 mv（install.sh:44-45）；update.sh 同 |
| SHA256SUMS 文件存在且与仓库内 fix-termux.sh 一致 | ✅ 本地实测 `9968ddde…cb` OK |
| 校验目标正确性 | ❌ **校验错文件**。install.sh:104 `(cd ~/.dsh && sha256sum -c fix-termux.sh.sum)` 校验的是磁盘上**旧的** `fix-termux.sh`；新下载内容在 `fix-termux.sh.tmp`，从未被哈希。首次安装时旧文件不存在 → 必然 `FAILED open or read`（已模拟实证 rc=1）→ 走无验证回退路径 |
| 失败阻断性 | ❌ **校验失败后穿透安装**。install.sh:109-111：mismatch/失败 → SUMS_OK 保持 0 → 重新下载同一文件 → 未校验直接 mv 安装且置 `SUMS_OK=1` → 连 install.sh:116 的"未通过校验"警告也被跳过。攻击者只需连续投毒两次响应即完全绕过；"供应链防护生效"提示语与实际行为相反 |
| SUMS_OK 语义 | ❌ 实际含义是"拿到了文件"而非"新字节通过校验"，状态机顺序错误 |

**净效果：新鲜下载字节的校验在任何路径上都不会发生。** 防护是装饰性的。

### ② patch_js 失败可见化 — ✅ 正确落地

- python heredoc 内 `assert anchor in s` 锚点守卫（fix-termux.sh:62/82/122/194/245），断言失败 → python 非零退出 → `run_patch` 返回码透传 → `bad()` 记 FAIL → 结尾 exit 1 并列出 [fail] 行（:284-289）✓
- install.sh:118 `bash "$FIX" || die "补丁执行失败——按上方 [fail] 行指引处理"` 上层可见 ✓
- README.md:53 明确承诺"非零退出并列出 [fail] 行（不会静默假成功）"，与实现一致 ✓
- 残留：sed 类补丁（[1][2][7a]）只检查"已打"标记，锚点漂移时 sed 零替换仍报 ok——静默 no-op 可能仍在（LOW）

### ③ README 安全须知覆盖度 — ✅ 全面落地

| 要求项 | 位置 | 判定 |
|---|---|---|
| loopback 跨 App 可达 | README:57「Android 上同机其他 App 可以访问本机端口——'仅监听本机'≠'仅你能访问'」+ install.sh:156-158 横幅重复 | ✅ 表述准确醒目 |
| 0.0.0.0 禁止 | README:58 + 横幅④ | ✅ |
| 关闭命令 | README:60 / 横幅④ `pkill -f 'dsh web'`（[d]sh 自匹配规避在 :262 另有体现） | ✅ |
| key 存储推荐顺序 | Web UI Settings 优先（README:21/61、横幅②a）→ `.dsh/env` 600 权限文件次之 → 避免终端历史 | ✅ 与上轮建议一致 |
| 加分项 | danger-full-access 免审批披露（README:59）、卸载含锁文件清理（README:67） | ✅ |

### 附带核对（上轮其他建议）
- flock/mkdir 双模防并发锁（install.sh:24-34）✅（但 update.sh 不取锁，见残余风险）
- stdin 隔离 `</dev/null`（install/update 各交互点）✅
- node>=20 版本门禁（install.sh:70-71）、npm 日志落盘 tail 展示（:76-79）✅

---

## 二、新增面审查

### A. jsdelivr 镜像回退的信任边界变化 — ⚠️ 扩面未加固
- 新增第二信任根：GitHub(raw) + Fastly/jsdelivr CDN。CDN 缓存投毒或 jsdelivr 被攻破即可投递恶意 fix-termux.sh。
- 有意义的组合仅一种：**SUMS 取自 RAW + 脚本取自 MIRROR**（跨源钉扎）。但 dl() 的 try 序列允许 MIRROR+MIRROR 同源组合（try2 同时取两者），此时零防御。
- `@main` 可变分支 + CDN 缓存 TTL → RAW 已更新而 MIRROR 仍旧版的良性失配噪音，而当前状态机会把这类失配导入"无验证安装"路径（见①），噪音反而成为常态化的绕过通道。
- update.sh 的 refresh() 对 MIRROR 无任何校验即安装最新版（先于 install.sh 执行）。

### B. SHA256SUMS 威胁模型诚实评估
同源（同仓库）SHA256SUMS **能防**：
1. 传输截断/部分损坏（curl `-f` + `[ -s ]` 只挡空/失败，不挡部分字节损坏）；
2. 当 SUMS 与脚本来源分离时的镜像分歧（RAW sums vs MIRROR artifact 的单侧投毒）。

**不能防**：
1. 仓库/账号被盗（攻击者同时更新 artifact 与 sums——本套件的主威胁模型恰是自建仓库）；
2. `curl | bash` 引导器本身（install.sh 自身无校验、无 pin，README 提供手动 pin commit 的选项属用户主动行为）；
3. TLS 层之上的 CA 失陷场景（理论）。

结合①的实现缺陷：**目前它连"能防"的两项都没有真正兑现**——新鲜字节从未被校验。

### C. update.sh PIPESTATUS 用法 — ✅ 正确
- `${PIPESTATUS[1]}` 索引正确（bash=[1]，0-indexed）；紧邻管道的下一行读取未被中间命令冲掉；`set -u` 下用 `:-0` 兜底 ✓。
- `</dev/null` 给 curl、脚本经管道喂 bash，stdin 分离干净 ✓。
- RC 非 bash 0 时如实上报并透传退出码 ✓。
- 小瑕疵：refresh() 无校验、无锁（见风险 R4/R5）；`-o /dev/stdout` 可简化为 `-o -`（非安全问题）。

### D. 其他新发现
- install.sh:94 `${i=3 && break}` 是参数展开误用——把字符串 `"3 && break"` 赋给 i 并打印，break 从不生效（循环恒跑满 3 轮）。功能无害（最终 `[ -f "$PP" ] || die` 把关），纯逻辑瑕疵（LOW）。
- `sha256sum -c` 输出整体丢弃（>/dev/null 2>&1），失配时无诊断细节（LOW）。
- PREFIX 直接插入 sed 程序（install.sh:82 / fix-termux.sh:41）：PREFIX 含 `|` 时可注入 sed 表达式——仅限用户自设环境变量自伤（INFO）。
- 安装完成自动 setsid 启动全权限 agent 服务（install.sh:137），扩大暴露窗口；已有文档化缓解（pkill 指引）（MED，已在 README 披露）。

---

## 三、凭据扫描

`grep -nEi 'sk-[A-Za-z0-9]{8,}|api[_-]?key\s*=\s*["'"'"'][^"'"'"']{8,}|Bearer …|password…|token…|ghp_|AKIA|xox[baprs]-'` 五文件全文 → **零命中**。唯一 `sk-` 为 install.sh:153 用户指引占位符 `sk-你的key`（模板非凭据）。无日志泄密路径。✅

---

## 四、残余风险列表

| # | 等级 | 风险 |
|---|---|---|
| R1 | HIGH | 校验错文件：`sha256sum -c` 检查磁盘旧版而非新下载 `.tmp`，任何路径都未校验新鲜字节（已模拟实证） |
| R2 | HIGH | 失配/失败穿透为无验证安装且 `SUMS_OK=1` 抹平警告；"供应链防护生效"提示与行为相反 |
| R3 | MED | SHA256SUMS 被屏蔽/404 时静默走无验证路径（同样被 SUMS_OK=1 掩盖） |
| R4 | MED | update.sh refresh() 无校验直装最新 fix-termux.sh，绕开整套校验设计 |
| R5 | MED | update.sh 不取锁，可与进行中的安装并发写同一目标 |
| R6 | MED | jsdelivr 引入第二信任根；MIRROR+MIRROR 组合零防御；@main 可变 + CDN 缓存制造失配噪音并导入绕过通道 |
| R7 | MED(已披露) | 全 profile（含 headless 单发问答）danger-full-access + approval never = 以 Termux 身份免审批任意命令执行 |
| R8 | LOW | sed 类补丁锚点漂移时零替换仍报 ok（静默 no-op） |
| R9 | LOW | 校验失败细节被吞（>/dev/null 2>&1），无可诊断性 |
| R10 | LOW | install.sh:94 `${i=3 && break}` 死代码，重试轮数控制失效（无害） |
| INFO | — | PREFIX 进 sed 程序的自伤型注入面；装完自动拉起全权限 web 服务 |

## 五、修复清单（最小改动）

1. 校验新字节：`awk '{print $1"  fix-termux.sh.tmp"}' "$FIX.sum" > "$FIX.sum.tmp" && (cd dir && sha256sum -c fix-termux.sh.sum.tmp)` 或直接 `echo "$(cut -d' ' -f1 "$FIX.sum")  $FIX_TMP" | sha256sum -c -`。
2. mismatch → `die`（或"重试一次且必须过验"），删除 109-111 的无验证回退；`SUMS_OK` 仅在新鲜字节通过时置 1。
3. 无法取得 SUMS 时显式大字警告并要求 `--insecure-skip-verify` 类显式确认（或直接拒绝）。
4. update.sh 删除 refresh()（交给 install.sh 的受控下载），并接入同一把 flock。
5. MIRROR 改用不可变形式 `@<commit>` 与 RAW pin 对齐。

## 六、评分

| 维度 | 得分 | 说明 |
|---|---|---|
| supply-chain | **4.5** | 原子写/SUMS 文件/pin 文档到位，但核心校验链路双重断裂（R1+R2），运行时防护≈0；update.sh 又整体绕开 |
| injection-safety | **8.5** | 引号化 heredoc、assert 锚点、pgrep 自匹配规避、stdin 隔离俱佳；残留 sed no-op 与 PREFIX 边角 |
| credential-hygiene | **9.5** | 零硬编码、占位符规范、key 指引顺序符合建议、600 权限文件法 |
| blast-radius | **7.0** | 全 profile 免审批全权限 + 自动拉起服务，暴露面大但已诚实披露且有关闭/卸载路径；Android 应用沙箱封顶损失 |

**平均分：7.4 / 10 → NEEDS-FIX（阈值 ≥8.5）**

> 一句话结论：②③高质量落地，但作为本轮头号修复项的①因"校验旧文件 + 失配穿透安装"两个缺陷使整条供应链防线形同虚设——修掉 R1-R5 后预计可达 9.0+ PASS。

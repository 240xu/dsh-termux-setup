# dsh Termux 一键安装 v2.1

[DeepSeek Harness (dsh)](https://www.npmjs.com/package/@deepseek-ai/dsh) 在 Android/Termux 上的免折腾安装器：自动装依赖、装 CLI、物化 profile、打好全部 Termux 兼容补丁（沙箱、node-pty 编译、SELinux、sharp、ripgrep、termux-open 等）。

## 要求

- **arm64** 手机/设备（x86 未验证）
- **F-Droid 版 Termux**（Play 商店版已停止维护，会有签名与依赖问题）
- 可用的网络（GitHub raw 与 npm；国内建议挂代理或使用脚本内置的 jsdelivr 镜像回退）
- 存储约 1GB，编译 node-pty 时保持前台勿锁屏

## 安装（Termux 内执行）

```bash
pkg update -y && pkg install -y curl
curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/install.sh | bash
```

GitHub 直连失败？用 jsdelivr 镜像入口：

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/240xu/dsh-termux-setup@main/install.sh | bash
```

> 国内直连 GitHub 失败时，脚本会自动尝试 jsdelivr 镜像重试一次。

完成后浏览器打开 `http://127.0.0.1:3080`，在 Settings → Models 填入你的 API key 即可（推荐在界面里填，避免 key 进入终端历史）。

## 更新

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/update.sh)
```

拉取最新安装器并执行（补丁器由安装器内部校验刷新）；已完成步骤自动跳过。

## 追求稳定？固定版本安装

把命令里的 `main` 换成具体 commit SHA（仓库 Commits 页可查），例如：

```bash
curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/<SHA>/install.sh | bash
```

## 包含的兼容补丁（幂等，升级后重跑即可恢复）

| # | 补丁 | 解决 |
|---|------|------|
| 1 | permission-presets sandboxMode | Termux 无 bwrap/koffi，放行无沙箱 bash 执行器 |
| 2 | bin.js shebang + --expose-internals | Termux 无 /usr/bin/env；HMR 服务必需 |
| 3 | session-persistence rename 回退 | Android SELinux 禁 hardlink |
| 4 | node-gyp OS=linux + node-pty 编译 | python 报 android 但无 NDK |
| 5 | attachment-local sharp 懒加载 | sharp 无 android-arm64 预编译 |
| 6 | profile 层注入 danger-full-access | 会话免审批全权限 |
| 7 | subprocess-local android 分支 + fs-search 系统 rg | 进程检查与 ripgrep 回退 |
| 8 | host-apiproxy termux-open | 「打开配置文件」按钮在 Android 可用 |
| 9 | .bashrc dsh() 包装 | `dsh web` 自动后台化，关终端不死 |

任一补丁因上游版本变化失配时，脚本结尾会**非零退出并列出 [fail] 行**（不静默假成功）。唯一例外：[8] 打开器补丁失败仅降级为警告——它只影响「打开配置文件」按钮。

## 安全须知（重要）

- Web UI 监听 `127.0.0.1:3080`。**Android 上同机其他 App 可以访问本机端口**——"仅监听本机"≠"仅你能访问"。因此：
  - 不要把监听地址改成 `0.0.0.0`
  - 补丁默认给 agent 配了**免审批全权限**（能以你的 Termux 身份执行任意命令），只装可信插件
  - 不常用时关闭：`pkill -f 'dsh web'`
- API key 建议填在 Web UI 的 Settings 里；若用环境变量方式，按安装完成横幅给的 `.dsh/env` 文件法（600 权限），避免直接粘贴进终端历史

## 供应链说明（诚实版）

补丁器 `fix-termux.sh` 通过 SHA256SUMS 校验后才执行（防传输损坏/截断（单侧镜像一致投毒不在防御范围内——见下方信任边界））。但需如实告知信任边界：
- **不防仓库本身被盗**——curl|bash 模式的固有风险；追求稳定请用固定 commit SHA 的 raw 地址（见上节）
- **jsdelivr 是第二信任根**：其缓存滞后是**版本级**的——失配会中止（安全优先）；但若 SUMS+脚本是同一份陈旧快照，会静默装上旧版补丁器（无害但可能对刚装的新版 dsh 锚点失配）
- **update 路径不在固定 SHA 保护内**：update.sh 恒拉 @main；要钉版请手动用固定 SHA 的 install.sh 地址
- npm 包来自官方源且全程 `--ignore-scripts`

## 卸载

```bash
npm rm -g @deepseek-ai/dsh
rm -rf ~/.dsh ~/dsh-web-3080.log ~/.dsh/.setup.lock*
```

`.bashrc` 里的 `dsh()` 包装块可手动删除（有注释标记）。node-gyp 的 OS=linux 注入随 npm 升级自然消失，无需处理。

## 使用

- 终端问答：`dsh --profile headless "你的问题"`
- API key 申请：platform.deepseek.com （或你所用聚合平台的 key）
- Web UI 常用入口都在左侧栏；插件可在 插件市场/Settings 安装

## 已知限制

- 沙箱类功能（koffi FFI）Android 不可用，一律无沙箱模式（见安全须知）
- 图片上传（sharp）不可用
- 上游 run_code 规范要求 `description` 参数：个别模型偶发漏发会导致该次调用失败——重试即可，属模型行为非缺陷

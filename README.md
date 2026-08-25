# dsh Termux 一键安装

[DeepSeek Harness (dsh)](https://github.com/DeepSeek-AI) 在 Android/Termux 上的免折腾安装器：自动装依赖、装 CLI、物化 profile、并打好全部 Termux 兼容补丁（沙箱、node-pty、SELinux、sharp、ripgrep、termux-open 等）。

## 安装（Termux 内执行）

先从 [F-Droid](https://f-droid.org/packages/com.termux/) 装 Termux（不要用 Play 商店旧版），然后：

```bash
pkg update -y && pkg install -y curl
curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/install.sh | bash
```

完成后浏览器打开 `http://127.0.0.1:3080`，在 Settings → Models 填入你的 API key 即可。

## 更新

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/240xu/dsh-termux-setup/main/update.sh)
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

## 已知限制

- 沙箱类功能（koffi FFI）在 Android 上不可用，一律走无沙箱模式
- 图片上传（sharp）不可用
- `run_code` 的 `description` 参数为上游必填设计：个别模型在超长会话下可能偶发漏发导致该次调用失败，重试或换稳定模型即可

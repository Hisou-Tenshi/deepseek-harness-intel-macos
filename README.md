# DeepSeek Harness — Intel macOS 构建仓库

[![Build Intel macOS DMG](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/workflows/build-macos-x64.yml/badge.svg)](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/workflows/build-macos-x64.yml)
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Hisou-Tenshi/deepseek-harness-intel-macos?include_prereleases)](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases)

在 **Intel（x86_64）Mac** 上从官方源码构建 DeepSeek Harness 桌面 App（含完整原生运行时与官方已公证的 Computer Use helper）的完整方法、避坑记录，以及可直接复用的 GitHub Actions 打包流水线。工作流当前默认构建 **`0.4.1-alpha.2`**（上游 tag `dsh-v0.4.1-alpha.2`，默认发布标签 `dsh-v0.4.1-alpha.2-intel-r1`）；此前已发布的 `0.4.1-alpha.1` 见 [`dsh-v0.4.1-alpha.1-intel-r1`](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases/tag/dsh-v0.4.1-alpha.1-intel-r1)、`0.3.0-rc.5` 见 [`dsh-v0.3.0-rc.5-intel-r1`](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases/tag/dsh-v0.3.0-rc.5-intel-r1)。流水线已参数化，可传入任意上游版本。

> 非官方社区构建，与 DeepSeek 无关。上游 `deepseek-ai/deepseek-harness` 为 MIT 许可；本仓库的脚本、文档与工作流为 AGPL-3.0，详见 [`NOTICE`](NOTICE) 与 [`LICENSE`](LICENSE)。

---

## 为什么需要这个仓库

2026-12-14 发布的 DeepSeek Harness `0.3.0-rc.2` 带来了新的 Computer Use 能力，但官方**没有提供 Intel Mac 的桌面安装包**：

| 渠道 | 情况 |
|---|---|
| 官网下载 | 只有 `dsh-latest-macos-arm64.dmg` 与 Windows exe |
| GitHub Release `dsh-v0.3.0-rc.2` | `assets: []`，无任何二进制 |
| 官方桌面更新源 `mac-x64` | 停在 `0.2.1-rc.4`（2026-10-27） |
| 官方桌面更新源 `mac-arm64` | 已是 `0.3.0-rc.2` |
| npm `@deepseek-ai/dsh@0.3.0-rc.2` + `@deepseek-ai/dsh-cua-macos@0.3.0-rc.2` | 平台无关 CLI，且 `cua-macos` 内置 `darwin-x64` / `darwin-arm64` 两套**已 Developer ID 签名并公证**的 helper |

本仓库把「从 tag `dsh-v0.3.0-rc.2` 源码自行构建 x64 桌面 App，并把官方公证 helper 正确打入 App」的全过程沉淀为脚本与 GitHub Actions：在 GitHub 托管的 Intel runner（`macos-15-intel`）上构建完整 DMG 并发布到 Releases。

---

## 下载与安装

前往 [Releases](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases) 下载。

> `0.4.1-alpha.2` 已由 [Actions run 53239456643](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/runs/53239456643) 在 `macos-15-intel` 上构建并发布为 [`dsh-v0.4.1-alpha.2-intel-r1`](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases/tag/dsh-v0.4.1-alpha.2-intel-r1)（22 分 07 秒，DMG SHA-256 `83794a93…15d14ef5`，`verify-dmg.sh` 全通过）。上一版 `0.4.1-alpha.1` 由 [Actions run 52730273911](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/runs/52730273911) 发布为 [`dsh-v0.4.1-alpha.1-intel-r1`](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases/tag/dsh-v0.4.1-alpha.1-intel-r1)（27 分 52 秒，DMG SHA-256 `4ebd1e5b…c12f271`）；更早的 `0.3.0-rc.5` 见 [`dsh-v0.3.0-rc.5-intel-r1`](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/releases/tag/dsh-v0.3.0-rc.5-intel-r1)。下表以最新 `0.4.1-alpha.2` 为例：

| 文件 | 说明 |
|---|---|
| `deepseek-harness-0.4.1-alpha.2-mac-x64-unsigned.dmg` | 安装镜像：打开后把 **DeepSeek Harness.app** 拖入 `/Applications` |
| `DeepSeek-Harness-0.4.1-alpha.2-mac-x64-unsigned-app.zip` | App 压缩包（直接替换已有 App 时使用） |
| `SHA256SUMS.txt` | SHA-256 校验和 |

安装（未签名/未公证的 App 首次打开会被 Gatekeeper 拦截）：

```sh
# 可选：校验下载文件
shasum -a 256 -c SHA256SUMS.txt

# 拷贝到 /Applications 后移除隔离属性（或右键 → 打开 / 在“隐私与安全性”中放行）
xattr -dr com.apple.quarantine "/Applications/DeepSeek Harness.app"
open "/Applications/DeepSeek Harness.app"
```

**产物包含的原生能力**（`0.4.1-alpha.2` 完整运行时）：

- `x86_64` Electron 44.11.5 桌面外壳，版本 `0.4.1-alpha.2`，bundle id `com.deepseek.harness`
- 完整 dsh 运行时：Node 24.22.3、Python 运行时、pnpm 11.28.5、Office/LibreOffice 引擎（`@deepseek-ai/libreoffice-kit` 0.2.5、`libreoffice-kit-darwin-x64` 0.2.4）、`sherpa-onnx-darwin-x64`、`@vscode/ripgrep-darwin-x64`、`node-pty`、`dsh` CLI（`Contents/Resources/runtime/cli/bin/dsh`，版本 `0.4.1-alpha.2`）
- Computer Use 相关包均已更新到 `0.4.1-alpha.2`：`@deepseek-ai/dsh-cua`、`dsh-cua-macos`、`dsh-cua-mcp`、`dsh-cua-animations`、`dsh-desktop-host`；另有 Swift 构建的 x64 动画器 `dsh-cua-animator`
- 官方公证的 `DSH Computer Use.app` x64 helper，位于
  `Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin/darwin-x64/<bundle>/`，
  保持 Developer ID 签名与 Apple 公证（Team `NAN929V4UM`，`spctl accepted / Notarized Developer ID`）；`cua-helper.json`（`app.asar` 内）记录 `version=0.4.1-alpha.2`、`sourceDigest=216c284a…1e481`、x64 bundle `34c41b86…98929`，与 `current.json` 一致
- `desktop-runtime.json` 完整性清单包含 helper 条目，启动时完整性校验通过（`0.4.1-alpha.1` 起该描述符打进 `app.asar` 的 `/dsh/desktop-runtime.json`；`0.4.1-alpha.2` 为 22,624 文件 / 396 共享包 / 官方 x64 单架构 helper 10 条；若用本机自编译 helper 则为 9 条，且 helper 为 ad-hoc 签名、无 `cua-helper.json`）
- 未签名构建**没有** `app-update.yml`，不会联系官方更新源

> `0.4.1-alpha.1` 起的变化：上游桌面运行时策略只保留目标架构（`darwin-x64`）的 Computer Use helper，不再在 App 内保留 `darwin-arm64`；`scripts/verify-dmg.sh` 已同步只强制检查 `darwin-x64` receipt，并兼容 unpacked 与 `app.asar` 内两种描述符位置。`0.4.1-alpha.2` 进一步扩展了该脚本，强制校验 helper 的 `spctl` 公证、`cua-helper.json` 版本/团队/摘要对应关系、CUA 相关包版本及 unpacked 额外原生包的存在。

**签名说明**：App 本体为 **ad-hoc 签名 + hardened runtime、未公证**（构建机无 Developer ID 证书），`spctl` 会拒绝它；本机构建/安装可直接运行，跨机需要移除 quarantine 属性。内置 `DSH Computer Use.app` 的 `spctl` 为 `accepted (Notarized Developer ID)`。

> 已验证：`dsh-v0.3.0-rc.5-intel-r1` 的 DMG 已在一台 Intel Mac 上重新下载，SHA-256 与 `SHA256SUMS.txt` 一致（`fa32fa16…462d`），`scripts/verify-dmg.sh` 全部通过（版本 `0.3.0-rc.5`、`x86_64`、App 与公证 helper 签名、内置 CLI `0.3.0-rc.5`）。较早的 `dsh-v0.3.0-rc.2-intel-r1` 同样通过校验（SHA-256 `6c7c90a7…8719`）。

---

## 仓库结构

```text
.
├── .github/workflows/build-macos-x64.yml   # GitHub Actions：构建 x64 DMG 并发布 Release
├── docs/
│   ├── BUILD.md                            # 构建方法（本地分步 / 一键脚本 / 增量重跑）
│   ├── PITFALLS.md                         # 避坑清单（实测踩坑与解法）
│   ├── CI.md                               # Actions 用法、参数、升级适配、故障排查
│   └── RELEASE_NOTES.md                    # Release 说明模板
├── scripts/
│   ├── fetch-cua-helper.sh                 # 从官方 npm 包拉取公证 helper 并调用上游 stage.ts
│   ├── patch-for-unsigned-pack.sh          # 让 pnpm pack 保留 helper（并试打包验证）
│   ├── verify-dmg.sh                       # 挂载 DMG 校验版本/架构/签名/helper/CLI
│   └── build-local.sh                      # 本地一键复现 CI 流程
├── LICENSE                                 # AGPL-3.0
├── NOTICE                                  # 第三方许可说明
└── README.md
```

---

## 构建方法

### 方式 A：GitHub Actions（推荐）

1. Fork 或使用本仓库；
2. **Actions → Build Intel macOS DMG → Run workflow**；
3. 填写 `dsh_tag`、`version`、`cua_version`（默认均为 `0.4.1-alpha.2`）以及 `release_tag`（默认 `dsh-v0.4.1-alpha.2-intel-r1`，留空则只构建并上传 artifact，不发 Release）；
4. 等待约 35–40 分钟（4 vCPU Intel runner 实测），完成后在 **Releases** 与本次 run 的 **Artifacts** 中获取 DMG / zip / `SHA256SUMS.txt`。

推送 `v*` 标签也会自动触发并发布 pre-release（使用 workflow `env` 默认版本）。细节见 [`docs/CI.md`](docs/CI.md)。

### 方式 B：本地构建

前置：Intel Mac、Xcode Command Line Tools（Swift 6）、Node `24.24.0`、pnpm `11.28.5`、≥12 GB 磁盘。

```sh
git clone https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos.git
cd deepseek-harness-intel-macos
scripts/build-local.sh
# 产物在 .work/dist/：dmg、app zip、SHA256SUMS.txt
```

脚本与 CI 执行的步骤完全一致（详见 [`docs/BUILD.md`](docs/BUILD.md)）：

1. `git clone --depth 1 --branch dsh-v0.4.1-alpha.2` 官方源码（可用 `DSH_TAG` 覆盖）；
2. `pnpm install --frozen-lockfile`；
3. `scripts/fetch-cua-helper.sh`：下载官方 `@deepseek-ai/dsh-cua-macos@0.4.1-alpha.2` tgz（默认从源码包读取版本），调用上游 `scripts/cua-helper/stage.ts --from <artifact>` 校验摘要并 staging helper；
4. `scripts/patch-for-unsigned-pack.sh`：移走 `native/.gitignore`、新增空 `.npmignore`，使 `pnpm pack` 带上 `native/bin` 与 `cua-helper.json`，并试打包验证；
5. `pnpm run package:desktop:mac:x64:unsigned`：上游完整打包流程（build gates → pack → prepare:runtime → prepare:packages → prepare:dsh → electron-builder 生成 App + DMG → 运行时冒烟）；
6. `scripts/verify-dmg.sh`：挂载 DMG 校验版本、架构、签名、helper 与内置 CLI。

---

## 避坑精选

完整清单见 [`docs/PITFALLS.md`](docs/PITFALLS.md)，最关键的几条：

1. **helper 不会自动进包**：源码检出中 `cua-macos/native/bin` 被 `native/.gitignore`（`bin/`）忽略、`cua-helper.json` 被根 `.gitignore` 忽略；`prepare:dsh` 照常成功但 App 里没有 helper。必须先用上游 `stage.ts` 从官方 npm 包 staging，并调整 ignore 规则让 `pnpm pack` 带上（0.3.0-rc.2 的 tgz 从 152 项变 173 项；0.4.1-alpha.1 / 0.4.1-alpha.2 均为 174 项，其中 `native/bin` 20 项 + `cua-helper.json` 1 项）。
2. **不要在打包后手工往 `.app` 里塞 helper**：`desktop-runtime.json` 是 22,000+ 文件的完整性清单，启动时会逐项比对，多文件即 `integrity verification failed`；必须走「staging → 重打 tgz → `prepare:packages` → `prepare:dsh` → `electron-builder`」。
3. **`pack-local-packages.ts` 会清空 `packed/dsh` 且不含 desktop-host**：单独重打后要补 `pnpm --dir apps/desktop-host pack --pack-destination .../packed/dsh`，否则 `prepare:packages` 报 `packed inputs omit @deepseek-ai/dsh-desktop-host`；且 `prepare:packages` 本身不会重新打包，只复制已有 tgz。
4. **pnpm 不识别 `npm_config_registry`**：要用 `--registry=` 或 `pnpm_config_registry`；官方源极慢时用镜像并核对 sha512。
5. **嵌套 `sandbox-exec` 会杀死 Swift 构建**：在 seatbelt 沙箱里跑 `prepare:dsh` 会报 `sandbox_apply: Operation not permitted`；带 Node fs shim 的环境还会让 pnpm 极慢并最终 broker 记录耗尽。需在真实终端/CI 中执行，并 `unset NODE_OPTIONS BASH_ENV PYTHONPATH`。
6. **DMG 阶段下载 `dmgbuild-bundle` 可能中断**：此时 `.app` 已生成并签名，只是没有 DMG；重试或在 GitHub Actions 上构建，或用 `electron-builder --prepackaged <app> --mac dmg` 单独补 DMG。
7. **签名**：本机无 Developer ID 证书只能 `--unsigned`（ad-hoc + hardened runtime），`spctl` rejected 属预期；未签名预设的 bundle id 是 `com.deepseek.harness`（旧版 0.2.1-rc.4 为 `com.deepseek.dsh`），用户数据目录与 `~/.dsh` profile 继续复用。
8. **Actions runner**：必须用 `macos-15-intel` / `macos-26-intel`（x86_64，4 vCPU / 14 GB / 14 GB SSD）；`macos-14`/`macos-15`/`macos-26`/`macos-latest` 都是 arm64。
9. **0.4.x 的 helper 与描述符布局**：桌面运行时只保留目标架构 `darwin-x64` helper；`desktop-runtime.json` 打进 `app.asar`（`/dsh/desktop-runtime.json`），不再位于 `app.asar.unpacked/dsh/`。校验脚本已适配。
10. **在带 Node fs shim 的沙箱里本机构建**（例如某些 Agent 沙箱）：除了 `NODE_OPTIONS` 导致的极慢与 SwiftPM `sandbox-exec` 被拒外，还可能需要绕开对公开 Python 标准库文件的敏感读误判（用系统 `cp` 代替 Node `fs.cp`）、对自定义 `SerialExecutor` 改用 `DispatchSerialQueue`（若从源码编译 CUA helper 且工具链为 Swift 6.2+）。GitHub Actions 使用官方公证 helper，不受这些影响。

---

## 运行时已知现象（Computer Use）

- 本机实测 LaunchServices 的 `open --args` 与 `NSWorkspace.OpenConfiguration.arguments` 不向被启动应用传参，helper 自行拉起的 `--serve` 可能报 `NATIVE_STARTUP: macOS did not return a live Computer Use process`。绕过方式：先手动以 `--serve --runtime-key <hex> --runtime-directory /tmp/dsh-cua-$(id -u) --startup-timeout-ms 120000` 启动 App 内置 helper，再运行 `dsh --profile cua-mcp`（会复用共享服务）。
- 锁屏时 `cua.getCapabilities()` 返回 `sessionLocked: true`，`getApp`/辅助功能树返回 `SESSION_LOCKED`，属 macOS 保护。
- 默认 `workspace-write` 模式下 `cua_run_code` 子进程可能因嵌套 `sandbox-exec` 失败；脚本化验证可临时使用 `DSH_PERMISSION_MODE=danger-full-access` 与 `DSH_CUA_CONSENT=allow`（不建议日常常开）。
- 首次使用需在「系统设置 → 隐私与安全性」为 `DSH Computer Use.app` 开启「辅助功能」与「屏幕录制」。

---

## 许可

- 本仓库原创的文档、脚本与工作流：**GNU AGPL-3.0-only**（见 [`LICENSE`](LICENSE)）。
- 上游 DeepSeek Harness：MIT（Copyright (c) 2026 DeepSeek）。
- 官方 Computer Use helper 二进制、Electron 及其他第三方组件保留各自许可，详见 [`NOTICE`](NOTICE)。
- 构建产物是上游 MIT 项目的衍生作品，仍受上游许可与品牌规范约束；本仓库为非官方社区构建，不对使用后果承担任何担保。

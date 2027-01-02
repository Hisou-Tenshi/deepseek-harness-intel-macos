# 构建方法（Build Guide）

本文说明如何在 **Intel（x86_64）Mac** 上从官方源码构建 DeepSeek Harness `0.4.1-alpha.2` 桌面 App（含完整原生运行时与官方公证的 Computer Use helper）并生成未签名 DMG。GitHub Actions 上运行的是同一套步骤（见 [`CI.md`](CI.md)），仓库里的 `scripts/` 被本地与 CI 共用。

> 0.4.x 的桌面运行时策略与 0.3.x 有两处不同：**只保留目标架构（`darwin-x64`）的 helper**，且 **`desktop-runtime.json` 打进 `app.asar`（`/dsh/desktop-runtime.json`）** 而不是解包在 `app.asar.unpacked/dsh/`。`scripts/verify-dmg.sh` 已适配。

---

## 1. 前置条件

| 项目 | 要求 |
|---|---|
| 主机 | Intel Mac（`x86_64`）；Apple Silicon 需在 Rosetta 下运行整个流程（上游 `package-target.ts` 仅允许 arm64 主机构建 `mac-arm64`） |
| 系统 | macOS，已安装 Xcode Command Line Tools（`clang` + Swift 6，`xcrun`/`swift` 可用） |
| Node.js | `24.24.0`（上游要求 `^24.22.3 \|\| >=26.13.1`） |
| pnpm | `11.28.5`（与根 `package.json` 的 `packageManager` 一致） |
| 磁盘 | ≥ 12 GB 可用空间（源码 + node_modules + Electron/运行时 + App + DMG + zip） |
| 网络 | 可访问 GitHub、npm registry、nodejs.org（下载 Electron/Node/Python 运行时） |
| 签名证书 | **不需要**。本流程使用 `--unsigned`（ad-hoc 签名 + hardened runtime，不公证） |

> 若在带有 Node 文件系统 shim 的沙箱（例如某些 IDE/Agent 沙箱）里执行，请先 `unset NODE_OPTIONS BASH_ENV PYTHONPATH`，否则安装与打包会极慢甚至失败；同时 Swift 构建内部的嵌套 `sandbox-exec` 在沙箱内会报 `Operation not permitted`，必须在真实终端或 CI 中运行。这类沙箱里还会触发对公开 Python 标准库文件的「敏感读」误判与 safe-delete 拦截，需要的额外源码补丁见 [`PITFALLS.md`](PITFALLS.md) 第 9 节；GitHub Actions 使用官方公证 helper，不受影响。

---

## 2. 一键本地构建

```sh
git clone https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos.git
cd deepseek-harness-intel-macos
scripts/build-local.sh
```

脚本等价于下面第 3 节的全部步骤，产物输出到 `.work/dist/`：

- `deepseek-harness-0.4.1-alpha.2-mac-x64-unsigned.dmg`
- `DeepSeek-Harness-0.4.1-alpha.2-mac-x64-unsigned-app.zip`
- `SHA256SUMS.txt`

可选环境变量：`DSH_TAG`、`DSH_REPO`、`WORK_DIR`、`NPM_REGISTRY`、`PNPM_REGISTRY`。`DSH_TAG` 默认 `dsh-v0.4.1-alpha.2`，可指向任意上游 tag。

---

## 3. 分步手动构建

### 3.1 获取源码

```sh
export DSH_TAG=dsh-v0.4.1-alpha.2
export WORK=/tmp/dsh-build
mkdir -p "$WORK"
git clone --depth 1 --branch "$DSH_TAG" \
  https://github.com/deepseek-ai/deepseek-harness.git "$WORK/dsh-src"
git -C "$WORK/dsh-src" rev-parse HEAD
# c66d0951286d8351e85186dc50d660ae2703ba4c
```

### 3.2 安装 workspace 依赖

```sh
cd "$WORK/dsh-src"
pnpm install --frozen-lockfile --reporter=append-only
# 可选：--registry=https://registry.npmmirror.com（pnpm 不识别 npm_config_registry）
```

约 1500+ 个包，正常网络下 1-3 分钟。

### 3.3 引入官方已公证的 Computer Use helper

源码检出中**不含** `native/bin` 与 `cua-helper.json`（被 gitignore）。使用仓库自带脚本从官方 npm 包拉取并 staging：

```sh
NPM_REGISTRY=https://registry.npmjs.org \
  bash "$OLDPWD/scripts/fetch-cua-helper.sh" "$WORK/cua-helper-artifact" "$WORK/dsh-src"
```

脚本做的事：

1. 下载 `https://registry.npmjs.org/@deepseek-ai/dsh-cua-macos/-/dsh-cua-macos-0.4.1-alpha.2.tgz`（共 174 个条目，sha256 `0a350652…0bad6b`）；
2. 解出 `package/native/bin`（`darwin-arm64` + `darwin-x64` 两套应用，各 10 个条目）与 `package/cua-helper.json`（1 个条目）；
3. 调用上游 `pnpm exec tsx scripts/cua-helper/stage.ts --from <artifact>`，校验 `sourceDigest`（`216c284a…`）与各应用内容摘要后写入 `packages/computer-use/cua-macos/`。

期望输出：`CUA helper staged for source digest 216c284a55a4f07391b0826a48c1935198fd729ca422b1ccc6426643f2f1e481`。

> 0.4.x 的 npm 包仍然带双架构 helper（`cua-helper.json` 中 x64 bundle `34c41b86…`、arm64 bundle `ceca0500…`），`stage.ts` 也要求两者齐全；**只保留 `darwin-x64` 是上游桌面运行时打包阶段按目标架构裁剪的结果**，最终 App 内只有 x64。

### 3.4 让 `pnpm pack` 保留 helper

```sh
bash "$OLDPWD/scripts/patch-for-unsigned-pack.sh" "$WORK/dsh-src"
```

- 把 `packages/computer-use/cua-macos/native/.gitignore` 改名为 `.gitignore.bak`（否则 `bin/` 被忽略）；
- 在 `packages/computer-use/cua-macos/` 新建空 `.npmignore`（覆盖根 `.gitignore` 对 `cua-helper.json` 的忽略）；
- 试打包 `@deepseek-ai/dsh-cua-macos` 并确认 tgz 含 `package/native/bin/` 条目（20 个）与 `package/cua-helper.json`（1 个），输出 `probe tarball: native/bin entries=20, cua-helper.json entries=1`（0.4.1-alpha.1 / 0.4.1-alpha.2 打出的 tgz 共 174 个条目；0.3.0-rc.2 时为 173 个）。

### 3.5 执行完整打包

```sh
cd "$WORK/dsh-src"
CI=1 pnpm run package:desktop:mac:x64:unsigned
```

上游 `apps/desktop/scripts/package-target.ts` 会依次执行：

1. `pnpm run build --profile local`：TypeScript 编译与打包 gates（native addon、Host、Client、Desktop bundle、Computer Use animator 等）；
2. `pnpm run build:native --arch x64`：构建 shared-texture 原生模块；
3. `pack`：`pack-local-packages.ts` 打 dsh family 的 tgz、`pnpm --dir apps/desktop-host pack`、vendor 与 landlock 包；
4. `prepare:runtime`：下载并解压 Electron 44.11.5、Node 24.22.3、Python 3.12.14 运行时、LibreOffice/Office 组件，Swift 构建 `dsh-cua-animator`，生成 CLI 包装；
5. `prepare:packages`：汇总本地 tgz 为 `package-set/` 并记录 sha512；
6. `prepare:dsh`：用 pnpm 安装生产依赖到 `targets/mac-x64/dsh`，构建 animator，写入 `desktop-runtime.json`（22,000+ 文件清单）并做运行时冒烟；0.4.x 在此阶段只保留目标架构 `darwin-x64` 的 helper；
7. `electron-builder`：生成 `DeepSeek Harness.app`（ad-hoc 签名 + hardened runtime），按 `asarUnpack` 把 `dsh-cua-macos/native/bin/**`、`libreoffice-kit-*`、`*.node` 等解包到 `app.asar.unpacked`（`desktop-runtime.json` 打进 `app.asar`），然后生成 DMG；
8. `smoke-packaged-runtime.ts --unsigned`：对打包后的运行时做冒烟（CLI 离线插件装卸、web 服务、Office 技能、DOCX/XLSX/PPTX 转换等）。

首次完整运行在 16 线程 i9 / 32GB 上约 **30 分钟**；GitHub Actions `macos-15-intel` 上 0.3.x 实测约 **35–40 分钟**（0.3.0-rc.5 为 40 分 24 秒，其中打包步骤 31 分 50 秒）；`0.4.1-alpha.1` 实测 **27 分 52 秒**（[run 52730273911](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/runs/52730273911)）；`0.4.1-alpha.2` 实测 **22 分 07 秒**（[run 53239456643](https://github.com/Hisou-Tenshi/deepseek-harness-intel-macos/actions/runs/53239456643)）。

### 3.6 产物位置

```text
apps/desktop/.desktop-build/targets/mac-x64/
├── unsigned-artifacts/
│   ├── deepseek-harness-0.4.1-alpha.2-mac-x64-unsigned.dmg
│   └── mac/DeepSeek Harness.app
├── dsh/                      # 打包进 App 的 dsh 运行时（desktop-runtime.json 会被打进 app.asar）
├── runtime/                  # Node / Python / pnpm 等主运行时
├── electron/                 # 解压后的 Electron 44.11.5
├── package-set/              # 本地包集合与完整性记录
└── packed/                   # 本地包 tgz（dsh / vendor / landlock）
```

### 3.7 验证

```sh
bash scripts/verify-dmg.sh \
  "$WORK/dsh-src/apps/desktop/.desktop-build/targets/mac-x64/unsigned-artifacts/deepseek-harness-0.4.1-alpha.2-mac-x64-unsigned.dmg"
```

`verify-dmg.sh` 会只读挂载 DMG 并检查：版本 `0.4.1-alpha.2`、主程序 `x86_64`、App 的 `codesign --verify --deep --strict`、`darwin-x64` helper receipt 存在（0.4.x 只强制要求 x64，arm64 若存在仅提示）、x64 helper 架构/签名与 `spctl` 公证状态、`cua-helper.json` 版本/团队/x64 bundle 与 `current.json` 的对应、`desktop-runtime.json` 的 release 版本与 helper 条目数（unpacked 与 `app.asar` 内两种位置自动识别，0.4.1-alpha.2 使用官方 helper 时为 10 条 / 22,624 文件 / 396 共享包）、`dsh-cua-*` 与 `dsh-desktop-host` 包版本、unpacked 额外原生包（`sherpa-onnx-darwin-x64`、`@vscode/ripgrep-darwin-x64`、`node-pty`、`pako`、`brotli`、`libreoffice-kit*`）以及内置 CLI 版本。

---

## 4. 增量重跑（只改动了打包输入时）

如果只需要在已有构建目录上重做后半段（例如补 helper、改 ignore 规则后）：

```sh
# 1) 重打 dsh family（注意：会清空 packed/dsh）
pnpm exec tsx apps/desktop/scripts/pack-local-packages.ts \
  --out apps/desktop/.desktop-build/targets/mac-x64/packed/dsh
# 2) 补打 desktop-host（pack-local-packages 不含它）
pnpm --dir apps/desktop-host pack \
  --pack-destination "$PWD/apps/desktop/.desktop-build/targets/mac-x64/packed/dsh"

cd apps/desktop
export DSH_DESKTOP_UNSIGNED=1 DSH_DESKTOP_APP_ID=com.deepseek.harness \
       DSH_DESKTOP_TARGET_PLATFORM=darwin DSH_DESKTOP_TARGET_ARCH=x64 \
       DSH_DESKTOP_BUILD_VERSION=0.4.1-alpha.2 CSC_IDENTITY_AUTO_DISCOVERY=false CI=1
# 3) 依次重跑
pnpm run prepare:packages
pnpm run prepare:dsh
pnpm exec electron-builder --config electron-builder.config.mjs --mac --x64 --publish never --dir
pnpm exec tsx scripts/smoke-packaged-runtime.ts --unsigned
```

> 若需产出 DMG，把第 3 步的 `--dir` 去掉（需要能下载 electron-builder 的 `dmgbuild-bundle-x86_64`）。
> **不要**在打包完成后直接往 `.app` 的 `app.asar.unpacked` 手工复制 helper：`desktop-runtime.json` 的完整性清单不含这些文件，App 启动会报 `desktop runtime: integrity verification failed`。
> 手动单独运行 `electron-builder` 时必须显式设置 `DSH_DESKTOP_APP_ID=com.deepseek.harness`，否则会报 `DSH_DESKTOP_APP_ID must be set`。

---

## 5. 结果说明

- App 版本 `0.4.1-alpha.2`，主程序 `x86_64`，bundle id `com.deepseek.harness`（未签名预设）。
- 签名：ad-hoc + hardened runtime，`codesign --verify --deep --strict` 通过，`spctl` 为 `rejected`（未公证，仅本机直接运行；跨机需 `xattr -dr com.apple.quarantine`）。
- 内置 `DSH Computer Use.app` 仅保留 `darwin-x64`，来自官方 npm 包时保持 Developer ID 签名与公证（Team `NAN929V4UM`），`spctl` 为 `accepted`；若是自行编译的 helper（本机无证书），则为 ad-hoc 签名，需自行重签，仅用于本机验证。
- `desktop-runtime.json` 位于 `app.asar` 的 `/dsh/desktop-runtime.json`，使用官方 npm helper 时含 10 条 `cua-macos/native/bin` helper 条目（本机自编译 helper 可能为 9 条）。
- 未签名构建无 `app-update.yml`，不会自动更新。
- 更多踩坑细节见 [`PITFALLS.md`](PITFALLS.md)。

# 避坑清单（Pitfalls）

本页记录在 Intel Mac 上从官方源码构建 DeepSeek Harness `0.3.0-rc.2` 桌面 App（含 Computer Use 完整原生能力）并打包 DMG 时实际踩到的坑与对应解法。所有结论均来自 2026-12-15 在 `macOS 26.7.3 (25G342)` / `Intel Core i9-9980HK` / `x86_64` 上的真实构建，以及随后在 GitHub Actions `macos-15-intel` 上的复现。

---

## 0. 先确认发行渠道，别白忙

| 渠道 | 结果 |
|---|---|
| 官网下载页 | 只有 `dsh-latest-macos-arm64.dmg` 和 Windows exe，没有 Intel Mac 的 0.3.0-rc.2 桌面包 |
| GitHub Release `dsh-v0.3.0-rc.2` | `assets: []`，没有任何二进制资产 |
| 官方桌面更新源 `download.deepseek.com/dsh-desk/feeds/mac-x64/` | 仍停在 `0.2.1-rc.4`（2026-10-27） |
| 官方桌面更新源 `.../mac-arm64/` | 已是 `0.3.0-rc.2` |
| npm `@deepseek-ai/dsh@0.3.0-rc.2` | 平台无关 CLI，`engines.node = ^24.22.3 \|\| >=26.13.1` |
| npm `@deepseek-ai/dsh-cua-macos@0.3.0-rc.2` | 内置 `native/bin/darwin-x64` 与 `darwin-arm64` 两套**已 Developer ID 签名并公证**的 helper |

结论：Intel Mac 上 0.3.0-rc.2 的官方可用形态是 npm CLI + `cua-macos` 的 x64 helper；若需要桌面 App 外壳，只能从源码自建，并把 npm 包里的官方公证 helper 补进构建产物。

---

## 1. 依赖安装

### 1.1 pnpm 不识别 `npm_config_registry` 环境变量

- 现象：`npm_config_registry=https://registry.npmmirror.com pnpm install ...` 仍然从 `registry.npmjs.org` 拉包（日志出现 `registry.npmjs.org/...` 的 tarball 警告，速度只有几十 KB/s）。
- 解法：用 `--registry=https://registry.npmmirror.com`，或设置 `pnpm_config_registry`。GitHub Actions 上直接用默认官方源即可。
- 换镜像前先核对关键包的 `dist.integrity`（sha512）与官方一致。

### 1.2 沙箱 / 文件系统 shim 会让 pnpm 极慢并最终失败

- 现象：在带 Node fs shim（`NODE_OPTIONS=--require=...node-language-shim.cjs`）的沙箱里运行 `pnpm install`，每个文件读取都走 broker IPC，安装 30 分钟仍卡在 linking，最后报 `Broker record capacity exhausted (8192/8192)` 或 `sandbox-center response exceeded buffer limit`。
- 解法：构建前 `unset NODE_OPTIONS BASH_ENV PYTHONPATH`（在真实终端或 CI runner 里本来就没有这些变量）。清除后同一份 `pnpm install --frozen-lockfile` 只需 37 秒。
- 如果 pnpm 被中断过，`node_modules/.bin` 可能残留半成品，出现 `ENOENT/EEXIST (os error 2)`，清空 `node_modules` 重装即可。

### 1.3 嵌套 `sandbox-exec` 会让 Swift 构建失败

- 现象：`prepare:dsh` 阶段编译 `dsh-cua-animator`（Swift）时，`/usr/bin/xcrun` 调用的 `swift build` 内部再用 `sandbox-exec` 包裹，在已经处于 seatbelt 沙箱的进程里会报：
  `sandbox-exec: sandbox_apply: Operation not permitted` → `error: 'native': Invalid manifest` → `cua-animations: /usr/bin/xcrun failed (1)`。
- 解法：在真实终端或 GitHub Actions runner 中执行构建；不要在已经 `sandbox-exec` 包裹的 shell 里跑 `prepare:dsh` / `package:desktop:*`。

---

## 2. 签名

### 2.1 本机没有 Developer ID 证书

- `security find-identity -v -p codesigning` 返回 `0 valid identities found`。
- 此时只能走官方的本地未签名预设：`pnpm run package:desktop:mac:x64:unsigned`（内部 `--unsigned` → `DSH_DESKTOP_UNSIGNED=1`，electron-builder 以 `identity=-` 做 **ad-hoc 签名 + hardened runtime**，跳过公证）。
- 不要尝试 `package:mac:x64`（正式签名流程会要求 `DSH_DESKTOP_MACOS_SIGNING_IDENTITY` / `APPLE_*` 凭据并失败）。
- 结果预期：`codesign --verify --deep --strict` 通过；`spctl -a -vvv -t execute` 返回 `rejected`（ad-hoc 未公证）。本机构建没有 quarantine 属性，可直接运行；拷贝到其他机器会被 Gatekeeper 拦截，需要 `xattr -dr com.apple.quarantine "/Applications/DeepSeek Harness.app"`。

### 2.2 未签名构建的 App 元数据与官方旧版不同

- `CFBundleIdentifier`：未签名预设固定为 `com.deepseek.harness`（旧版 0.2.1-rc.4 为 `com.deepseek.dsh`）。
- 用户数据目录仍是共享的 `~/Library/Application Support/@deepseek-ai/dsh-desktop`，`~/.dsh` 下的 profile 也继续复用。
- 未签名构建**没有** `app-update.yml`，不会走自动更新通道，也不会被官方 x64 旧更新源拉回 0.2.1-rc.4。

---

## 3. 最大的坑：Computer Use helper 没有进包

### 3.1 现象

第一次完整运行 `pnpm run package:desktop:mac:x64:unsigned` 一切正常结束，但检查产物发现：

```text
DeepSeek Harness.app/Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/
├── dsh-cua-animations
├── dsh-session-log-export
├── libreoffice-kit
├── libreoffice-kit-darwin-x64
└── node-addon-system-darwin-x64
```

没有 `dsh-cua-macos`。`desktop-runtime.json` 里也没有 `cua-macos/native/bin` 条目，App 启动后 Computer Use 会报 helper 缺失。

### 3.2 原因

- 仓库检出中 `packages/computer-use/cua-macos/native/bin` 不存在（被 `native/.gitignore` 中的 `bin/` 忽略）。
- `cua-helper.json` 被仓库根 `.gitignore` 忽略（`/packages/computer-use/cua-macos/cua-helper.json`）。
- 官方发布流程是先在具备证书的机器上构建/公证 helper，再通过 `scripts/cua-helper/stage.ts --from <已解包的 helper 制品>` 把它 staging 进 `packages/computer-use/cua-macos`，然后才 `pnpm pack`。
- `prepare:dsh` 不会报错——它照常安装、构建、生成清单，只是没有 helper。**必须在构建后主动检查。**

### 3.3 解法

1. 从官方 npm 包取 helper 制品（与源码 tag 同版本）：

   ```sh
   curl -fL -o dsh-cua-macos.tgz \
     https://registry.npmjs.org/@deepseek-ai/dsh-cua-macos/-/dsh-cua-macos-0.3.0-rc.2.tgz
   mkdir -p /tmp/cua-helper-artifact/native
   tar -xzf dsh-cua-macos.tgz -C /tmp/cua-helper-artifact \
     --strip-components=1 package/native/bin package/cua-helper.json
   ```

   （`scripts/fetch-cua-helper.sh` 已封装此步骤。）

2. 用官方 staging 脚本写入源码包：

   ```sh
   pnpm exec tsx scripts/cua-helper/stage.ts --from /tmp/cua-helper-artifact
   # → CUA helper staged for source digest 196e323f092778e58a9df6958fa31358950c580aeebdb5b5719bded1a0e83f14
   ```

   `stage.ts` 会校验 `cua-helper.json` 的 `sourceDigest` 与源码一致、arm64/x64 两套应用齐全、每个应用内容摘要与 `current.json` 一致，通过后把 `native/bin`（双架构）和 `cua-helper.json` 复制到 `packages/computer-use/cua-macos/`。

### 3.4 即便 staging 了，`pnpm pack` 仍会把 helper 丢掉

- 现象：staging 后 `prepare:dsh` 产物里依然没有 helper；`tar -tzf .../packed/dsh/deepseek-ai-dsh-cua-macos-0.3.0-rc.2.tgz` 只有 152 个条目，没有 `native/bin` 和 `cua-helper.json`，尽管 `package.json` 的 `files` 明确列出了它们。
- 原因：`pnpm pack` 会同时应用嵌套 `.gitignore`（`native/.gitignore` 的 `bin/`）和根 `.gitignore`（`cua-helper.json`）。
- 解法（`scripts/patch-for-unsigned-pack.sh`）：
  - `mv packages/computer-use/cua-macos/native/.gitignore packages/computer-use/cua-macos/native/.gitignore.bak`
  - 在包根新建空文件 `packages/computer-use/cua-macos/.npmignore`（覆盖根 `.gitignore`）
  - 自检：`pnpm pack --filter @deepseek-ai/dsh-cua-macos --pack-destination /tmp/probe`，确认 tgz 从 152 项变为 173 项，其中 20 个 `package/native/bin/` 条目 + 1 个 `package/cua-helper.json`。

---

## 4. 增量重跑打包步骤的坑

### 4.1 `prepare:packages` 不会重新打包

- `prepare:packages`（`prepare-package-set.ts`）只是把 `.desktop-build/targets/mac-x64/packed/{dsh,vendor,landlock}` 里已有的 tgz 汇总到 `package-set/` 并记录 sha512。
- 改了源码包（例如补了 helper）后，必须先重打 tgz：
  ```sh
  pnpm exec tsx apps/desktop/scripts/pack-local-packages.ts \
    --out apps/desktop/.desktop-build/targets/mac-x64/packed/dsh
  ```

### 4.2 `pack-local-packages.ts` 会清空 `packed/dsh` 且不含 desktop-host

- `packFamilyMembers` 开头 `rmSync(destination)` 清空输出目录，只打 dsh family 的包；`@deepseek-ai/dsh-desktop-host` 是 `package-target.ts` 里单独用 `pnpm --dir apps/desktop-host pack` 打的。
- 单独重打后必须补：
  ```sh
  pnpm --dir apps/desktop-host pack \
    --pack-destination apps/desktop/.desktop-build/targets/mac-x64/packed/dsh
  ```
  否则 `prepare:packages` 报 `desktop package set: packed inputs omit @deepseek-ai/dsh-desktop-host`。

### 4.3 不要在打包后手动往 App 里塞 helper

- `prepare:dsh` 会生成 `dsh/desktop-runtime.json`（22,000+ 文件的 `path/bytes/sha256/executable` 完整清单）。
- App 启动时的 `verifyDesktopRuntime()` 会把磁盘实际清单与描述符逐项比较，多一个文件或少一个文件都会报 `desktop runtime: integrity verification failed`。
- 因此 helper 必须走「staging → 重打 tgz → `prepare:packages` → `prepare:dsh` → `electron-builder`」完整链路，不能事后复制再 ad-hoc 重签。

### 4.4 重跑剩余步骤的顺序

```sh
# 在 apps/desktop 目录，环境变量见 docs/BUILD.md
pnpm run prepare:packages
pnpm run prepare:dsh
pnpm exec electron-builder --config electron-builder.config.mjs --mac --x64 --publish never --dir
pnpm exec tsx scripts/smoke-packaged-runtime.ts --unsigned
```

- `--dir` 只产出 `.app` 目录，跳过 DMG 构建（见下一条）。
- 成功后 App 位于 `apps/desktop/.desktop-build/targets/mac-x64/unsigned-artifacts/mac/DeepSeek Harness.app`。

### 4.5 DMG 阶段下载 `dmgbuild-bundle` 可能中断

- 现象：electron-builder 生成 DMG 前会从 GitHub 下载 `dmgbuild-bundle-x86_64-75c8a6c.tar.gz`，网络不稳时报：
  `⨯ The server aborted pending request ... ReadError: The server aborted pending request`
  随后 `package:desktop:mac:x64:unsigned` 以 exit 1 结束。
- 此时 `.app` 已经生成并完成 ad-hoc 签名，只是没有 DMG、也没有执行后续的 `smoke-packaged-runtime.ts`。
- 解法：换网络重试、在 GitHub Actions 上构建（推荐），或用已有 App 单独补 DMG：
  ```sh
  pnpm exec electron-builder --config electron-builder.config.mjs --mac dmg --x64 --publish never \
    --prepackaged ".desktop-build/targets/mac-x64/unsigned-artifacts/mac/DeepSeek Harness.app" \
    --config.mac.notarize=false
  ```

---

## 5. 构建产物检查清单

构建完成后逐项核对，避免“构建成功但功能缺失”：

```sh
APP=".../unsigned-artifacts/mac/DeepSeek Harness.app"
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist"   # 0.3.0-rc.2
lipo -archs "$APP/Contents/MacOS/DeepSeek Harness"                                         # x86_64
codesign --verify --deep --strict "$APP"                                                   # valid on disk
grep -c 'cua-macos/native/bin' "$APP/Contents/Resources/app.asar.unpacked/dsh/desktop-runtime.json"  # 20
ls "$APP/Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin"
# → darwin-arm64  darwin-x64
H="$(find "$APP/Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin/darwin-x64" -name dsh-cua-native | head -1)"
lipo -archs "$H"                                    # x86_64
spctl -a -vvv -t execute "$(dirname "$(dirname "$(dirname "$H")")")"   # accepted, Notarized Developer ID
"$APP/Contents/Resources/runtime/cli/bin/dsh" --version                 # 0.3.0-rc.2
```

`scripts/verify-dmg.sh` 会自动挂载 DMG 并完成以上检查（含内置 CLI 版本）。

---

## 6. 运行时（Computer Use）相关的本机现象

- **LaunchServices 不传参**：本机实测 `open --args` 与 `NSWorkspace.OpenConfiguration.arguments` 都不会把参数传给被启动的 `DSH Computer Use.app`（探针只收到 `ARGC=1`），导致 helper 自行拉起的 `--serve` 收不到参数，`dsh --profile cua-mcp` 报 `NATIVE_STARTUP: macOS did not return a live Computer Use process`。
  绕过：先手动运行 helper 共享服务，再启动 `dsh --profile cua-mcp`：
  ```sh
  "/Applications/DeepSeek Harness.app/Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin/darwin-x64/<bundle-hash>/DSH Computer Use.app/Contents/MacOS/dsh-cua-native" \
    --serve --runtime-key <64位hex> --runtime-directory "/tmp/dsh-cua-$(id -u)" --startup-timeout-ms 120000
  ```
- **锁屏保护**：`cua.getCapabilities()` 返回 `sessionLocked: true` 时，`getApp` / 辅助功能树等返回 `SESSION_LOCKED: macOS is locked; unlock it and read fresh state before resuming`，属预期保护，不是故障。
- **嵌套 `sandbox-exec`**：默认 `workspace-write` 模式下 `cua_run_code` 启动的子进程可能因嵌套 `sandbox-exec: Operation not permitted` 失败；验证时可临时设置 `DSH_PERMISSION_MODE=danger-full-access`（不要在日常使用中常开）。
- 自动化授权：`DSH_CUA_CONSENT=allow` 可跳过人工同意提示（仅用于脚本化验证）。
- 权限标志 `permissions.accessibility` / `permissions.screenRecording` 需在「系统设置 → 隐私与安全性」中为 `DSH Computer Use.app` 开启。

---

## 7. GitHub Actions 相关的坑

- **必须选 Intel runner**：`macos-15-intel`（或 `macos-26-intel`）是 4 vCPU / 14 GB RAM / x86_64；`macos-14`、`macos-15`、`macos-26`、`macos-latest` 都是 arm64，无法产出 x64 App（`package-target.ts` 也要求 `mac-arm64` 只能在 arm64 主机上构建）。
- **磁盘 14 GB**：完整构建（源码 + node_modules + Electron/runtime/dsh + unsigned-artifacts + DMG + zip）约 10-12 GB，构建前后各打一次 `df -h` 观察；不要在 runner 上保留旧产物或额外缓存。
- **耗时**：`macos-15-intel` 上实测整条约 35 分钟（其中 `Build unsigned x64 DMG` 约 26.5 分钟）；本地 16 线程 i9 首次约 29 分钟。`timeout-minutes` 至少设 240 以留余量。
- **`pnpm/action-setup` 版本**：与根 `package.json` 的 `packageManager: pnpm@11.28.5` 保持一致；`actions/setup-node` 的 `cache: pnpm` 需要先装好 pnpm 再运行。
- **Release 权限**：workflow 需要 `permissions: contents: write`，发布步骤用内置 `GH_TOKEN: ${{ github.token }}`；已存在的 release 用 `gh release upload --clobber` 覆盖资产。
- **触发方式**：`workflow_dispatch`（可填 `release_tag`，留空则只构建并上传 workflow artifact）或推送 `v*` 标签。
- **不要在 workflow 里用 `pnpm install` 后再改 lockfile 相关文件**：本流程只改 `.gitignore`/`.npmignore`，不触碰 `package.json` 依赖，`--frozen-lockfile` 不会失效。

---

## 8. 覆盖安装旧版本时的注意事项

- 先备份：`ditto "/Applications/DeepSeek Harness.app" "/Users/page/DeepSeek Harness-0.2.1-rc.4-backup.app"`（`ditto` 保留签名、扩展属性与资源分支）。
- 覆盖前先退出正在运行的旧 App；用 `mv` 移走旧 App，再用 `ditto` 把新 App 复制到 `/Applications/DeepSeek Harness.app`（不要用 Finder 直接拖拽覆盖，容易残留旧文件）。
- 安装后重新跑一遍第 5 节的检查清单；启动验证：`open -g "/Applications/DeepSeek Harness.app"` 后 `pgrep -fl "DeepSeek Harness"` 应能看到主进程与 `dsh-desktop-host` 子进程。

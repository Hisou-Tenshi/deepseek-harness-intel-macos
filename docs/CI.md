# GitHub Actions 说明（CI）

工作流文件：[`.github/workflows/build-macos-x64.yml`](../.github/workflows/build-macos-x64.yml)

在 GitHub 托管的 Intel runner（`macos-15-intel`，4 vCPU / 14 GB RAM / x86_64）上复现完整构建流程，产出包含 `0.3.0-rc.2` 完整原生运行时与官方公证 Computer Use helper 的未签名 x64 DMG，并发布到 GitHub Release。

---

## 1. 触发方式

### 手动触发（推荐）

1. 打开仓库 **Actions → Build Intel macOS DMG → Run workflow**；
2. 填写参数：
   - `release_tag`：要创建/更新的 Release 标签，默认 `dsh-v0.3.0-rc.2-intel-r1`；**留空则只构建并上传 workflow artifact，不发 Release**；
   - `prerelease`：是否标记为预发布（默认 `true`）。
3. 运行结束后：
   - 构建产物同时挂在本次 run 的 **Artifacts**（保留 14 天）；
   - 若填写了 `release_tag`，对应 Release 会创建（或已存在则用 `--clobber` 覆盖上传）并附带 `SHA256SUMS.txt`。

也可以用命令行：

```sh
gh workflow run build-macos-x64.yml \
  -f release_tag=dsh-v0.3.0-rc.2-intel-r1 \
  -f prerelease=true
gh run watch
```

### 推送标签触发

```sh
git tag v0.3.0-rc.2-intel.1
git push origin v0.3.0-rc.2-intel.1
```

推送 `v*` 标签会自动构建并以该标签名创建 pre-release。

---

## 2. 工作流步骤

| 步骤 | 作用 |
|---|---|
| `actions/checkout@v4` | 检出本仓库（脚本与文档） |
| Diagnostics | 打印 `sw_vers`、`uname -m`、CPU/内存、`df -h`、Xcode/Swift 版本 |
| Clone DeepSeek Harness source | `git clone --depth 1 --branch dsh-v0.3.0-rc.2` 到工作区内的 `.work/dsh-src` |
| `pnpm/action-setup@v4` | 安装 pnpm `11.28.5` |
| `actions/setup-node@v4` | 安装 Node `24.24.0`，缓存 pnpm store（key 来自上游 `pnpm-lock.yaml`） |
| Install workspace dependencies | `pnpm install --frozen-lockfile --reporter=append-only` |
| Stage official notarized Computer Use helper | `scripts/fetch-cua-helper.sh`：从 npm 拉取 `@deepseek-ai/dsh-cua-macos@0.3.0-rc.2` 的 helper 制品并用上游 `scripts/cua-helper/stage.ts` staging |
| Patch ignore rules | `scripts/patch-for-unsigned-pack.sh`：让 `pnpm pack` 保留 `native/bin` 与 `cua-helper.json`，并试打包验证 |
| Build unsigned x64 DMG | `pnpm run package:desktop:mac:x64:unsigned`（构建 gates → pack → prepare:runtime → prepare:packages → prepare:dsh → electron-builder 生成 App+DMG → 运行时冒烟） |
| Collect | 复制 DMG、用 `ditto` 打 App zip、生成 `SHA256SUMS.txt` |
| Verify DMG | `scripts/verify-dmg.sh`：挂载 DMG 校验版本/架构/签名/helper/描述符/内置 CLI 版本 |
| Upload artifacts | `actions/upload-artifact@v4`，名称 `deepseek-harness-0.3.0-rc.2-mac-x64-unsigned` |
| Publish GitHub Release | `gh release create` 或 `gh release upload --clobber`，写入 Release Notes 与校验和 |

---

## 3. 权限、并发与超时

- `permissions: contents: write`：发布 Release 所需（使用内置 `github.token`，无需额外 Secrets）。
- `concurrency: build-macos-x64-${{ github.ref }}`：同一分支/标签不并发，避免 Release 上传竞争。
- `timeout-minutes: 240`：实测在 `macos-15-intel` 上整条工作流约 **35 分钟**（2026-12-15 首次运行：依赖安装约 2 分 14 秒，helper staging 4 秒，`Build unsigned x64 DMG` 约 26 分 35 秒，收集约 54 秒，DMG 校验约 1 分钟，上传约 38 秒，发布约 33 秒），240 分钟上限留足余量。
- 磁盘：runner 约 14 GB SSD，流程只保留必要产物；若后续加入缓存导致空间不足，可删掉 `.work/dsh-src/apps/desktop/.desktop-build/targets/mac-x64/{dsh,electron,runtime}` 后再打包上传（收集与校验只需要 `unsigned-artifacts/`）。

---

## 4. 适配新版本

版本号集中在 workflow 顶部 `env` 与 `scripts/` 默认值中，升级时同步修改：

| 位置 | 变量 | 当前值 |
|---|---|---|
| workflow `env.DSH_TAG` | 上游 git tag | `dsh-v0.3.0-rc.2` |
| workflow `env.CUA_PKG_VERSION` | `@deepseek-ai/dsh-cua-macos` 版本 | `0.3.0-rc.2` |
| workflow `env.EXPECTED_VERSION` | 产物版本校验值 | `0.3.0-rc.2` |
| workflow `env.NODE_VERSION` | Node 版本（需满足上游 engines） | `24.24.0` |
| workflow `env.PNPM_VERSION` | pnpm 版本（需与上游 `packageManager` 一致） | `11.28.5` |
| `scripts/fetch-cua-helper.sh` | `CUA_PKG_VERSION` 默认值 | `0.3.0-rc.2` |
| `scripts/verify-dmg.sh` | `EXPECTED_VERSION` 默认值 | `0.3.0-rc.2` |

另外 `scripts/patch-for-unsigned-pack.sh` 中的探针文件名（`deepseek-ai-dsh-cua-macos-0.3.0-rc.2.tgz`）与 `docs/RELEASE_NOTES.md` 中的版本号/文件名也需一并更新。

> 新版本若上游已修复 helper 的打包忽略规则或新增其它原生组件，请先检查 `stage.ts` / `pnpm pack` 产物与 `desktop-runtime.json` 的 helper 条目数，再决定是否保留 patch 脚本。

---

## 5. 常见问题排查

| 现象 | 原因与处理 |
|---|---|
| 作业在 `Install workspace dependencies` 失败 | 检查 pnpm 版本是否与 `packageManager` 一致；上游 lockfile 是否变化 |
| `stage.ts` 报 `CUA artifact does not match the current helper source bytes` | npm 包版本与源码 tag 不匹配（上游重新发布了 helper 或 tag 内容变化），核对 `DSH_TAG` 与 `CUA_PKG_VERSION` |
| `patch-for-unsigned-pack.sh` 探针失败（`packed tarball still lacks the helper`） | `pnpm pack` 的忽略规则行为变化，检查 `native/.gitignore` 是否改名为 `.bak`、包根是否存在 `.npmignore` |
| `desktop package set: packed inputs omit @deepseek-ai/dsh-desktop-host` | 只重跑了 `pack-local-packages.ts` 而没补打 desktop-host（完整 `package:desktop:mac:x64:unsigned` 流程不会出现） |
| `cua-animations: /usr/bin/xcrun failed (1)` + `sandbox_apply: Operation not permitted` | 运行环境自身在 seatbelt 沙箱内；GitHub runner 不会出现，本地请用真实终端 |
| DMG 步骤 `ReadError: The server aborted pending request` | 下载 `dmgbuild-bundle` 被中断；重跑 workflow 即可（GitHub runner 网络正常） |
| `smoke-packaged-runtime.ts` 失败 | 查看日志中具体阶段（`runtime:smoke` / Office 转换等）；多为运行时文件缺失或磁盘不足 |
| Release 步骤 403 | 检查仓库 Settings → Actions → General 的 Workflow permissions 是否为 Read and write，或 workflow 的 `permissions` 是否被分支保护规则限制 |
| 想只构建不发 Release | 手动触发时把 `release_tag` 留空 |

---

## 6. 本地复现 CI 的完整步骤

见 [`BUILD.md`](BUILD.md)；`scripts/build-local.sh` 与 workflow 执行完全相同的脚本和命令。

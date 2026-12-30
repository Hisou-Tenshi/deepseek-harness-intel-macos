Intel (x86_64) macOS build of **DeepSeek Harness __VERSION__**, built from the official source tag `__DSH_TAG__` with the full native runtime and the official notarized Computer Use helper.

### Assets

| File | Description |
|---|---|
| `deepseek-harness-__VERSION__-mac-x64-unsigned.dmg` | Disk image. Open it and drag **DeepSeek Harness.app** into `/Applications`. |
| `DeepSeek-Harness-__VERSION__-mac-x64-unsigned-app.zip` | Zipped app bundle (for direct replacement or CI use). |
| `SHA256SUMS.txt` | SHA-256 checksums. |

### What is inside

- Intel `x86_64` Electron app (`com.deepseek.harness`), version `__VERSION__`
- Bundled dsh runtime `__VERSION__` (Node 24.22.3, Python runtime, Office/LibreOffice engine, `dsh` CLI at `Contents/Resources/runtime/cli/bin/dsh`)
- `DSH Computer Use.app` helper for `darwin-x64` under `Contents/Resources/app.asar.unpacked/dsh/node_modules/@deepseek-ai/dsh-cua-macos/native/bin/` (0.4.x desktop runtime keeps only the target-architecture helper)
- The runtime integrity descriptor `desktop-runtime.json` is packed inside `app.asar` (`/dsh/desktop-runtime.json`) and lists the helper files
- The x64 helper keeps its official Developer ID signature and Apple notarization (Team `NAN929V4UM`)

### Signing and Gatekeeper

- The app itself is **ad-hoc signed with hardened runtime and NOT notarized** (no Developer ID certificate was available to the build). It runs on the machine that built it; on other Macs Gatekeeper will refuse it on first launch.
- To run it on another Mac after copying it to `/Applications`:
  ```sh
  xattr -dr com.apple.quarantine "/Applications/DeepSeek Harness.app"
  ```
  (or right-click → Open, or allow it in System Settings → Privacy & Security).
- There is no `app-update.yml` in unsigned builds, so the app never contacts the official update feed.
- This is an unofficial community build. Upstream DeepSeek Harness is MIT-licensed; see `NOTICE` in the build repository for third-party license notes.

# Install Nova and Nova Studio

Nova currently ships **unsigned macOS arm64** and **unsigned Windows x64** preview installers, a macOS CLI archive and a VS Code extension. No Intel Mac, Linux desktop or signed/notarized package is published yet.

- [Self-hosted Apple Silicon CLI preview](#self-hosted-apple-silicon-cli-preview)
- [Homebrew: Studio + language](#homebrew-studio--language)
- [macOS DMG](#macos-dmg)
- [Windows EXE](#windows-exe)
- [VS Code extension](#vs-code-extension)
- [Install from source](#install-from-source)
- [Verify a download](#verify-a-download)
- [Uninstall](#uninstall)

## Self-hosted Apple Silicon CLI preview

[Nova v0.3.0-preview.1](https://github.com/jd4rider/nova/releases/tag/v0.3.0-preview.1) is the first downloadable preview built by Nova's own compiler without the Rust seed. It is CLI-only: Nova Studio, the existing release downloads, and the default Homebrew formula are unchanged. The archive was tested on macOS 15 (Apple Silicon). Native builds use Apple Clang from the Xcode Command Line Tools.

Download the [CLI archive](https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/nova-0.3.0-preview.1-aarch64-apple-darwin.tar.gz) and [SHA256SUMS](https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/SHA256SUMS) into the same directory, then run:

```sh
shasum -a 256 -c SHA256SUMS
tar -xzf nova-0.3.0-preview.1-aarch64-apple-darwin.tar.gz
./nova-0.3.0-preview.1-aarch64-apple-darwin/nova --version
```

Keep the extracted `runtime/` directory beside the `nova` executable.

## Homebrew: Studio + language

The public tap installs **Nova Studio and the `nova` language together**. The cask declares the language formula as a dependency:

```sh
brew install --cask jd4rider/tap/nova-studio
```

If Homebrew asks you to trust the tap, run `brew trust jd4rider/tap` first. That single command installs:

- `/Applications/Nova Studio.app`
- the `nova` CLI and compiler from the tap

Verify both:

```sh
nova --version
open -a "Nova Studio"
```

If you only want the language:

```sh
brew install jd4rider/tap/nova
nova --version
```

If you already have the tap:

```sh
brew install nova
brew install --cask nova-studio
```

The Homebrew CLI archive is currently macOS arm64. This cask install was verified end to end on macOS arm64: it installed `nova 0.1.0`, and the app launched from `/Applications/Nova Studio.app`. Nova requires `clang` to link native programs; install the Xcode Command Line Tools if needed:

```sh
xcode-select --install
```

## macOS DMG

**[Download Nova Studio 0.1.0 for macOS arm64](https://github.com/jd4rider/nova/releases/download/v0.1.0/Nova-Studio-0.1.0-arm64.dmg)** (114 MB)

1. Open the DMG.
2. Drag **Nova Studio** into **Applications**.
3. Launch it. The app is unsigned, so macOS may require right-click → **Open** the first time, or:

```sh
xattr -dr com.apple.quarantine "/Applications/Nova Studio.app"
```

The macOS app is ad-hoc signed after packaging, so its bundle signature is valid and macOS 14+ no longer reports it as **damaged**. It is still not Developer ID signed or notarized, so the first launch shows the unidentified-developer prompt. If you downloaded the DMG before 23 November 2026, delete it and download again — that build had a linker-only signature and failed with *“Nova Studio is damaged and can’t be opened.”*

The DMG installs Studio only. Install the language with Homebrew or from source:

```sh
brew install jd4rider/tap/nova
```

## Windows EXE

**[Download Nova Studio 0.1.0 installer for Windows x64](https://github.com/jd4rider/nova/releases/download/v0.1.0/Nova-Studio-0.1.0-x64-setup.exe)** (94 MB)

Run the NSIS installer and choose an install directory. It creates Start Menu and desktop shortcuts. The installer is unsigned, so Windows SmartScreen may show **More info → Run anyway**.

Windows Studio is built without the optional native `node-pty` module. The terminal therefore runs in pipe mode, and FreeBuff’s TUI cannot run. The language/CLI is **not bundled** in the Windows installer yet; build it from source below.

## VS Code extension

The **Nova Language** extension adds `.nova` syntax highlighting and the Nova language server to VS Code without requiring Nova Studio. It is a local VSIX, not a Marketplace listing.

**[Download nova-language-0.1.0.vsix](https://github.com/jd4rider/nova/releases/download/v0.1.0/nova-language-0.1.0.vsix)** (309 KB)

Install it from the terminal or with **Extensions → … → Install from VSIX…**:

```sh
code --install-extension nova-language-0.1.0.vsix
```

The extension ID is `jd4rider.nova-language`. Syntax highlighting works without the compiler. Diagnostics, completion, hover, definitions, symbols and formatting require the `nova` CLI so the extension can launch `nova lsp`:

```sh
brew install jd4rider/tap/nova
```

If VS Code was launched from the GUI and cannot see your Homebrew path, set **Nova: Server Path** (`nova.serverPath`) to the absolute binary path. The extension has a **Nova: Restart Language Server** command.

### Build the extension from source

```sh
cd editors/vscode
npm ci --no-audit --no-fund
npm run typecheck
npm run package
code --install-extension nova-language-0.1.0.vsix
```

The language server uses full-document synchronization and single-file indexing. The extension does not bundle the compiler, debugger, test runner or AI features. It is not published to the VS Code Marketplace or Open VSX, and automated Extension Host interaction tests are not included yet. See [`editors/vscode/README.md`](editors/vscode/README.md) for details.

## Install from source

Requirements:

- The checked-in Nova bootstrap (`bootstrap/nova`)
- Clang/Apple Clang on `PATH`
- Node 20+ only for Studio

```sh
git clone https://github.com/jd4rider/nova.git
cd nova
(cd examples/nova-tool && ../../bootstrap/nova build)
export PATH="$PWD/bootstrap:$PATH"
nova --version
nova doctor
```

Compile a project:

```sh
nova new hello
cd hello
nova run
nova test
```

Build Studio from source:

```sh
cd ../editor
npm ci --no-audit --no-fund
npm run typecheck
npm run build
NOVA_BIN="$PWD/../bootstrap/nova" npm run dev
```

Build installers locally:

```sh
# macOS arm64 DMG + ZIP
CSC_IDENTITY_AUTO_DISCOVERY=false npm run dist:mac

# Windows x64 NSIS EXE (cross-builds on macOS; no native PTY module)
npm run dist:win
```

Artifacts appear under `editor/release/`. The manual packaging workflow (`.github/workflows/release.yml`) builds the same set and uploads it as a workflow artifact; publishing a GitHub release remains an explicit release-owner action so tags and Homebrew checksums stay in sync.

## Verify a download

Every release includes `SHA256SUMS`.

```sh
shasum -a 256 -c SHA256SUMS
# Windows PowerShell:
Get-FileHash .\Nova-Studio-0.1.0-x64-setup.exe -Algorithm SHA256
```

Current preview hashes:

```text
4a89c3fed642b1f6e80474cc6f60970ed606e9dacae8c0f5ee99ef9c8c7dae91  Nova-Studio-0.1.0-arm64.dmg
4336156c5ab8c8c492cfcab4657e9b8855b924f74fb7807466c8a6f8d35bab92  Nova-Studio-0.1.0-arm64.zip
72db666b7db6d41ea1ffae6e6cd91e27d658bfbf4e4d97c3896a76fa01dec0b4  Nova-Studio-0.1.0-x64-setup.exe
03ad1c66644b90837ce5b44fb9fbb375ae7164d4be28851d041bdea0f367c067  nova-0.1.0-aarch64-apple-darwin.tar.gz
4ac85913627459c5dc9a10dcfbd40f09487cf59ed9069a521e3204cd13f4381a  nova-language-0.1.0.vsix
```

The Windows executable and macOS app are **not Authenticode/Developer ID signed**. The macOS app does carry a valid ad-hoc bundle signature, which is what keeps macOS from calling it damaged; that is not notarization. Do not treat checksums as a substitute for code signing.

## Uninstall

```sh
# Homebrew
brew uninstall --cask nova-studio
brew uninstall nova

# Direct DMG
rm -rf "/Applications/Nova Studio.app"

# VS Code extension
code --uninstall-extension jd4rider.nova-language
```

Zap Homebrew-managed preferences with `brew uninstall --zap --cask nova-studio`.

## Read next

- [Getting started](https://jd4rider.github.io/nova/getting-started/installation/)
- [Nova Studio guide](https://jd4rider.github.io/nova/studio/overview/)
- [VS Code extension](https://jd4rider.github.io/nova/toolchain/vscode/)
- [Status and limitations](https://jd4rider.github.io/nova/status/)

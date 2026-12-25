---
title: Install Nova
description: Install the verified self-hosted Nova CLI preview on Apple Silicon, verify the archive checksum, or choose the separate older Nova Studio and Homebrew builds.
---

Nova has two distinct public installation paths:

- **Self-hosted CLI prerelease:** `v0.3.0-preview.1` is a separately verified native compiler archive for Apple Silicon macOS. It does not replace Nova Studio or the default `nova` command.
- **Older default channel:** the Homebrew CLI formula and Studio cask still pin `v0.1.0`. Existing direct installers and VSIX are `v0.2.0` preview assets; the Windows Studio installer was cross-built, not launched on a Windows host.

## Self-hosted CLI preview

The [Apple Silicon CLI prerelease](https://github.com/jd4rider/nova/releases/tag/v0.3.0-preview.1) was built by the Nova bootstrap without the old Rust seed. Its exact archive was verified and used to compile and run a small program on a fresh macOS 15 Apple Silicon runner. See the [release verification workflow](https://github.com/jd4rider/nova/actions/runs/50200484358). Native compilation still needs Apple Clang from the Xcode Command Line Tools and the bundled runtime.

### Homebrew (separate command)

The [opt-in preview formula](https://github.com/jd4rider/homebrew-tap/blob/main/Formula/nova-preview.rb) targets Apple Silicon and macOS Sequoia (15) or newer. It keeps the existing `nova` command and Studio unchanged.

```sh
brew install jd4rider/tap/nova-preview
nova-preview --version
```

If Apple Clang is missing, install the Xcode Command Line Tools with `xcode-select --install`.

### Direct archive

1. Download [the CLI archive](https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/nova-0.3.0-preview.1-aarch64-apple-darwin.tar.gz) and [SHA256SUMS](https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/SHA256SUMS) into the same directory.
2. Verify the checksum, then extract the archive and check the version:

```sh
shasum -a 256 -c SHA256SUMS
tar -xzf nova-0.3.0-preview.1-aarch64-apple-darwin.tar.gz
cd nova-0.3.0-preview.1-aarch64-apple-darwin
./nova --version
```

Keep the `runtime/` directory beside the extracted `nova` binary. A checksum confirms file integrity, not developer signing or notarization.

### The exact first program

Save this source as `hello.nova`:

```nova title="hello.nova"
import std.io { println }
fn main() {
    println("Hello from Nova")
}
```

From its directory, run the following if you installed the preview formula:

```sh
nova-preview build hello.nova hello
./hello
```

With the extracted archive, use `./nova build hello.nova hello` from the archive directory (or use the absolute path to the extracted `nova` executable). The verified output is:

```text
Hello from Nova
```

This is the specific build-and-run smoke test for the prerelease, not a claim that every feature or platform is complete. The [Playground](../../playground/) is a separate browser check/format experience using an older WebAssembly checker snapshot; it does not execute programs.

## Older default Homebrew: Studio + language

The default tap still installs the older v0.1.0 compiler and Studio together; it is not the self-hosted CLI preview:

```sh
brew install --cask jd4rider/tap/nova-studio
nova --version
open -a "Nova Studio"
```

The cask depends on `jd4rider/tap/nova`, so the language is installed automatically. If Homebrew asks you to trust the tap, run `brew trust jd4rider/tap`. For the language alone:

```sh
brew install jd4rider/tap/nova
```

Nova invokes Clang to link native programs; install the Xcode Command Line Tools if needed (`xcode-select --install`).

## Older v0.2.0 direct installers

- [Nova Studio macOS arm64 DMG](https://github.com/jd4rider/nova/releases/download/v0.2.0/Nova-Studio-0.2.0-arm64.dmg) — drag to Applications.
- [Nova Studio Windows x64 EXE](https://github.com/jd4rider/nova/releases/download/v0.2.0/Nova-Studio-0.2.0-x64-setup.exe) — NSIS installer.
- [macOS CLI archive](https://github.com/jd4rider/nova/releases/download/v0.2.0/nova-0.2.0-aarch64-apple-darwin.tar.gz).
- [VS Code extension VSIX](https://github.com/jd4rider/nova/releases/download/v0.2.0/nova-language-0.2.0.vsix) — syntax highlighting and LSP client.
- [SHA-256 checksums](https://github.com/jd4rider/nova/releases/download/v0.2.0/SHA256SUMS).

The DMG installs Studio only. The Windows installer does not bundle the language. Use Homebrew or build the CLI from source. The apps are unsigned; macOS may require right-click → Open and Windows SmartScreen may require More info → Run anyway.

## VS Code extension

Prefer Visual Studio Code? Install the local VSIX instead of Studio:

```sh
code --install-extension nova-language-0.2.0.vsix
```

Or open **Extensions → … → Install from VSIX…**. The extension provides `.nova` syntax highlighting and, when the `nova` CLI is installed, diagnostics, completion, hover, definitions, symbols and formatting through `nova lsp`. It does not bundle the compiler.

If VS Code cannot find `nova`, set `nova.serverPath` to the binary's absolute path. The extension is an unsigned VSIX, is not on the VS Code Marketplace or Open VSX, and has no automated Extension Host test yet. See [VS Code extension](../../toolchain/vscode/) for details.

## Requirements

- The checked-in Nova bootstrap (`bootstrap/nova`) for source builds
- Clang or Apple Clang on `PATH` (tested with Apple clang 21)
- Node.js 20+ and npm only if you want to build Nova Studio, the VS Code extension or the website
- macOS arm64 for the verified native path; Intel Mac, Linux and Windows native compilation are not verified end to end

You do **not** need a system LLVM installation. Nova emits textual LLVM IR and asks the host Clang to optimize, verify and link it. The backend tradeoff is recorded in ADR `0003-llvm-backend.md` in the repository.

The compiler, formatter, diagnostics, language server and package manager
(Nova Boxes) are Nova programs under `libraries/`; `bootstrap/nova` is the
checked-in Nova-built bootstrap compiler. See
[Compiler pipeline](../../internals/compiler/) for the pipeline.

## Build from source

```sh
git clone https://github.com/jd4rider/nova.git
cd nova
(cd examples/nova-tool && ../../bootstrap/nova build)
export PATH="$PWD/bootstrap:$PATH"
nova --version
nova doctor
```

The source is public at <https://github.com/jd4rider/nova>. `nova doctor` is the authoritative check for the compiler, Clang, runtime ABI and language server.

## Verify the compiler

```sh
nova new hello
cd hello
nova run
nova test
nova fmt --check
```

`nova run` should print `Hello, Nova!`. If it does not, read [Troubleshooting](../troubleshooting/).

## Build Nova Studio

```sh
cd editor
npm install --cache /tmp/nova-npm-cache
npm run typecheck
npm run build
NOVA_BIN="$PWD/../bootstrap/nova" npm run dev
```

If npm blocks Electron's postinstall script, run `node node_modules/electron/install.js` and `node node_modules/esbuild/install.js` manually. `node-pty` is optional; without it the terminal runs in pipe mode, and FreeBuff's terminal remains unavailable because it requires a TTY.

macOS and Windows Studio installers are published as unsigned preview artifacts. The VS Code extension is built from `editors/vscode`:

```sh
cd editors/vscode
npm ci --no-audit --no-fund
npm run package
```

There is no signed/notarized build, Intel Mac build, Linux desktop package, bundled Windows CLI or Marketplace extension yet.

## Next

- [Hello, world](../hello-world/)
- [Your first project](../first-project/)
- [Language tour](../../language/tour/)

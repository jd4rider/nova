export const siteName = 'Nova'
export const siteDescription =
  'Nova is a statically typed, native-compiled programming language. Try the verified self-hosted Apple Silicon CLI preview, explore the language docs or check and format examples in the browser.'

export const links = {
  github: import.meta.env.PUBLIC_GITHUB_URL ?? 'https://github.com/jd4rider/nova',
  releases: import.meta.env.PUBLIC_RELEASES_URL ?? 'https://github.com/jd4rider/nova/releases',
  version: 'v0.2.0 preview',
  node: '26.13.0 / 22 CI',
  platform: 'macOS arm64 (tested)'
} as const

// This is the separately published CLI-only prerelease, not the default
// Homebrew formula, Nova Studio, or the older direct installers.
export const cliPreview = {
  version: 'v0.3.0-preview.1',
  command: 'nova-preview',
  platform: 'Apple Silicon · macOS 15',
  release: 'https://github.com/jd4rider/nova/releases/tag/v0.3.0-preview.1',
  archive: 'https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/nova-0.3.0-preview.1-aarch64-apple-darwin.tar.gz',
  checksums: 'https://github.com/jd4rider/nova/releases/download/v0.3.0-preview.1/SHA256SUMS',
  verification: 'https://github.com/jd4rider/nova/actions/runs/50200484358',
  source: 'https://github.com/jd4rider/nova/tree/c91159fb79dea28c0131fcd57d2dd3fefb08929b',
  formula: 'https://github.com/jd4rider/homebrew-tap/blob/main/Formula/nova-preview.rb',
  hello: 'import std.io { println }\nfn main() {\n    println("Hello from Nova")\n}'
} as const

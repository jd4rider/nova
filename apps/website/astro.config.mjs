import { defineConfig } from 'astro/config'
import starlight from '@astrojs/starlight'
import sitemap from '@astrojs/sitemap'
import { readFileSync } from 'node:fs'
import { pageviewIntegration } from './scripts/pageview-integration.mjs'

const rawBase = process.env.BASE_PATH ?? '/'
const base = rawBase === '/' ? '/' : `/${rawBase.replace(/^\/+|\/+$/g, '')}`
const site = process.env.SITE_URL ?? 'http://localhost:4321'
const github = process.env.PUBLIC_GITHUB_URL ?? 'https://github.com/jd4rider/nova'
const shareImage = new URL(`${base === '/' ? '' : base}/og.png`, site).href
const shareAlt = 'Nova — a statically typed, native-compiled language with a self-hosted Apple Silicon CLI preview and a real Hello from Nova source example.'
const novaGrammar = JSON.parse(
  readFileSync(new URL('../../grammar/nova.tmLanguage.json', import.meta.url), 'utf8')
)

export default defineConfig({
  site,
  base,
  trailingSlash: 'always',
  markdown: {
    shikiConfig: {
      themes: { light: 'gruvbox-light-medium', dark: 'gruvbox-dark-hard' },
      langs: [{ ...novaGrammar, name: 'nova' }],
      wrap: true
    }
  },
  integrations: [
    starlight({
      title: 'Nova',
      description:
        'A statically typed, native-compiled language with a verified self-hosted Apple Silicon CLI preview.',
      head: [
        { tag: 'meta', attrs: { property: 'og:image', content: shareImage } },
        { tag: 'meta', attrs: { property: 'og:image:type', content: 'image/png' } },
        { tag: 'meta', attrs: { property: 'og:image:width', content: '1200' } },
        { tag: 'meta', attrs: { property: 'og:image:height', content: '630' } },
        { tag: 'meta', attrs: { property: 'og:image:alt', content: shareAlt } },
        { tag: 'meta', attrs: { name: 'twitter:image', content: shareImage } },
        { tag: 'meta', attrs: { name: 'twitter:image:alt', content: shareAlt } }
      ],
      favicon: '/favicon.svg',
      disable404Route: true,
      customCss: ['./src/styles/starlight.css'],
      social: [{ icon: 'github', label: 'GitHub', href: github }],
      expressiveCode: {
        shiki: { langs: [{ ...novaGrammar, name: 'nova' }] }
      },
      sidebar: [
        { label: 'Getting started', items: [{ slug: 'getting-started/installation' }, { slug: 'getting-started/hello-world' }, { slug: 'getting-started/first-project' }, { slug: 'getting-started/troubleshooting' }] },
        { label: 'Language', items: [{ slug: 'language/tour' }, { slug: 'language/reference' }, { slug: 'language/memory' }] },
        { label: 'Standard library', items: [{ slug: 'stdlib' }] },
        { label: 'Libraries', items: [{ slug: 'libraries/tui' }, { slug: 'libraries/gui' }, { slug: 'libraries/web' }, { slug: 'libraries/templating' }, { slug: 'libraries/wasm' }, { slug: 'libraries/game' }] },
        { label: 'Toolchain', items: [{ slug: 'toolchain/cli' }, { slug: 'toolchain/projects' }, { slug: 'toolchain/lsp' }, { slug: 'toolchain/vscode' }, { slug: 'toolchain/playground' }] },
        { label: 'Nova Studio', items: [{ slug: 'studio/overview' }, { slug: 'studio/nova-studio' }, { slug: 'studio/shortcuts' }, { slug: 'studio/vim' }, { slug: 'studio/plugins' }, { slug: 'studio/freebuff' }] },
        { label: 'Apps', items: [{ slug: 'apps/nova-term' }, { slug: 'apps/nova-writer' }, { slug: 'apps/engine-studio' }, { slug: 'apps/novacraft' }] },
        { label: 'Internals', items: [{ slug: 'internals/compiler' }, { slug: 'internals/runtime' }] },
        { label: 'Project', items: [{ slug: 'status' }, { slug: 'contributing' }, { slug: 'cookbook' }, { slug: 'website' }] }
      ]
    }),
    sitemap(),
    ...(site === 'https://jd4rider.github.io' && base === '/nova' ? [pageviewIntegration()] : [])
  ]
})

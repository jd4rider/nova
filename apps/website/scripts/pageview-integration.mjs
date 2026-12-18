import { opendir, readFile, writeFile } from 'node:fs/promises'

// Apply after Starlight has built both its own docs and Nova’s custom pages.
// Intentionally disabled outside the production domain and project path.
export function pageviewIntegration() {
  return {
    name: 'nova-pageviews',
    hooks: {
      'astro:build:done': async ({ dir }) => {
        const walk = async (folder) => {
          for await (const child of await opendir(folder)) {
            const url = new URL(encodeURIComponent(child.name) + (child.isDirectory() ? '/' : ''), folder)
            if (child.isDirectory()) await walk(url)
            else if (child.name === 'index.html') {
              const html = await readFile(url, 'utf8')
              if (html.includes('</body>')) {
                const script = '<script defer src="/nova/nova-pageviews.js"></script>'
                await writeFile(url, html.replace('</body>', () => script + '</body>'))
              }
            }
          }
        }
        await walk(dir)
      },
    },
  }
}

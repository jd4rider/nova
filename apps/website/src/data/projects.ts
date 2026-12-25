export type Project = {
  /** Stable key used for the dot buttons and aria ids. */
  slug: string
  name: string
  kicker: string
  blurb: string
  /** Short, factual evidence line shown under the blurb. */
  meta: string
  href: string
  /** Screenshot under public/images. Omit to render a drawn plate. */
  image?: string
  alt?: string
  /** Two-character mark used when there is no screenshot. */
  glyph: string
  tone: 'yellow' | 'green' | 'blue' | 'orange' | 'purple'
  status: string
}

export const projects: Project[] = [
  {
    slug: 'novacraft',
    name: 'NovaCraft',
    kicker: 'First 3D game in pure Nova',
    blurb:
      'A voxel sandbox with a title menu, procedural and flat worlds, captured-mouse look, mining and building, first-person arms and crafting. The simulation, world format, menu layer and mesher are Nova; the Metal host only draws the vertex arena it is handed.',
    meta: '25 chunks · 450k vertices · 20 tests · installed as NovaCraft.app',
    href: 'apps/novacraft/',
    image: 'images/novacraft.jpg',
    alt: 'NovaCraft first-person view over a terraced hillside, ocean and sky with the hotbar and debug overlay',
    glyph: 'NC',
    tone: 'green',
    status: 'Vertical slice'
  },
  {
    slug: 'nova-term',
    name: 'Nova Terminal',
    kicker: 'A terminal in Nova, not a wrapper',
    blurb:
      'Owns the pty lifecycle, the VT parser and every cell it draws: real tabs, Powerline prompts, selection and a command palette. Type into it and the composed text goes straight to the shell.',
    meta: '25 scripted assertions · live typing verified · installed app',
    href: 'apps/nova-term/',
    image: 'images/nova-term.png',
    alt: 'Nova Terminal running a zsh prompt with Powerline segments, one tab and a status bar',
    glyph: 'NT',
    tone: 'yellow',
    status: 'Installed test build'
  },
  {
    slug: 'nova-writer',
    name: 'Nova Writer',
    kicker: 'A native document editor',
    blurb:
      'A focused writing surface drawn by nova-gui: styled text, find and replace, document state and a real save path, all in Nova with no web view in the loop.',
    meta: 'Editable documents · keyboard-first · signed app bundle',
    href: 'apps/nova-writer/',
    image: 'images/nova-writer.png',
    alt: 'Nova Writer showing a document with styled headings in a native window',
    glyph: 'NW',
    tone: 'purple',
    status: 'Installed test build'
  },
  {
    slug: 'engine-studio',
    name: 'Nova Engine Studio',
    kicker: 'The editor shell for Nova Engine',
    blurb:
      'Scenes as tabs, a live World shared by hierarchy, inspector and console, an offscreen Metal viewport, gizmos with grouped undo and a NovaScript view that compiles as you type.',
    meta: 'Scene save/open · 2D workspace · signed 0.9.0 build',
    href: 'apps/engine-studio/',
    glyph: '3D',
    tone: 'blue',
    status: 'Phase 0'
  },
  {
    slug: 'nova-browser',
    name: 'Nova Browser',
    kicker: 'A browsing shell built on Nova',
    blurb:
      'A native window, navigation model and page surface without embedding another application runtime as the product. Its limits are written down next to what works.',
    meta: 'Navigation model · documented limits · macOS arm64',
    href: 'browser',
    glyph: '◉',
    tone: 'orange',
    status: 'Early'
  }
]

# NovaCraft continuation ledger

Durable state for NovaCraft, the first 3D game written in pure Nova. Read this
before touching the project; update it before ending a session.

- Game: `games/novacraft/` (app, tests, atlas tool, install script)
- Reusable voxel core: `libraries/nova-voxel/` (candidate Box: `nova-voxel`)
- Host additions: `runtime/metal.m` + `libraries/nova-render/src/metal.nova`
- Installed for owner testing as `/Applications/NovaCraft.app`
- Showcase: `apps/website/src/content/docs/apps/novacraft.mdx`

## How to resume

1. Read `STATE.md`, then `TASKS.md`, `DECISIONS.md`, `BLOCKERS.md`,
   `EVIDENCE.md`.
2. `git status` and `git log --oneline -3`; preserve unrelated working-tree
   changes (website, browser, supabase).
3. Re-run the smoke checks named in `STATE.md` before editing.
4. Pick the highest-priority READY slice and implement it. `keep going` means
   resume, not replan.

## Non-negotiables

- All new executable game, tool, server and test code is Nova. No NovaScript,
  JS/TS, Rust, Python, C#, Lua for game or tool logic.
- Blender is used only as an external authoring app (no Python add-ons).
- No other game engine, no Minecraft assets or code, no hidden alternate
  runtime; no Rust/Cargo for normal builds.
- New non-Nova shader source requires a recorded exception and approval.
- Evidence over claims: every status in `TASKS.md` points at a command and its
  actual output in `EVIDENCE.md`.

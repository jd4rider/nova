# NovaCraft blockers

No hard blockers. Deferred items that look like blockers but are not:

- **Greedy meshing** waits on a texture-array/UV-repeat sampling decision that
  would add shader source. The fog exception (D25) covers only the fog uniform
  and varying, so merging quads would need its own approval (D9). Culled meshing
  is used meanwhile.
- **Fog** is no longer blocked: D25 records the owner-approved shader exception
  and the fixed fragment shader shipped in 0.3.7.
- **Mouse lock** would need a cursor-capture host call; drag-look is the current
  behaviour and is good enough for the slice.
- **Blender assets** need the owner's Blender install and authored `.blend`
  files; the pipeline is otherwise ready (NC-07).

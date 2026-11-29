# NovaCraft blockers

No hard blockers. Deferred items that look like blockers but are not:

- **Greedy meshing** waits on a texture-array/UV-repeat sampling decision that
  would add shader source and therefore needs an owner-approved exception
  (D9). Culled meshing is used meanwhile.
- **Mouse lock** would need a cursor-capture host call; drag-look is the current
  behaviour and is good enough for the slice.
- **Blender assets** need the owner's Blender install and authored `.blend`
  files; the pipeline is otherwise ready (NC-07).

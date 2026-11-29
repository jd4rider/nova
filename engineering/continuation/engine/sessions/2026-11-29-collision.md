# 2026-11-29 — Dynamic pairs and a bounded test driver (ENG-05.004, ENG-X.005)

Starting point: `world_tick` swept every dynamic body against static tiles and
ignored the other dynamic bodies, so two balls passed through each other. The
engine suite also could not be run in one command: `nova test` died with exit
137 late in the driver loop.

1. **Pair resolver.** `collide.nova` gained `Pair2D` and `bbox_pair`. It
   measures the overlap on both axes, takes the shallower one as the normal,
   moves each body out by half the penetration (the odd unit goes to `b`, which
   makes the pair end exactly touching), and applies an equal-mass impulse with
   the smaller of the two restitutions. Closed-form checks: 100% restitution
   swaps 2/-1, 0% merges both at 1, and a pair already moving apart is separated
   without changing velocities so a bounce cannot reverse itself.

2. **One pass in the tick.** `world_tick` resolves pairs in slot order after the
   per-entity static pass has placed both bodies; nothing else in the tick
   changed, so a scene with one dynamic body (the tilemap ball) and a scene with
   none take exactly the previous path. Tests:
   `::dynamic_pair_separates_and_exchanges` and
   `::dynamic_bodies_bounce_off_each_other`.

3. **Snag: the test driver was killed, not flaky.** The first full run ended in
   `Killed: 9` after the last test printed `ok`. Sampling the driver's RSS
   showed a peak of 6,278 MB: it compiled every test into one address space and
   the compiler retains a large arena per build. A single filtered test already
   peaked at 1.25 GB, and the growth is cumulative, so the 55-test suite crossed
   the OS limit before the summary — which earlier sessions had recorded as an
   unexplained flake.

4. **Fix.** `nt_test_command` now re-executes itself once per test
   (`nova test --one <file> <name> <index>`) and the parent never expands,
   compiles or links anything; each AST and IR dies with its child. Filtered
   runs still build in place. Driver peak RSS is now 8-9 MB.

5. **Acceptance.** Unfiltered `nova test` in `examples/engine-lab` reports
   `55 passed, 0 failed` on four consecutive runs; `codegen.sh` reports
   `passed 264, failed 0`; the physics suite stays at 22/0.

Limits: the pair impulse is equal-mass (scale is not mass), there is no
rotation or friction, pairs are resolved once per tick so a chain is not
iterated to a solution, and a body separated by its partner can be pushed back
into a wall for one tick. The compiler's per-build arena is still large; the
driver only stops it from accumulating.

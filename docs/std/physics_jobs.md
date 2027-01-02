# Physics workers

`use std.physics_jobs` loads [physics](physics.md) and [jobs](jobs.md).
See [Scaling mixed worlds](physics.md#scaling-mixed-worlds) for a runnable
example and the scale benchmark.

1. Reserve the solver and call `solver.accelerate(pair_capacity, padding)`.
2. Open a persistent pool with `pool := jobs_open[*PhysicsBatch](4)`.
   The limit includes the caller. Read `pool.lanes` for the actual count.
3. Attach it with `solver.physics_workers(pool)`. Each step waits for its
   own workers. Keep all shared arrays and geometry alive until it returns.
4. Detach with `solver.physics_workers(nil)` before reusing the solver
   without the pool. Call `jobs_close(pool)` before releasing its arena.

A pool has one owner. Solvers can share it across successive steps.
Avoid nested dispatch on the same pool. The solver owns the temporary
`PhysicsBatch` and calls `solve_physics_range` through the adapter.
Keep batch pointers inside that synchronous call.

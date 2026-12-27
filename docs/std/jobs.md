# std.jobs

Reuse a fixed team of threads across synchronous passes. The owner runs lane
zero. Call `jobs_open[C](limit)` once outside the frame loop. The requested
limit includes the caller and is capped at the number of logical CPUs. The
actual count is `pool.lanes`. Failed worker creation reduces it, down to a
serial implementation when there are no workers. A limit of one forces serial
execution.

```marvin
use std.jobs

fn square(data: []i64, lane: i64, start: i64, end: i64) {
    for i in start..end { data[i] = i * i }
}

fn main() {
    pool := jobs_open[[]i64](8)
    defer { jobs_close(pool) }
    data := alloc[i64](10003)
    parallel_for(pool, len(data), 64, data, square)
    print(data[10002])
}
```

- `parallel_for(pool, count, grain, ctx, task)` covers `0..count` once with
  dynamically claimed half-open ranges. The last may be shorter than
  `grain`. Count must be nonnegative and grain positive. An empty range
  invokes nothing.
- `parallel_lanes(pool, ctx, task)` calls each lane exactly once with
  `task(ctx, lane, lane, lane + 1)`. Use this for private depth buffers.
- Both calls wait for completion. The next pass can read the previous
  pass's output. During a pass, use disjoint writes or synchronization.
  There is no ordering guarantee between ranges.
- The context is copied by value. Slices and pointers share their backing
  data. Preallocate outputs in the owning thread. Each lane, including the
  caller, releases scratch allocations at the end of its pass.
- Use one owner per pool. Do not dispatch or close the same pool from its
  own callback. Call `jobs_close(pool)` before releasing the arena that
  holds the pool. It joins the workers and frees their regions.

The lower-level [thread API](os.md) remains available for independent jobs.

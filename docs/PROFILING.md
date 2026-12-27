# Profiling native programs

Run a program with per-function timings. Arguments after `--` go to the program.

```sh
./build/marvin profile game.marv -- --preview
./build/marvin profile game.marv --filter shadeBand -o /tmp/game-profile -- --preview
```

The command builds a separate executable (by default `game.profile` on Linux),
runs it and returns its exit status. The program keeps its stdout. After
`main` returns, the profiler writes a report to stderr, sorted by self time.

- **calls** counts invocations that returned, including recursive calls.
- **total ms** sums elapsed time from entry to return, including deferred work,
  waits and calls to other functions. Recursive totals count nested time repeatedly.
- **self ms** subtracts time spent in instrumented child calls on the same thread.
  Calls outside the filter are included in the nearest measured caller's self time.

Times add across threads and can exceed the program's wall time. Join workers
before returning from `main` to include their completed work. A direct `exit`,
panic or forced termination bypasses the report.

Marvin instruments named top-level functions in your source files. Standard
library functions, foreign declarations and anonymous functions have no separate
rows. Generic instances share a row. An empty table means no measured function
returned. Use a case-sensitive name substring with `--filter` to narrow the
measurement. Each measured call reads the clock twice and updates shared counters.
For a renderer, measure a frame or a band of scanlines before measuring a per-pixel
helper. Check frame rates separately with a normal build.

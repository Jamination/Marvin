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

## Whole-program benchmarks

```sh
./build/marvin bench examples/storage.marv --runs 9 --save sparks
./build/marvin bench examples/storage.marv --runs 9 --compare sparks --limit-pct 10
```

Supply a source file or use a project entry from `marvin.toml`. The command
builds a separate native executable once, warms it up once, then times an odd
number of fresh processes (3 to 999, default 9). Arguments after `--` reach
every invocation. Only benchmark repeatable, terminating programs. Each run
includes startup, I/O and teardown. Repeat short kernels inside the workload
so startup costs are small, and check results there. Child output is inherited.

The report on stderr gives the median, minimum and maximum in nanoseconds.
`--save NAME` writes or replaces `.marvin-bench/NAME.txt` in the working
directory after successful runs. Use letters, digits, underscores and hyphens.
`--compare NAME` checks the entry path, platform, CPU level, optimisation,
memory counting, unchecked mode, defines and arguments. Use the same machine
and workload. The tool cannot detect background load or changes to input files.

A median more than `--limit-pct` percent slower than the saved median (default
10) reports a regression and exits 2. Success exits 0. A missing or mismatched
baseline or failed workload exits 1. Invalid command syntax also exits 2.
For per-thread traffic budgets see [memory counters](std/mem.md#allocation-and-copy-counters).

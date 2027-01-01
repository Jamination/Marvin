# Game loop benchmarks

Run from the repository root on Linux x86-64 with Python 3 and Clang installed.

```sh
./build.sh
python3 bench/game/run.py --runs 9
./build/marvin build bench/game/kernels.marv --cpu native --report-vectorization -o /tmp/game-kernels
```

Pass `--baseline /path/to/older/marvin` to include another compiler.
The runner rotates starting order, discards one warmup per build, checks all
five output checksums on every run and reports median milliseconds. Each
program times its own loops using a monotonic clock. Startup, allocation,
initialisation and checksums are outside the timed intervals. Marvin uses
`-O2` with checks enabled. Clang uses `-O3 -ffp-contract=off` so multiply and
add round separately. The native compilers may use different instruction sets.

Each batch has 131,072 elements in separate arrays. Particle motion runs
1,000 gravity, integration and bounce steps. Its checksum is 407970006517619.
The other workloads run 256 batches each.

| Kernel | Work per element |
| --- | --- |
| collision | Squared distance test against a moving sphere and a contact value |
| transform | Affine matrix applied to a 3D position |
| skin | Blend a planar mesh vertex between two bone transforms |
| raster | Depth test and colour update for an already covered fragment |

These are CPU kernels. They exclude collision broad phase, bone hierarchy
traversal, triangle setup and GPU work. Use a frame profiler to measure a
particular game's benefit. The particle workload can also be compared with
the standalone motion example by timing the whole executable separately.

## Regression checks

Run `python3 bench/game/check.py` after building Marvin. The check rebuilds
the [reference compiler](https://github.com/Jamination/Marvin/commit/743b0dd74f6894837440f3211e8a78e745dcbb63)
from local Git history in an isolated temporary directory. Both compilers
build the current workload on this machine. Reference timings never roll
forward automatically. A new release can update `REFERENCE` in
[check.py](check.py) after reviewing both sets of measurements.

- `--baseline /path/to/marvin` uses an existing compiler supporting `--cpu`.
  Use this in shallow clones or for direct comparisons with another branch.
- `--codegen-only` checks 128-bit generic and 256-bit AVX and AVX2 loop
  decisions for every kernel. It checks generic and native output against
  fixed checksums, so it works even on machines without AVX.
- `--runs 15` increases the number of measured pairs per batch (default 9,
  minimum 7). Use `taskset -c 4` before the command to select a particular
  logical CPU. Otherwise the first allowed CPU is used.
- `--samples PATH` changes the raw TSV destination from
  `bench/bin/game-samples.tsv`. Each invocation replaces this local report.
  Values are nanoseconds except for executable size in bytes.

[budgets.tsv](budgets.tsv) sets maximum ratios for each of the generic and
native builds independently. Pass `--budgets PATH` to test different limits.
The initial limits allow 15% longer for particles, 20% for each other kernel,
10% for the geometric mean of all five durations, 25% for compiling the game
workload and 10% for the linked executable size. These are starting thresholds
for this suite. Use [frame budgets](../../docs/std/time.md#frame-budgets) for
actual frame deadlines.

After a discarded warmup, the runner alternates which compiler goes first
on a single CPU with one compiler worker. Every execution must pass all
checksums. Compile time includes compiler startup and linking. Each row shows
the two medians and the median of paired candidate/reference ratios, which
can differ from dividing the two medians.

A median over budget triggers a fresh batch with reversed starting order.
A confirmed regression requires at least three quarters of pairs over the
same limit in both batches for the same CPU mode and metric. One unusually
slow run cannot fail a timing check.

| Exit | Meaning |
| --- | --- |
| 0 | Passed, including first-batch slowdowns that cleared on retry |
| 1 | Build, code generation, configuration or correctness failure |
| 2 | Invalid command line |
| 3 | Confirmed performance regression |
| 4 | Inconclusive repeat. Rerun on an idle machine and inspect the samples. |

Linux CI runs the check and posts the comparison in the job summary. Local
`./verify.sh` runs it too, skipping only the timing comparison when the
reference commit is unavailable. The normal test suite includes deterministic
checks of the comparator and generated loop widths. To investigate a slowdown,
inspect `--report-vectorization`, compare the generated machine code and
rerun the original Clang comparison above.

## Reference run

Linux x86-64, Ryzen 5 3600, Clang 23.1.7, 1 January 2027. Median milliseconds
over nine runs after warmup. The previous compiler is Marvin commit `7a4b946`.
All five builds agreed on all five checksums.

| Kernel | Previous | Generic | Native | Clang x86-64 | Clang native |
| --- | ---: | ---: | ---: | ---: | ---: |
| Particles | 169.165 | 43.195 | 20.696 | 39.988 | 17.940 |
| Collision | 11.794 | 11.827 | 6.416 | 9.556 | 5.637 |
| Transform | 16.666 | 16.689 | 12.598 | 14.683 | 9.146 |
| Skin | 17.222 | 17.297 | 12.811 | 15.098 | 9.096 |
| Raster | 43.345 | 13.384 | 8.603 | 27.971 | 43.340 |

The largest portable gains are in the two loops with paired conditional
stores. Native code improves all five on this CPU. Transform and skin still
take about 38% and 41% longer than Clang native. The raster result is sensitive
to the particular depth pattern and compiler decisions. Treat these numbers
as a starting point for investigating these specific loops.

A repeat on logical CPU 4 with `taskset -c 4 python3 bench/game/run.py --runs 15`
and the same baseline gave the following medians in milliseconds.

| Kernel | Previous | Generic | Native | Clang x86-64 | Clang native |
| --- | ---: | ---: | ---: | ---: | ---: |
| Particles | 169.394 | 43.490 | 21.040 | 40.678 | 18.008 |
| Collision | 11.876 | 11.968 | 6.667 | 9.957 | 5.567 |
| Transform | 16.679 | 16.758 | 12.731 | 14.985 | 8.956 |
| Skin | 17.281 | 17.343 | 12.829 | 15.304 | 9.089 |
| Raster | 43.500 | 12.443 | 8.665 | 27.943 | 42.969 |

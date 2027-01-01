# CPU targeting and loop vectorisation

An ordinary build keeps Marvin's existing target baseline. On x86-64, use
`--cpu` to allow wider instructions in optimised loops.

| Option | Behaviour |
| --- | --- |
| `--cpu generic` | Default. SSE2 on x86-64. Also valid on other targets with their usual baseline. |
| `--cpu avx` | Allow eight f32 or four f64 lanes per vector. |
| `--cpu avx2` | Also allow eight 32-bit integer lanes for supported operations. |
| `--cpu native` | Choose the highest of these levels reported by the x86-64 build host. |

Linux checks the flags shared by the processors listed in `/proc/cpuinfo`.
Windows queries processor features through the OS. Missing information falls
back to generic. A cross-build using `native` still describes the build host.
The compiler rejects non-generic levels for ARM64 and WebAssembly targets.

**Use the default for general distribution.** The selected level is a build-time
permission. There is no CPU dispatch in the executable. Running a specialised
binary on an older machine can cause an illegal instruction fault. The public
vector types, function calling conventions and file layouts stay the same.

## Inspect a loop

```sh
./build/marvin build bench/game/kernels.marv --cpu avx2 --report-vectorization -o /tmp/kernels
```

The report goes to stderr. Look for the function name and source line in a
message like `particles b1: vectorized 256 bits, 8 iterations, 3 alias guards`.
Eight iterations means the number of scalar iterations per trip through the
vector loop. A 128-bit loop can also handle eight floats by using two vectors.
Alias guards check the distance between accesses at runtime. If vectorising
would change which values are read, the scalar loop runs instead. It also
handles remaining elements at the end.

The report covers loops the optimiser considers. Inlining, cloning and
multiple optimisation passes can produce several entries for one line.
At `-O0` the vectoriser is disabled. Use `--emit-ir` to inspect the optimised
representation and `--emit-asm` for selected machine operations before final
encoding. For exact instructions inspect the linked binary with a disassembler.

## Write loops the compiler can analyse

- Walk contiguous slices with a unit step and a loop-invariant upper bound.
- When both sides of a small conditional write the same destinations in the
  same order, Marvin can select the values and emit one set of stores. An
  intervening load may depend on one of those stores, so the branch can stay.
- Keep calls and unrelated work outside the inner loop when practical. If
  bounds checks remain, make the necessary lengths clear before entering it.
- Wider loops support floating-point arithmetic, comparisons and selects.
  AVX2 also covers 32-bit integer addition, subtraction, multiplication, bitwise
  operations, equality, signed ordering and selects. Narrow or mixed-width
  lanes, shifts and integer reductions use the existing 128-bit path when
  eligible. Ordered floating-point sums retain their evaluation order.

The compiler may choose a smaller width for short loops. Measure on real data
using the [game benchmarks](../bench/game/README.md) as a starting point.

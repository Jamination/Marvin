# Property testing

`use std.property` to check an invariant over generated inputs inside a normal
`test` block. No extra dependencies are required. Save this as `motion.marv`.

```marv
use std.property

test "speed" {
    property("speed limit", fn(c: *PropertyCase) -> bool {
        speed := c.integer(-1000, 1000)
        return speed < 42
    })
}
```

This deliberately fails. Run `marvin test motion.marv --seed 1`. The second
case produces `1000`. The shrinker finds that `42` still fails the check and
prints a replay command. To run just that input and its shrink attempts, use

```sh
marvin test motion.marv --filter speed --seed 2 --cases 1 --shrinks 512
```

The seed selects the original generated case. To keep a regression test even
if the generator changes, put the reduced input in an ordinary test block.

## Generating data

Draw inputs in the predicate. Compose the methods to construct your own
structs and dependent ranges. For example, generate a slice first and then
draw an offset with `c.integer(0, len(xs))`. Bounds are **inclusive**.

| Method on `*PropertyCase` | Result |
| --- | --- |
| `integer(lo, hi)` | An `i64` with extra weight on endpoints and the value nearest zero. The full signed domain is supported. |
| `boolean()` | A boolean, shrinking towards false. |
| `real(lo, hi)` | A finite `f32`. Mixes ordinary values and bit patterns, including small magnitudes. Signed zeros are combined. |
| `choose(options)` | An element from a nonempty slice. The report shows its zero-based index. Put the simplest option first. |
| `integers(limit, lo, hi)` | A mutable `[]i64` containing 0 to `limit` values. |
| `bytes(limit)` | A mutable `[]u8` containing 0 to `limit` bytes. |
| `ascii(limit)` | A `str` of 0 to `limit` printable ASCII characters, including spaces. |

A case supports 4,096 draws. A sequence consumes one draw for its length
and one for each element. Keep every possible execution within that bound.
The internal fields of `PropertyCase` belong to the generator. Use its methods
for all randomness so the shrinker can reproduce the case.

## Writing a property

```marv
use std.property

test "sort" {
    property("sorted neighbours", fn(c: *PropertyCase) -> bool {
        xs := c.integers(128, -500, 500)
        sort(xs)
        for i in 1..len(xs) {
            if xs[i-1] > xs[i] { return false }
        }
        return true
    })
}
```

Return `false` to request shrinking. A panic, failed assertion, bounds error
or crash still fails the enclosing test through the normal test runner and
cannot be shrunk. Keep predicates deterministic and independent of earlier
calls. Generate valid data by construction. Do not use external randomness,
side effects or clocks to decide the outcome.

Each evaluation gets fresh scratch space. Generated arrays may be modified.
The report shows the inputs as drawn. References to the case, its arrays and
any allocations made during evaluation expire when the predicate returns.
Close any external resources within the predicate.

## Shrinking and replay

A failure stops generation at the first failing case. The shrinker tries
removing chunks from sequences, then reducing scalars towards zero or their
nearest legal bound. For a failing numeric threshold it bisects towards the
boundary. It repeats while it can make progress and has attempts left.
Dependent bounds are recomputed, surviving draws are clamped to their new
ranges and a changed path can shorten the trace. The result is the smallest
failure found within the budget. Global minimality and preservation of the
same underlying bug are not guaranteed. Test one invariant at a time.

| `marvin test` flag | Saved test environment | Default |
| --- | --- | ---: |
| `--seed N` | `MARVIN_TEST_SEED` | 0 |
| `--cases N` | `MARVIN_TEST_CASES` | 100 |
| `--shrinks N` | `MARVIN_TEST_SHRINKS` | 512 |

Each property starts at the same unsigned 64-bit seed and advances it by
one per case, wrapping at the maximum. Filtering or reordering tests has no
effect on the sequence. Cases must be positive. Set shrinks to zero to see
the original failure immediately. These flags apply only to `marvin test`.
The filter matches the enclosing test name.

With `--json`, the standard test summary remains on stdout. A failing property
writes a JSON object on stderr with `property`, `seed`, `replay`, `case`,
`attempts`, `reductions`, `original` and `smallest`. Use the replay string
in tools whose numbers cannot represent every 64-bit seed exactly.

## Programmatic checks

`property_config()` reads defaults and environment overrides. Pass a
`PropertyConfig{seed: 42, cases: 500, shrinks: 100}` or your edited config to
`check_property(config, predicate)` to receive a `PropertyResult` without
exiting on false. Inspect `ok` and `cases` first. On failure `seed` is the
failing seed, `attempts` counts proposed changes, `reductions` counts accepted
changes, and `original` and `smallest` are display strings in draw order.

See the [tested examples](../../tests/unit/property.marv) for a frame deadline
check and a comparison between a scalar reference and a vectorised particle
loop operating on overlapping slices.

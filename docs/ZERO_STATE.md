# Zero Is Initialised in the standard library

[ZII](PHILOSOPHY.md#zero-is-initialised-zii) asks what a caller can safely do
with a fresh value. This audit covers public data types and entry points in
the standard library. Platform implementations are grouped by their public API.
Foreign records follow their own specifications. This is a source review with
[targeted executable checks](../tests/std/zero_state.marv). It does not cover
every field combination or platform.

## Findings to address first

| Fresh value | Observed behaviour | Recommendation |
| --- | --- | --- |
| [`Rng{}`](std/rand.md) | `next_u64()` leaves all four words at zero. In `below(3)` every draw is rejected. A bounded probe timed out. | Use `rng(0)` for a deterministic seed. Add a diagnostic for invalid state before rejection loops and preserve seeded sequences. |
| [`FixedStep{}`](std/time.md#fixedstep) | `alpha()` produced NaN. Both `advance` and `alpha` divide by the step. | Use `fixed_step(hz)`. Reject a non-positive step before division, as `FrameBudget.record_ns` already does for an unset window. |
| [`FrameClock{}`](std/time.md#frameclock) | Two ticks 10 ms apart returned zero game time because the clamp is zero. | Use `frame_clock()` for the usual clamp. Preserve an explicitly chosen zero clamp for a paused simulation. |
| [`StablePool[T]{}`](std/storage.md) | A growing insert calls `reserve` with a page size of zero and divides by zero. | Use `stable_pool[T](page_size)`. Check the page size on the growth path and explain how to construct the pool. |

These observations describe the current implementation. The proposed checks
are follow-up work. The conformance test exercises supported states only.

## Usable immediately

| Area | Meaning of zero |
| --- | --- |
| [Collections](std/mem.md) | A `Vec` can grow on first push. A `SparseSet` can insert ID zero. A fixed `Pool` or `Ring` has no capacity and rejects an insert or push. |
| [Storage](std/storage.md) | `Handle{}` identifies no object. New and recycled rows start with zero bytes in every column. Initialise fields with stronger requirements before reading them. |
| [Input](std/input.md) | `Input` has no held keys, `EventQueue` is empty and `ActionMap` accepts bindings. The first action ID is **zero**. Keep that ID usable. |
| [Time](std/time.md) | A stopwatch is stopped. A timer is inactive and reports done. Use a separate flag if gameplay distinguishes never started from finished. |
| [Audio](std/audio.md) | A zero source is silent. A listener with no right vector centres the mix. A zero voice ID selects no voice. |
| [Text](std/text.md) and [assets](std/asset.md) | A fresh cursor is at end of input. An empty config returns caller-supplied fallbacks. |
| [OS](std/os.md) and [networking](std/rudp.md) | A mutex is unlocked, a condition variable is ready and launch options inherit normal behaviour. A zero link simulator is disabled. |
| [Graphics](std/window.md) | A window descriptor requests a 640×480 window. A render graph can accept its first pass. Creating the window and recording GPU work require live resources. |

## Empty or closed

A zero resource wrapper can mean “nothing acquired”. Check the operation's
contract before using it. A failed close and a harmless no-op are different.

- `File{}`, `Pipe{}` and `Socket{}` have no live descriptor. The file and
  socket close paths report error 9. Descriptor zero itself can be valid.
- `Process{}` has no shared process state. Waiting fails. Joining a never-started
  `Thread` panics. Only join successfully started workers, once each.
- Gamepad close checks connection state. `display_close` and `gpu_mesh_destroy`
  tolerate empty wrappers. Always use the appropriate teardown operation on
  a live resource before discarding it. Other copies may still alias it.

## Explicit setup to retain

| Area | Required choice or invariant |
| --- | --- |
| Memory and jobs | Supply backing storage for an arena, a positive page size to `stable_pool[T]`, a table owner for columns and worker limits to `jobs_open`. A zero stable pool can report an empty count, but growing it divides by its page size. |
| Math and geometry | Zero velocity means stationary. Use `quat_identity()` for a rotation. A zero matrix collapses points and a zero ray direction gives no direction. |
| Testing, CLI and transport | Use `property_config()` or supply a positive case count. Use `cli_new` for program metadata and `rudp_config()` for transport limits. |
| Content and audio | Check parse results before using fonts, images, GLB data or decoded streams. `mixer_new` establishes the sample format, voice storage and master gain. |
| GPU, shaders and bindings | Set up the presenter, device, resources and pipelines explicitly. Preserve native enum values and descriptor tags such as Vulkan `sType`. WebGPU descriptor omission follows its binding rules. |
| Stateful algorithms | Use the documented initialiser for each algorithm, such as `sha256_new()` for an incremental digest. |

For new APIs, document the first valid operation, test a fresh value and
test reuse after removal or reset. Never infer ownership from a numeric
index alone. Keep any change to existing ID ranges or external layouts
separate from a zero-state cleanup.

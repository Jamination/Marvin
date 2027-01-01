# Marvin roadmap

Marvin is a game-first systems language. The [design philosophy](docs/PHILOSOPHY.md)
guides what belongs in the language, the library and individual games.
This is a working plan for the development branch. See the [changelog](CHANGELOG.md)
for release status. Move completed items to the milestones below with a link
to the documentation or a runnable example.

## Before physics

The order below reflects dependencies and current priorities. Each item
describes what a programmer should be able to do when it lands.

- [ ] **Guard invalid zero states.** Address [the audit findings](docs/ZERO_STATE.md)
  for random sampling, fixed steps and stable pool growth. Test failure paths
  without adding work to valid inner loops. Preserve deliberate zero clock clamps.
- [ ] **Struct updates.** Copy an existing value with selected fields changed.
  Evaluate the source once. Keep omitted fields in ordinary literals zero.
- [ ] **Compile-time type introspection.** Inspect field names, types and
  layout at compile time. Respect visibility and avoid runtime metadata costs.
- [ ] **Generate typed columns from a struct.** Let callers choose packed storage
  at the point of use. Reuse the handle and removal semantics of
  [std.storage](docs/std/storage.md) and keep manual columns available.
- [ ] **Allocation and copy counters.** Measure counts and bytes over a frame
  or scope, including temporary allocations released inside it. Specify which
  copies are counted and let a test enforce a zero-allocation budget.
- [ ] **Project benchmarks.** Add a `marvin bench` command that records and
  compares named baselines, reports sample variation and flags regressions
  in CI. Build on the [compiler benchmark suite](bench/game/README.md).
- [ ] **Binary readers and writers.** Read and write game-defined formats with
  explicit byte order, bounded buffers and useful errors on truncated input.
  Test round trips and malformed records.

## Physics

- [ ] Start with collision queries and tests for touching, separating and
  degenerate shapes. Extend [std.geometry](docs/std/geometry.md).
- [ ] Prototype a native fixed-step rigid body simulation. Measure stability,
  memory use and frame cost on repeatable game workloads before expanding it.

## Follow up alongside game projects

- [ ] Combine recorded input, simulated time and network conditions in one
  reproducible game test. The [clock](docs/std/time.md) and [link simulator](docs/std/rudp.md)
  can already be driven separately.
- [ ] Break CPU time down by frame and phase alongside existing function and GPU timings.
- [ ] Compile shader changes in the background. Reload dependent assets safely
  and keep the last working resources if a replacement fails.
- [ ] Extend [glTF support](docs/std/gltf.md) with skinning, morph targets
  and a more complete PBR rendering example.
- [ ] Verify gamepads on physical hardware, packaged games on native Windows
  and LAN discovery between separate machines.

## Completed milestones

- [x] Native [shader compilation](docs/SHADERS.md), GPU presentation,
  [materials, meshes and live pipelines](docs/std/material.md).
- [x] [Game scaffolding and distribution](docs/PROJECTS.md), input remapping,
  positional audio and [native game workflows](docs/GAMES.md).
- [x] [CPU targeting and vectorisation](docs/CPU.md), game performance regression
  checks, [frame budgets](docs/std/time.md) and [function profiling](docs/PROFILING.md).
- [x] [Property testing](docs/std/property.md) with seeded replay and shrinking.
- [x] [Text cursors](docs/std/text.md) for custom file formats.
- [x] Generational handles, stable object pools and [explicit typed columns](examples/storage.marv).
- [x] Document Zero Is Initialised and [audit the standard library](docs/ZERO_STATE.md).

## Deliberate exclusions

- Struct field defaults. Use meaningful zero states and explicit setup functions.
- Automatic serialisation derivation or a required game data format. Games own
  their schemas and can choose the existing parsers or write their own.
- A built-in ECS, mandatory scene graph or prescribed update order. Keep storage,
  scheduling and rendering usable independently.

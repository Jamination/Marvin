# Marvin roadmap

Marvin is a game-first systems language. The [design philosophy](docs/PHILOSOPHY.md)
guides what belongs in the language, the library and individual games.
This is a working plan for the development branch. See the [changelog](CHANGELOG.md)
for release status. Move completed items to the milestones below with a link
to the documentation or a runnable example.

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

- [x] [Clock synchronisation and adaptive interpolation](docs/std/physics_net.md#adaptive-snapshot-playback)
  with host-confirmed vehicle and held object prediction in
  [Impact Hall](examples/playground/#network-play).

- [x] [Independent motion islands](docs/std/physics.md#independent-motion-islands),
  contact graph reuse and a [large-world impact benchmark](examples/physics_scale.marv).
  Impact Hall uses local sweep clocks in the warehouse and on the multiplayer host.

- [x] [Bounded adaptive physics steps](docs/std/physics.md#adaptive-steps)
  and [seeded stress tests with failure playback](examples/playground/#physics-trials).

- [x] [Networked physics](docs/std/physics_net.md) with per-peer pose deltas,
  prediction, interpolation, historical queries, control leases and selective
  replay in [four-player Impact Hall](examples/playground/#network-play).
  A [loopback test](examples/playground/network_test.marv) covers loss, delay,
  vehicle contention, disconnects and slot reuse.

- [x] [Loose octrees, quadtrees and spatial hash grids](docs/std/spatial.md)
  with incremental updates, spatial queries and a
  [2D and 3D comparison](examples/spatial.marv).

- [x] [Ragdolls and physical animation](docs/std/physics.md#ragdolls-and-physical-animation)
  with swing and twist limits, torque-limited pose drives and the
  [Impact Hall ragdoll lab](examples/playground/#ragdoll-lab).

- [x] [Four-wheel vehicles](docs/std/physics.md#vehicles) with suspension,
  combined tyre grip, steering, braking, automatic gearing and an
  [Impact Hall driving course](examples/playground/#proving-ground).

- [x] [Dynamic AABB tree and persistent pairs](docs/std/geometry.md#dynamic-aabb-tree),
  SIMD box projections, [parallel contact islands](docs/std/physics.md#scaling-mixed-worlds),
  [large-world benchmarks](examples/physics_scale.marv) and the
  [Impact Hall warehouse](examples/playground/#warehouse).

- [x] [Physics snapshots and replay](docs/std/physics.md#snapshots-and-replay),
  [debug drawing](docs/std/physics.md#debug-drawing) and
  [solver phase timings](docs/std/physics.md#solver-profiling) in the
  [Impact Hall inspector](examples/playground/#inspect-a-collision).

- [x] [World queries](docs/std/physics.md#world-queries),
  [kinematic bodies](docs/std/physics.md#kinematic-bodies),
  [two-way character contacts](docs/std/physics.md#two-way-character-contacts)
  and [physical grabs](docs/std/physics.md#physical-grabs) in [Impact Hall](examples/playground/).

- [x] [Surface materials](docs/std/physics.md#surface-materials),
  [impact velocities and impulses](docs/std/physics.md#collision-events),
  simultaneous contact recovery and [Impact Hall replay budgets](examples/playground/stress.marv).

- [x] [Impact Hall](examples/playground/), an interactive first-person physics showcase.

- [x] [Mesh BVH acceleration](docs/std/geometry.md#capsules-and-triangle-meshes),
  [dynamic capsules](docs/std/physics.md#dynamic-capsules) and
  [walking on stairs, slopes and moving platforms](docs/std/physics.md#walking-on-stairs-and-slopes).

- [x] [Rigid bodies against static meshes and convex hulls](docs/std/physics.md#static-meshes-and-dynamic-hulls),
  [compound mass and inertia fitting](docs/std/physics.md#compound-mass-and-inertia)
  and a [pyramid drop example](examples/physics_hull.marv).

- [x] [Collision filters and triggers](docs/std/physics.md#collision-filters-and-triggers),
  [compound colliders](docs/std/physics.md#compound-colliders) and
  [contact events](docs/std/physics.md#collision-events) with a [door sensor example](examples/physics_sensor.marv).

- [x] [Hinge limits and motors](docs/std/physics.md#powered-hinges-and-angle-limits),
  [damped springs](docs/std/physics.md#damped-springs) and
  [breakable constraints](docs/std/physics.md#breakable-constraints)
  with a [powered door example](examples/physics_door.marv).

- [x] [Mixed contact warm starts and group sleeping](docs/std/physics.md#mixed-contacts-and-sleeping)
  with a [32-stack benchmark](examples/physics_mixed.marv).
- [x] [Pin, distance, rope and hinge constraints](docs/std/physics.md#joints-and-constraints)
  and a [pendulum example](examples/physics_joints.marv).

- [x] [Mixed sphere and cuboid simulation](docs/std/physics.md#mixed-shapes),
  [multi-point contacts and rotational sweeps](docs/std/geometry.md#oriented-boxes).
- [x] [Continuous sphere impacts, warm starts and group sleeping](docs/std/physics.md#continuous-sphere-impacts).
- [x] [Oriented boxes, capsules and mesh queries](docs/std/geometry.md#oriented-boxes),
  [dynamic cuboids](docs/std/physics.md#dynamic-cuboids) and [character sliding](docs/std/physics.md#character-movement).
- [x] [Sphere and box contacts, sweeps and spatial queries](docs/std/geometry.md#contacts-and-sweeps).
- [x] [Fixed-step solid sphere prototype](docs/std/physics.md) and a repeatable 512-body workload.
- [x] [Zero-state guards](docs/ZERO_STATE.md) for rejected random samples, invalid fixed steps and stable pool growth.
- [x] [Compile-time field queries](docs/LANGUAGE.md#struct-field-queries) and [generated typed columns](docs/std/storage.md#generate-columns-from-a-struct).
- [x] [Allocation and slice copy counters](docs/std/mem.md#allocation-and-copy-counters) and [project benchmarks](docs/PROFILING.md#whole-program-benchmarks) with saved baselines.
- [x] [Binary readers and writers](docs/std/binary.md) for game-defined formats.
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

- Struct update syntax. Copy the existing value and assign the changed fields explicitly.
- Struct field defaults. Use meaningful zero states and explicit setup functions.
- Automatic serialisation derivation or a required game data format. Games own
  their schemas and can choose the existing parsers or write their own.
- A built-in ECS, mandatory scene graph or prescribed update order. Keep storage,
  scheduling and rendering usable independently.

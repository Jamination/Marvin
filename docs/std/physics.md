# Fixed-step physics

`use std.physics` for experimental 3D rigid-body solvers and
kinematic capsule movement on static meshes and moving platforms. The game owns the arrays and decides when to step them.
For collision tests alone see [std.geometry](geometry.md).
For replication, prediction and historical hit tests see [std.physics_net](physics_net.md).

Try [Impact Hall](../../examples/playground/) to walk, ride a lift, push a hinged door and break hanging targets.

```marvin
use std.physics

fn main() {
    balls := []BallBody{
        BallBody{shape: Sphere{vec3(0, 3, 0), 0.5}, inverse_mass: 1.0},
    }
    floor_boxes := []Aabb{Aabb{vec3(-10, -1, -10), vec3(10, 0, 10)}}
    solver := ball_solver(len(balls) + len(floor_boxes))
    solver.gravity = vec3(0, -9.81, 0)
    solver.friction = 0.5
    solver.restitution = 0.3
    clock := fixed_step(120.0)
    for _frame in 0..120 {
        steps := clock.advance(1.0 / 60.0)
        for _tick in 0..steps {
            solver.step_balls(balls, floor_boxes, f32(clock.step))
        }
    }
    assert abs(balls[0].shape.center.y - 0.5) < 0.001
}
```

Use actual elapsed seconds in `advance` in the game loop. Keep the tick
duration fixed. See [std.time](time.md#fixedstep) for interpolation.

## Bodies and materials

- Give each `BallBody` a positive `shape.radius`. `shape.center` is its world
  position. `inverse_mass` is 1 / mass for a dynamic ball. Zero keeps a ball
  fixed and ignores its velocities. Omit unused array slots from the slice.
- `velocity` is world units per second and `spin` is angular velocity in
  radians per second about world axes. Dynamic `rotation` is normalised each
  tick. A zero quaternion becomes the identity on the first tick.
- `body.apply_impulse(impulse, world_point)` changes velocity immediately.
  An off-centre impulse also changes spin using solid sphere inertia.
- `ball_solver(capacity)` allocates reusable scratch space for the combined
  number of balls and boxes. Gravity, friction and restitution start at zero.
  Friction bounds tangential impulse by a multiple of normal impulse.
  Restitution ranges from zero to one. Impacts at or below `bounce_threshold`
  (default 0.5 units/s) do not bounce.
- `step_balls` takes one positive finite interval in seconds. It advances
  velocity before position, then resolves contacts in sorted order. The solver
  reuses candidate pairs while shapes remain inside padded bounds. Dense
  sets fall back to streaming all potential pairs. The default is six passes. More passes help stacks
  settle and cost more time. The solver's index is internal scratch. Do not
  share a solver across concurrent steps or use its index as a final snapshot.

### Surface materials

Both solvers allocate one `materials` slot per body at setup. Index balls
first, then boxes (or AABB walls with `step_balls`). The mixed solver also
allocates `child_materials[i]` for `children[i]`. Each empty slot inherits
the solver's `friction`, `restitution` and `rolling_resistance` directly.
An override supplies all three values. Clear a recycled slot with
`PhysicsMaterial{}`. Editing materials invalidates cached impulses and
wakes sleeping bodies on the next step.

```marvin
// One rubber ball, a slippery floor and a high-resistance compound child.
s := box_solver(2, 0, 1, 8)
s.friction = 0.55
s.materials[0] = PhysicsMaterial{friction: 0.9, restitution: 0.86}
s.materials[1] = PhysicsMaterial{combine: MaterialMinimum}
s.child_materials[0] = PhysicsMaterial{friction: 1.1, rolling_resistance: 0.11}
```

`combine_materials(a, b)` mixes two resolved materials symmetrically.
The rule further down the table takes priority when the rules differ.

| Rule | Result |
|---|---|
| `MaterialDefault` | Geometric mean of friction, larger restitution and larger rolling resistance |
| `MaterialAverage` | Arithmetic mean of each coefficient |
| `MaterialMinimum` | Smaller value of each coefficient |
| `MaterialMultiply` | Product of each pair of coefficients |
| `MaterialMaximum` | Larger value of each coefficient |

Use finite nonnegative values, with restitution in [0, 1]. Rolling
resistance has units of length. Its product with the normal impulse caps
the angular impulse opposing relative rolling in the tangent plane. The
solver limits this impulse to avoid reversing the roll. Spin around the
contact normal is unaffected. A zero value leaves rolling undamped.

## Continuous sphere impacts

When a ball travels at least half its radius during the remaining tick,
the solver sweeps it against other balls and static AABBs using relative motion.
It advances all bodies to the earliest hit, resolves the impulse, then
rechecks the remaining travel. Slower pairs use discrete contacts, so very
shallow grazing contacts can still be missed. The solver caps events at
`8 + 4 * len(balls)`. Inspect `solver.impacts` and `solver.unspent_time` after
each call. Nonzero unspent time means the solver stopped early. Use a shorter
fixed step if this occurs regularly.

## Persistent sphere contacts and sleeping

Each sphere contact has one point. The solver caches its normal and total
normal and friction impulse. It reuses compatible impulses on the next tick
before iterating and can undo excess impulse. Eight cache slots per lower
body index bound memory. Additional contacts are solved without retained
impulses. `warm_contacts` counts reused impulses this tick.

Keep body and wall arrays in stable order. The solver compares snapshots
between ticks. Any external body or wall change, count change, gravity
change or timestep change invalidates all warm starts and wakes the scene.
This conservative rule prevents accidental reuse after swapping array slots.
Solver scratch and snapshots are allocated once by `ball_solver`.

Connected balls sleep together after `sleep_delay` seconds (default 0.5)
below `sleep_speed` (default 0.05, measured as linear speed plus spin speed
at the surface). Under gravity the group must touch a fixed object. A shared
floor does not join two groups. `sleep_delay = 0` disables sleeping.
Inspect `body.sleeping` or `solver.sleeping_count`. Use `body.wake()` or
`body.apply_impulse(impulse, point)` to resume motion. An incoming collision
also wakes a sleeping ball.

## Dynamic cuboids

```marvin
use std.physics

fn main() {
    boxes := []BoxBody{
        BoxBody{shape: Obb{center: vec3(0,-1,0), half: vec3(10,1,10)}},
        BoxBody{shape: Obb{center: vec3(0,3,0), half: vec3(0.5)}, inverse_mass: 1.0},
    }
    solver := box_solver(len(boxes))
    solver.gravity = vec3(0,-9.81,0)
    solver.friction = 0.4
    boxes[1].apply_impulse(vec3(1,0,0), vec3(0,3.5,0))
    solver.step_boxes(boxes, 1.0 / 120.0)
    assert boxes[1].spin.z < 0.0
}
```

Box half extents must be positive. Static and dynamic boxes share one array.
A zero inverse mass fixes a box. The solver uses world-space angular velocity,
the inverse inertia tensor of a uniform cuboid and up to eight points per
[contact manifold](geometry.md#oriented-boxes). Gravity, friction and
restitution start at zero. The default is six passes.

## Mixed shapes

Reserve one slot per sphere and cuboid, including static bodies. Reuse
the solver and both slices across ticks.

```marvin
use std.physics

fn main() {
    balls := []BallBody{BallBody{shape: Sphere{vec3(-2,0,0),0.5},
        inverse_mass: 1, velocity: vec3(240,0,0)}}
    boxes := []BoxBody{BoxBody{shape: Obb{half: vec3(0.5)}, inverse_mass: 1}}
    solver := box_solver(len(balls) + len(boxes))
    solver.restitution = 1
    solver.step_mixed(balls, boxes, 1.0 / 120.0)
    assert solver.impacts == 1 && solver.unspent_time == 0
    assert boxes[0].velocity.x > 239
}
```

Both `step_boxes` and `step_mixed` advance all bodies to the earliest
detected fast impact, exchange impulses and sweep again for the rest of
the tick. A sphere qualifies when it travels half its radius. A box uses
translation plus the maximum corner travel from rotation, with a threshold
of half its smallest half extent. Slow contacts use discrete passes.
`impacts` counts swept events in the last step.

Use small fixed ticks. Separating contacts with rotating boxes are
rechecked in increments of up to 0.1 radians, so very brief recontacts can
still be missed. After eight consecutive hits that each consume at most
0.1% of the remaining time, the solver relaxes touching fast pairs for up
to four passes. If a squeezed contact still blocks progress at zero time,
the solver shortens the interval until both colliders fit their discrete
travel limits. Other pairs still sweep for earlier impacts. This keeps a
pinned body from repeatedly stopping unrelated motion. The discrete
solver handles residual closing speeds up to
0.01 units/s when closing travel fits within the 0.00001 contact margin.
The sweep loop allows 64 plus four iterations per body across the step.
The extra contact solves count towards `impacts`. On exhaustion or stalled progress, `unspent_time`
reports seconds of motion left. Gravity has already been applied for the
whole tick. Reduce the fixed step if this occurs regularly.

## Adaptive steps

A vehicle can pin several limbs against the floor. A projectile bouncing
inside a narrow gap can also exhaust the continuous collision budget.
For small worlds where completing the tick matters, reserve a checkpoint
and retry with shorter steps.

```marvin
use std.physics

fn main() {
    s := box_solver(3, 0, 0, 16)
    s.restitution = 1
    balls := []BallBody{BallBody{shape: Sphere{vec3(0), 0.5}, inverse_mass: 1, velocity: vec3(10000, 0, 0)}}
    walls := []BoxBody{
        BoxBody{shape: Obb{center: vec3(-1.5, 0, 0), half: vec3(0.5, 1, 1)}},
        BoxBody{shape: Obb{center: vec3(1.5, 0, 0), half: vec3(0.5, 1, 1)}}}
    joints := []Joint{}
    world := physics_world(&s, balls, walls)
    retry := adaptive_step(world, joints)
    assert retry.step_adaptive(world, joints, 0.01, 4)
    assert retry.substeps == 2 && s.impacts == 100
}
```

Allocate `adaptive_step(world, joints)` once per fixed layout. A zero
`AdaptiveStep` has no storage. Give `step_adaptive` a maximum of 1, 2, 4,
8 or 16 substeps. Each call captures the entire starting world once.
If the sweep budget runs out, it restores this checkpoint and doubles
the substep count. Game input, vehicle controls and external impulses
belong before the call. Keep game effects outside the retry loop.

Optionally set `retry.max_penetration` to a positive distance to recheck
tracked solid contacts after each substep. This requires collision event
storage. Overlap beyond the tolerance also triggers a retry with three
times the usual solver iterations. The original iteration setting is
restored on return. Zero disables this check. Missing events cannot be
checked, so size the event buffer and monitor `event_overflow`.

- `true` means the final attempt advanced the full interval within the
  configured overlap tolerance. On `false`, the last attempt stays live.
  Inspect `solver.unspent_time` and `retry.excessive` before deciding how
  to proceed. Restore `retry.checkpoint` to abandon the step.
- `retry.retries` counts rejected attempts. `retry.substeps` describes
  the last attempt. Its impacts, broken joints and collision events cover
  all its substeps. Several stay events for a pair can occur. Excess events
  are truncated and flagged. Other solver statistics describe the last
  substep. The solver's internal tick is not a game clock.
- This path allocates no memory per tick after setup, but copies state
  even when the first attempt succeeds. It can be substantially more
  expensive than `step_mixed`. Each retry steps the whole world.

See the [adaptive step tests](../../tests/std/physics_adaptive.marv) and
[Impact Hall trials](../../examples/playground/#physics-trials).

## Scaling mixed worlds

The default solver uses a sweep along X. For large mixed or box worlds,
call `solver.accelerate(pair_capacity, padding)` once after `box_solver`.
This reserves a [dynamic AABB tree](geometry.md#dynamic-aabb-tree), persistent
candidate storage and scratch for solving independent contact islands.
The sphere-only solver keeps its existing index.

```marvin
use std.physics_jobs

fn main() {
    boxes := alloc[BoxBody](1001)
    boxes[1000] = BoxBody{shape: Obb{center: vec3(0, -1, 0), half: vec3(100, 1, 100)}}
    for i in 0..1000 {
        p := vec3(f32(i % 40) * 2, 0.5, f32(i / 40) * 2)
        boxes[i] = BoxBody{shape: Obb{center: p, half: vec3(0.5)}, inverse_mass: 1}
    }
    solver := box_solver(len(boxes), 0)
    solver.gravity.y = -10
    solver.accelerate(4000, 0.06)
    pool := jobs_open[*PhysicsBatch](4)
    defer { jobs_close(pool) }
    solver.physics_workers(pool)
    solver.step_boxes(boxes, 1.0 / 120.0)
    assert solver.stats.islands == 1000
    solver.physics_workers(nil)
}
```

Padding is in world units. Increase it to reduce leaf updates or decrease it
to reject more distant pairs. Budget for padded overlaps including children,
triggers and static pairs. This capacity is independent of the collision
event capacity passed to `box_solver`. A full physics pair cache falls back to
serial tree queries, one collider at a time. Sorting each row by collider
ID preserves solve order. Dense scenes can still be expensive.
Allocate the tree once per solver. Repeated setup consumes more arena space.

### Contact solver cost

`BoxSolver.iterations` controls passes over the whole world.
`BoxSolver.patch_iterations` caps the local impulse passes on each face
with multiple contact points. Zero keeps the default of 12. Single-point
contacts use one pass. Lower values trade convergence for speed, so
check stack stability, sliding and sleep before changing them. Impact Hall
uses four local passes for loose warehouse crates at 120 Hz.

A change to a child collider invalidates cached contacts and wakes sleeping
groups. For a fixed-height character, preserve the original `half_segment`
when driving the capsule. Subtracting two translated endpoints can introduce
small rounding differences even when the character has not changed height.

### Independent motion islands

For a world with fast objects far from other active bodies, opt into
independent continuous collision detection (CCD) after allocating the tree.

```marvin
use std.physics

fn main() {
    balls := []BallBody{
        BallBody{shape: Sphere{vec3(0), 0.5}, velocity: vec3(10000, 0, 0), inverse_mass: 1},
        BallBody{shape: Sphere{vec3(0, 0, 6), 0.5}, velocity: vec3(0, 2, 0), inverse_mass: 1}}
    walls := []BoxBody{
        BoxBody{shape: Obb{center: vec3(-1.5, 0, 0), half: vec3(0.5, 10, 10)}},
        BoxBody{shape: Obb{center: vec3(1.5, 0, 0), half: vec3(0.5, 10, 10)}}}
    s := box_solver(4, 0)
    s.restitution = 1
    s.accelerate(16, 0.05)
    s.isolate_motion(0.01)
    s.step_mixed(balls, walls, 0.01)
    assert s.stats.motion_islands == 2 && s.impacts == 100
    assert balls[1].shape.center.y == 0.02 && s.unspent_time == 0
}
```

The first ball ricochets between the walls. The second advances once
for the entire step. A fixed wall can touch many independent groups.
Moving bodies, kinematic platforms, compound colliders, trigger sweeps
and joint links can connect groups. A world with no fast motion or
tracked triggers takes the normal direct integration path.

Call `isolate_motion(padding)` once. Padding is an extra distance around
each predicted sweep, separate from the tree padding. The bounds also
cover reverse linear travel. A larger distance accommodates deflections
but may connect more bodies. Start near the distance a typical prop
moves in one tick. The plan reserves scratch space proportional to body,
collider and tracked pair capacities. No per-step allocations are needed.

The solver builds the groups after gravity and joint preparation. Each
group needing sweeps uses its own remaining time and an event budget of
64 plus four per moving body in the group. On exhaustion only that group
gets two additional half intervals covering its unfinished time. If it
still cannot finish, other groups can complete and `unspent_time` reports
the **largest** remaining interval. Never advance the entire world by
that amount again. The optional [adaptive wrapper](#adaptive-steps)
can still restore and retry the full tick. Independent clocks can change
floating-point rounding and event order across groups. They run serially.
The existing worker pool handles the subsequent contact passes.

If a collision redirects a body beyond its predicted region, the solver
restores the pre-sweep poses, velocities, sleep state and contact records
and repeats the continuous phase with one shared clock. If the padded
pairs exceed capacity, it uses the shared clock from the start. Monitor
`motion_fallbacks` when tuning. A densely connected pile may see little
benefit and can cost more to partition.

### Contact islands and workers

The first solver pass builds a graph of filtered, padded candidates. The
solver reuses that graph until a leaf moves in the tree. Each pass still
checks exact bounds. Contact points are reused only when both transforms
are unchanged. Padding that bridges separate stacks can reduce parallelism.
The accelerator reserves one contact manifold and two transforms per
candidate slot, plus a row of collider IDs for the overflow path.

Bodies resting on the same static floor can run independently. Each island processes its
pairs in collider ID order. A worker writes only its dynamic bodies, their
contact caches and the corresponding per-pair results. The owner then
merges events and sleep information in order and solves joints.
Continuous collision detection, warm starting and joint constraints remain
serial. A single connected pile offers little parallelism.

Use `std.physics` alone for serial tree solving. The optional
[worker adapter](physics_jobs.md) borrows a pool for synchronous passes.
Switching the worker count preserves the accelerated solve order.
The original sweep uses a different ordering, so keep the same broad phase
when replaying a recording. Snapshots leave the destination's accelerator
and worker attachment in place. The next refit checks the restored bounds.

Read `solver.stats` after a step. An idle step clears these counters.

| Field | Meaning |
| --- | --- |
| `candidates` | Padded pairs stored at the last refit, capped at capacity |
| `reinsertions` | Leaf updates across all refits, including initial insertion |
| `fallbacks` | Refits that exceeded pair capacity |
| `islands` | Contact groups from the last accelerated solve pass |
| `dispatches` | Calls to the worker adapter this tick |
| `graph_reuses` | Passes that reused the padded contact graph |
| `motion_islands` | Independent moving groups visited during partitioned advancement |
| `motion_bodies` | Bodies in groups that needed the sweep loop |
| `motion_retries` | Groups given a second budget for the unfinished interval |
| `motion_fallbacks` | Shared-clock runs due to region escape or capacity |
| `stalled_islands` | Groups with outstanding time after local recovery |

### Benchmarking large scenes

[The scale benchmark](../../examples/physics_scale.marv) keeps 1,000, 5,000
and 10,000 dynamic boxes awake on a shared floor. It measures 24 fixed steps
after four warm-up steps, checks final heights and reports median and p95
solver times. Setup, rendering and presentation are excluded. Memory counting
checks the calling thread for allocations and slice copies during stepping.

```sh
./build/marvin build examples/physics_scale.marv --count-memory -o build/scale
./build/scale --sweep
./build/scale --serial
./build/scale
./build/scale --stacks
./build/scale --impacts
```

The first run measures the original sweep with the current collision code.
The second uses the tree on one lane. The third requests four lanes including
the caller. Add `--stacks` to any mode for four-box columns with coupled
contacts. Compare on the same hardware and keep the reported lane count.

Use `--impacts` separately to compare a shared clock with independent
clocks at all three body counts. One ball makes 100 impacts per 10 ms
step beside independently moving boxes in free flight. This isolates
the cost of repeating broad-phase work. The other modes measure the
more demanding case where every box needs a contact solve.

### Scale measurements

On 2 January 2027 the Linux x86-64 build of `--impacts` measured the
following solver times in milliseconds. Both modes used the same build,
one thread, four warm-up ticks and 24 measured ticks. All 100 impacts
completed on each tick. In the isolated run only the ball needed the
sweep loop. The distant boxes kept moving on their own clocks.

| Moving boxes | Shared median | Isolated median | Shared p95 | Isolated p95 |
|---:|---:|---:|---:|---:|
| 1,000 | 4.75 | 0.33 | 6.95 | 0.78 |
| 5,000 | 22.68 | 1.51 | 27.05 | 3.56 |
| 10,000 | 46.74 | 3.32 | 54.19 | 6.49 |

For a separate comparison of the contact solver, the table below uses
four lanes and shows the median of three runs per build. Each run measured
24 ticks after warm-up. The earlier build was `ec9ba3f`. These modes keep
all bodies awake. The impact benchmark above and these contact workloads
measure different costs.

| Layout | Earlier median | Updated median | Earlier p95 | Updated p95 |
|---|---:|---:|---:|---:|
| 1,000 individual boxes | 3.39 | 2.75 | 3.61 | 2.87 |
| 10,000 individual boxes | 31.55 | 26.67 | 39.84 | 54.92 |
| 1,000 boxes in stacks of four | 5.69 | 5.97 | 9.61 | 9.80 |
| 10,000 boxes in stacks of four | 57.46 | 56.60 | 92.75 | 92.09 |

Tail latency varied with concurrent machine load. The updated p95 for
10,000 individual boxes ranged from 27.64 to 89.87 ms. Dense contact
work remains expensive, and the smaller stacks were slightly slower.
Use measurements from the intended game scene before choosing capacities
and a worker count.

## World queries

Borrow the solver and game-owned slices with `physics_world(&s, balls, boxes)`.
Rebuild this small view when either slice moves or changes length. It sees
current poses, including edits made since the last step, and allocates no
storage. A zeroed view returns misses and zero overlaps.

```marvin
world := physics_world(&solver, balls, boxes)
filter := QueryFilter{skip_body_plus_one: player_id + 1}
hit := world.cast_segment(eye, forward * 4.5, filter)
if hit.hit && !hit.limited { print(hit.body, hit.child, hit.point) }
nearby: [16]WorldHit
count := world.overlap_sphere(Sphere{eye, 2}, filter, nearby[..])
for contact in nearby[..min(count, len(nearby))] { print(contact.body) }
```

- `cast_segment(origin, motion, filter)`, `cast_sphere(sphere, motion, filter)`
  and `cast_capsule(capsule, motion, filter)` use a finite displacement.
  Targets stay at their current pose. The closest `WorldHit` includes the
  travel fraction, world contact point, separating normal and initial depth.
  Check `limited` for an inconclusive convex sweep even when another hit
  exists. Point casts against hulls and capsules use a 1e-7 radius and
  the solver's convex contact tolerance.
- `overlap_box(obb, filter, out)`, `overlap_sphere(sphere, filter, out)` and
  `overlap_capsule(capsule, filter, out)` return the total matching collider
  count. Supply a slice of `WorldHit` records. A count above its length
  indicates truncation. Each collider can contribute one record.
- A zeroed `QueryFilter` uses layer zero and excludes triggers. Set
  `include_triggers` to include sensors. The nested `filter` follows the
  same two-way layer rules as contacts. Disabled colliders stay excluded.
  `skip_body_plus_one` skips the owner and all its children, including
  body zero when set to one.
- IDs match collision events. Primaries come first, then children in slot
  order. The first wins equal fractions. Queries scan the collider arrays,
  reject disjoint bounds and use each triangle mesh's spatial index.
  Keep the view and all borrowed geometry stable during a query.

## Kinematic bodies

Set `kinematic: true` with zero inverse mass in `step_boxes` or `step_mixed`.
Set world `velocity` and `spin` before stepping. For example, to reach a
lift height in one tick use `lift.velocity.y = (height - lift.shape.center.y) / dt`.
Clear the velocity to stop. The solver integrates prescribed motion, including
swept contacts, trigger crossings and surface velocity at joint anchors.
Dynamic objects respond to the motion. Gravity and impulses leave the
kinematic trajectory unchanged, so the game must choose a safe path through
fixed scenery. Zero inverse mass without the flag still means fixed.
Triangle mesh owners must remain fixed. For moving shapes use primitives,
capsules, hulls or compound colliders. The specialised `step_balls` solver
accepts fixed and dynamic bodies only.

## Physical grabs

```marvin
// On pickup, keep the result across frames.
held := world.grab(hit)
// Before each fixed step, pull the picked point toward the hand.
world.pull(&held, eye + forward * reach, dt)
world.turn_grab(held, vec3(0, turn_speed, 0), 18, dt)
// On release, pass zero for a drop or an impulse for a throw.
world.release_grab(&held, forward * 14)
```

A zeroed `GrabConstraint` is inactive. Misses, triggers, inconclusive hits
and immovable bodies produce an inactive grab. The spring attaches in body
space at the hit point. Its defaults are stiffness 180, damping 26 and
maximum force 100. Tune these fields for the body's mass and world scale.
The optional angular drive targets world spin with a torque cap. A throw
acts at the anchor, so an off-centre grip can spin the object. Release
before reusing body slots. Walls and other contacts remain active.

## Collision filters and triggers

Use `BoxSolver.step_mixed` or `step_boxes` for collision layers, events
and compound shapes. A sphere-only game can pass an empty box slice to
`step_mixed`. The specialised `BallSolver` keeps its existing API.

```marvin
// Three bodies, no joints, one extra shape and eight tracked pairs.
solver := box_solver(3, 0, 1, 8)
solver.filters[1].layer = 1
solver.children[0] = Collider{
    body: 2,
    shape: Obb{center: vec3(-1, 0, 0), half: vec3(1, 2, 1)},
    filter: CollisionFilter{trigger: true, ignore: u64(1) << 1},
}
```

This gives body 2 an interaction zone that ignores projectiles on layer 1.
Its main shape stays solid. Run the [door sensor example](../../examples/physics_sensor.marv)
with `./build/marvin run examples/physics_sensor.marv`.

- Body indices start at zero, with the balls first and the boxes next.
  `solver.filters[i]` controls body i's main shape. Each extra shape
  has an independent `filter`.
- A zeroed `CollisionFilter` is solid on layer 0 and accepts all layers.
  Choose a layer from 0 through 63. Set bits in the 64-bit `ignore` mask
  to reject layers. Either side can veto a pair. `can_collide(a, b)`
  tests two filters. Setting `disabled` removes the shape from collisions
  and events. Filters never disconnect joints.
- Set `trigger` on either shape to report overlaps without applying
  impulses, correcting positions, providing support or joining sleep
  groups. A dynamic trigger still moves under gravity. For a stationary
  volume, use zero inverse mass.

## Compound colliders

The third constructor argument reserves extra shape slots. Assign each
`solver.children[i]` a `Collider` with a body index and a local shape.
A zeroed slot is inactive. Set it back to `Collider{}` to remove the child.

| Shape | Fields |
|---|---|
| Sphere | Positive `radius`, zero `half_segment` and local offset in `shape.center` |
| Capsule | Positive `radius` and `half_segment`, local offset and rotation in `shape` |
| Box | Zero `radius`, positive `shape.half`, local `shape.center` and `shape.rotation` |
| Convex hull | `hull` points to a prebuilt convex solid |
| Static mesh | `mesh` points to an indexed triangle snapshot |

The parent rotates the offsets and orientations. Children on the same
body never collide with one another. Each child has its own broad-phase
bounds, contact cache and [swept motion about the body centre](geometry.md#oriented-boxes).
The solver applies impulses to the parent at the world contact point.
By default the main body defines mass and inertia, even if its main
filter is disabled. Use `fit_compound` to derive both from the child
solids. Editing filters or child definitions resets sleep groups and
cached impulses.

## Dynamic capsules

Use a capsule child on a ball or box owner with `step_mixed` or
`step_boxes`. The segment lies along local Y. Its half length excludes
the rounded ends, so the total height is `2 * (half_segment + radius)`.
A zero half length gives a sphere.

```marvin
solver.children[0] = Collider{body: 0, radius: 0.25, half_segment: 0.75}
assert solver.fit_compound([]BallBody{}, boxes, []Joint{}, 0, 1.0)
```

Here `boxes[0]` supplies the world pose and must have valid half extents.
Fitting uses the cylinder and two solid hemispheres, disables the main
box and calculates mass and inertia. Rotate the child with
`shape.rotation` to change its local axis. The capsule participates in
sweeps, contacts, triggers, sleeping and joint motion through its owner.
Parallel contacts can provide two support points. Use
[walking](#walking-on-stairs-and-slopes) when movement should be
controlled directly by game input.

## Static meshes and dynamic hulls

Run `./build/marvin run examples/physics_hull.marv` to drop a solid
[pyramid onto a two-triangle floor](../../examples/physics_hull.marv).
Use the same mixed solver for spheres, capsules, boxes and convex hulls.

```marvin
s := box_solver(2, 0, 2, 4)
s.filters[0].disabled = true
s.children[0] = Collider{body: 0, mesh: &floor_mesh}
s.children[1] = Collider{body: 1, hull: &pyramid}
assert s.fit_compound([]BallBody{}, bodies, []Joint{}, 1, 1.0)
```

- Build `floor_mesh` with [triangle_mesh](geometry.md#capsules-and-triangle-meshes).
  Its owner must have zero inverse mass. Disable the owner's main filter
  when the mesh is the entire collision surface. The owner still needs
  valid primary shape dimensions. Meshes can contain disconnected and
  concave surfaces. Faces are double-sided. Degenerate faces are skipped.
- Build `pyramid` with [convex_hull](geometry.md#convex-hulls). Check
  `len(pyramid.faces) > 0` before attaching it. Several hull children can
  approximate a concave moving object. Set `shape.center` and
  `shape.rotation` for each child's local transform. Use zero radius for
  meshes and hulls. Keep both the referenced values and their underlying
  storage alive and unchanged while attached. Replace the pointer with
  a new snapshot when editing geometry.
- Contacts use the same filters, triggers, warm starts, sleep groups and
  events as primitive children. Events identify the child as a whole.
  Nearby coplanar triangles can contribute points to one manifold.
  At corners a discrete pass resolves one contact normal per collider
  pair. Use additional passes for complex contact regions. Fast sweeps
  select the earliest blocking face, so touching the floor does not
  hide a wall in the same mesh. Mesh-to-mesh contacts are unsupported.

The [hull benchmark](../../examples/physics_hull_bench.marv) drops 32 active
pyramids onto 512 indexed triangles with sleeping disabled. It checks
settled heights and contact counts, then reports the last 120 ticks.

```sh
./build/marvin bench examples/physics_hull_bench.marv --cpu native --runs 5
./build/marvin run examples/physics_hull_bench.marv --cpu native --count-memory
```

## Compound mass and inertia

`compound_mass(children, body, density)` returns `MassProperties` with
mass, local centre of mass and a symmetric inertia tensor about that
centre. `inertia.diagonal` holds the xx, yy and zz entries.
`inertia.off` holds yz, zx and xy. A positive uniform density applies
to every enabled solid child. Triggers, unused slots, disabled children
and static meshes contribute no mass. Overlapping solids count their
shared volume twice. An empty result has zero mass.

Call `solver.fit_compound(balls, boxes, joints, body, density)` at setup
and again after changing the mass distribution. Pass all attached
joints, using the same body order as the simulation. On success it

- disables the main collider and uses the children as the complete solid,
- sets inverse mass, stores the full inverse inertia for unit mass and wakes the owner,
- moves the body origin to the centre of mass and adjusts linear velocity
  for the existing spin,
- shifts child offsets and live joint anchors to preserve world positions.

The operation returns false without changing the body if the owner is
invalid, has an enabled mesh, or lacks usable mass or inertia. Render
from the adjusted offsets if art uses the old origin. Keep a zero
`unit_inverse` for the usual sphere or cuboid inertia. The solver scales
the fitted tensor by `inverse_mass`, so changing mass alone preserves
the fitted shape. No fitting work occurs during a step.

## Collision events

The fourth constructor argument reserves space for tracked pairs.
The shorter constructors reserve zero extra shapes and disable reporting.
Read the events immediately after each tick.

```marvin
for e in solver.events[..solver.event_count] {
    if e.phase == CollisionBegin && e.trigger {
        print("entered", e.a, e.b)
    }
}
```

`CollisionBegin` marks a new pair, `CollisionStay` repeats while it remains
active, including during sleep, and `CollisionEnd` marks separation.
The solver coalesces repeated hits on the same pair in one tick. Solid
contacts solved during a tick remain active through position corrections.
A swept crossing that leaves no lasting contact can emit both begin and
end in one tick. Trigger sweeps follow the motion actually travelled up to
each solid hit. Teleports and joint position corrections only contribute
through overlap checks.

- `a` and `b` are body indices in ascending order. `child_a` and `child_b`
  are 0 for a main shape or the child array index plus one. Keep slots
  stable, since reusing an index also reuses its event identity.
- `point` is a representative world contact point. `normal` points in
  the separation direction for A. End events retain the last known
  contact geometry. `trigger` distinguishes sensors from solid contacts.
  `swept` indicates a sweep detected the pair during this tick.
- `relative_velocity` is A's velocity minus B's at the first observed
  point this tick, including spin, before resolving that contact. Use
  `fmax(0, -dot(e.relative_velocity, e.normal))` for the approach speed.
- `normal_impulse` sums the normal load across the pair's contact points
  and hits this tick, including warm starts and solver corrections. With
  metres, kilograms and seconds the unit is N·s. Resting support also
  contributes, so gate effects on approach speed. Triggers have zero
  impulse. A same-tick begin/end pair carries its impulse on begin.
  A previous contact that rebounds and ends can carry load on end.
  Sleeping pairs and untouched end records clear both measurements.
- Budget for the union of previous and current collider pairs, including
  transient hits. Storage holds up to two events per reserved pair.
  `event_overflow` means some pairs could not be recorded. Collision
  response continues. Increase capacity if the flag appears.
  `trigger_limited` means a trigger sweep was inconclusive. Shorter ticks
  can help with fast rotations and grazing contacts.

## Mixed contacts and sleeping

Keep the body slices in a stable order and reuse the same solver. Both
`step_mixed` and `step_boxes` match nearby points on consecutive contact
manifolds and apply the saved normal and friction impulses before the
first pass. `warm_contacts` counts reused points in the last tick. Fast
impacts skip this step. Each shape has eight cache slots for pairs of
shapes, each with up to eight points. Extra contacts still get solved.
The constructor reserves this storage along with body and joint snapshots.
Stepping performs no allocations or slice copies.

Dynamic bodies touching each other or linked by active constraints share
a sleep timer. Separate stacks on one static floor can sleep independently.
With gravity, a group needs a static support. A slack rope supplies no
support. The default speed threshold is 0.05 units per second, including
spin times the bounding radius. The whole group must stay quiet for
`sleep_delay` seconds (default 0.5). Sleeping clears linear and angular
velocity. Inspect `body.sleeping` and `solver.sleeping_count`.
Set `solver.sleep_delay = 0` to keep all bodies active.

Calling `body.wake()` or `body.apply_impulse(impulse, point)` wakes that
dynamic body immediately. The next step wakes its previous group and
discards that group's cached impulses. Direct body edits also trigger
this check. Editing a joint wakes its old and new endpoint groups.
Changes to a static body, body counts, joint count,
gravity, material, sleep settings or step length reset all groups.

The [mixed example](../../examples/physics_mixed.marv) drops 32 ball and
cube stacks at 120 Hz. Compare the final 120 ticks with sleeping enabled
and disabled. Add `--events` to check that all 64 settled contacts are
reported on every measured tick. Whole-program time includes the drop.

```sh
./build/marvin bench examples/physics_mixed.marv --cpu native --runs 5
./build/marvin bench examples/physics_mixed.marv --cpu native --runs 5 -- --active
./build/marvin bench examples/physics_mixed.marv --cpu native --runs 5 -- --active --events
./build/marvin run examples/physics_mixed.marv --cpu native --count-memory
```

## Joints and constraints

Pass a slice of `Joint` values before the timestep in
`step_mixed(balls, boxes, joints, dt)` or `step_boxes(boxes, joints, dt)`.
The default joint capacity equals the body capacity. Set it independently
with `box_solver(body_capacity, joint_capacity)`. A zeroed joint is
inactive and reusable. Set a slot to `Joint{}` to disconnect it.

Indices `a` and `b` refer to distinct bodies, starting at zero. Mixed
steps number all balls first, then boxes. Update indices when moving
bodies or changing the number of balls. Both anchors are local offsets
from the corresponding centre. Zero selects the centre. Use a zero-mass
body for a fixed endpoint.

| Kind | Constraint |
|---|---|
| `JointOff` | Inactive, no endpoints required |
| `PinJoint` | Keep both anchors together while allowing free rotation |
| `DistanceJoint` | Keep anchors a positive `distance` apart |
| `RopeJoint` | Limit separation to a positive `distance`, allowing slack |
| `SpringJoint` | Push or pull along the line between two anchors with optional damping |
| `HingeJoint` | Pin the anchors and align the nonzero local vectors `axis_a` and `axis_b`, allowing rotation about the common axis |
| `ConeJoint` | Pin the anchors and limit swing and twist about the bind axis |

The [pendulum example](../../examples/physics_joints.marv) connects a
moving ball to a fixed box with a two-unit rod.

```marvin
// A pendulum built from a fixed box and a ball on a rigid rod.
use std.physics

fn main() {
    balls := []BallBody{BallBody{shape: Sphere{vec3(0, -2, 0), 0.15}, inverse_mass: 1}}
    boxes := []BoxBody{BoxBody{shape: Obb{half: vec3(0.1)}}}
    // Mixed indices put the ball at 0 and the fixed box at 1.
    joints := []Joint{Joint{kind: DistanceJoint, a: 0, b: 1, distance: 2}}
    solver := box_solver(2, 1)
    solver.gravity = vec3(0, -9.81, 0)
    balls[0].apply_impulse(vec3(3, 0, 0), balls[0].shape.center)
    for tick in 0..360 {
        solver.step_mixed(balls, boxes, joints, 1.0 / 120.0)
        p := balls[0].shape.center
        assert abs(length(p) - 2) < 0.0001
        if (tick + 1) % 60 == 0 { print("tick", tick + 1, "ball", p) }
    }
}
```

Each pass solves contacts and then rigid joints in slice order. Constraint
impulses adjust velocity and spin. A separate position correction reduces
anchor drift. Contact impulses are cached across ticks. Joint impulses are
recomputed each pass. Linked shapes still collide, so choose anchors
that allow the shapes to fit. Rigid joint corrections run after swept motion
and can cross thin geometry if the initial error is large. Start near a
valid pose, use short fixed ticks and increase `iterations` for long chains
or large mass ratios. Hinges rotate freely by default.

For example, in a 120 Hz test with eight unit-length distance joints,
equal masses, a fixed top endpoint and gravity of 9.81 units/s², the chain
remained awake after five seconds at 16 passes. At 32 passes all eight
moving bodies slept. Check both anchor error and `sleeping_count` when
tuning a chain.

### Powered hinges and angle limits

The [powered door](../../examples/physics_door.marv) opens to a quarter
turn, sleeps against the stop and breaks away when hit. Run it with
`./build/marvin run examples/physics_door.marv`.

```marvin
up := vec3(0, 1, 0)
door := Joint{
    kind: HingeJoint, a: 0, b: 1,
    anchor_a: vec3(1, 0, 0), anchor_b: vec3(-1, 0, 0),
    axis_a: up, axis_b: up,
    limits: true, min_angle: 0, max_angle: PI / 2,
    motor_speed: 1.5, motor_torque: 10, break_force: 500,
}
```

All angles use radians. `hinge_angle(j, rotation_a, rotation_b)` returns
the signed rotation of B relative to A about A's world hinge axis, minus
`reference_angle`, wrapped to [−π, π). With identical local axes, equal
orientations give zero before the offset. To make the current pose zero
with arbitrary aligned axes, set `reference_angle` to zero, read
`hinge_angle` and assign that reading to `reference_angle`.

- Set `limits` to enforce `-PI <= min_angle <= max_angle <= PI`. Equal
  bounds lock the hinge. Stops allow movement back into the interval.
  Keep rotation below half a turn per tick so the solver can follow
  the signed angle across the wrap point.
- Set `motor_torque` to a positive maximum torque to drive B towards
  `motor_speed` radians per second relative to A. Negative speed reverses
  direction. Zero speed brakes. Zero torque disables the motor.
  The maximum motor impulse is torque times the tick duration across
  all passes. Hard stops can exert additional reaction torque.
- A powered hinge can sleep against a stop. Changing speed or direction
  wakes its group. The drive changes velocity during the constraint
  passes, so a stationary hinge starts moving on the next integration.

### Ragdolls and physical animation

Use `w.cone_joint(a, b, pivot, axis, swing, lower, upper)` for a shoulder,
hip or neck. Supply mixed body indices, a world pivot and a nonzero world
axis along the limb. Construct it once in the bind pose. The joint stores
local anchors and the relative rest rotation. Both angles start at zero
even when the bodies have different initial orientations.

- `swing` is the cone half-angle in radians, from zero to π.
- `lower` and `upper` bound signed twist in radians, from −π to π in
  ascending order. Equal bounds lock twist. Use the full range for free twist.
- `cone_angles(j, rotation_a, rotation_b)` returns swing and signed twist.
  At exactly opposite axes twist is ambiguous and reads as zero.
  Use smaller swing limits for limbs. Keep angular travel below π per step.
- Use a limited hinge for an elbow or knee. Filter out contacts between
  neighbours whose shapes overlap at the pivot. Other limbs can still collide.

Keep a caller-owned array of `RigidBone` in parent-first order.
`body_plus_one` is the mixed world index plus one. Zero leaves a hole.
`parent_plus_one` is the **bone array index** plus one, with zero for a root.
A parent must be an earlier active bone. Joints remain separate from the rig.

1. Capture a reference pose with `w.read_pose(bones, poses)`. Supply one
   `BonePose` per bone. Roots use world space, children use the simulated
   parent's frame and holes read back as zero.
2. Edit the rotations, or use `blend_pose(a, b, weight)` per bone for
   linear position interpolation and quaternion slerp. Blend weights clamp
   to [0, 1].
3. Call `w.drive_pose(bones, targets, weight, dt)` once before each fixed
   step. Use a weight from zero (limp) to one (full drive). The angular
   spring uses `stiffness`, `damping` and `max_torque`. Zero torque disables
   it. Each dynamic parent receives the opposite impulse. Joint limits and
   contacts still apply. Clear the drive on detached limbs after a break.
4. For assisted recovery, set a root's `linear_stiffness`, `linear_damping`
   and `max_force` to pull its centre toward the target position. Zero
   force leaves it free. Child positions come from the joint anchors.
   The [Impact Hall rig](../../examples/playground/dummy.marv) supports
   the pelvis against gravity and ramps the drive back up after a hit.
   The game owns the timer, animation phase and targets for replay.

### Damped springs

```marvin
suspension := Joint{kind: SpringJoint, a: 0, b: 1,
    distance: 1, stiffness: 100, damping: 20}
```

`distance` is the nonnegative rest length between the local anchors.
Positive `stiffness` is force per unit of extension or compression.
Nonnegative `damping` is force per unit of relative speed along the
spring. A unit mass hanging from this spring under gravity of 10 units/s²
settles 0.1 units beyond its rest length.

Each spring applies equal and opposite impulses once per tick before
swept motion. The solver uses backward Euler along the anchor line,
including the rotational response of off-centre anchors. This introduces
some numerical damping even with `damping = 0`. Use shorter ticks to
resolve rapid oscillations or coupled springs.

### Breakable constraints

Set `break_force` on any joint to limit the linear reaction at the
anchors. A hinge also accepts `break_torque` for angular alignment,
motor and stop reactions. Each threshold defaults to zero (disabled).
The solver compares the magnitude of the accumulated reaction impulse
against the threshold times the tick duration. Geometric position
corrections do not contribute. A large impact can therefore break a
joint even if its steady load is small.

When a threshold is exceeded, the solver discards that joint's triggering
pass, keeps earlier passes and changes the caller's `kind` to `JointOff`.
The other fields remain available. Read the affected indices before the
next step resets `broken_count`. The solver reserves the event array at
construction. A slot can be reused by assigning a fresh `Joint`.

```marvin
for id in solver.broken_joints[..solver.broken_count] {
    print("broken joint", id)
}
```

## Vehicles

A `Vehicle` drives one dynamic box in a `PhysicsWorld`. Local +Z points
forward, +Y up and +X right. The chassis handles collisions and can have
child colliders. Each wheel uses a sphere cast from its suspension mount.
The cast skips the entire chassis and triggers, and respects the base
collision filter. It can hit moving platforms, dynamic bodies, hulls and
static meshes.

```marvin
use std.physics

fn main() {
    boxes := []BoxBody{
        BoxBody{shape: Obb{center: vec3(0, -1, 0), half: vec3(30, 1, 100)}},
        BoxBody{shape: Obb{center: vec3(0, 0.62, 0), half: vec3(0.93, 0.26, 2.04)},
            inverse_mass: 1.0 / 1100},
    }
    solver := box_solver(len(boxes), 0)
    solver.gravity.y = -9.81
    world := physics_world(&solver, []BallBody{}, boxes)
    car := vehicle(1)
    dt: f32 = 1.0 / 120.0
    for _tick in 0..240 {
        world.drive_vehicle(&car, VehicleControl{throttle: 0.6}, dt)
        solver.step_boxes(boxes, dt)
    }
    assert car.grounded == 4 && car.speed > 0
}
```

Pass the **world body ID** to `vehicle`. When balls precede boxes the ID
is `len(balls) + box_index`. The constructor stores it plus one, leaving
a zero vehicle inactive. Call `drive_vehicle` once per fixed tick before
`step_boxes` or `step_mixed`. The call applies impulses without advancing
time or allocating. Keep an independent `Vehicle` per car. Save it by
value alongside a [world snapshot](#snapshots-and-replay) so replay
restores wheel rotation, steering and transmission state.

### Controls and tuning

| Field of `VehicleControl` | Range and meaning |
| --- | --- |
| `throttle` | −1 through 1. Opposite input brakes until speed falls below 0.45 m/s, then selects the requested direction. |
| `steering` | −1 left through 1 right. The front wheels follow different inside and outside angles. |
| `brake` | 0 through 1. Applies the service brakes to all wheels and reduces drive torque. |
| `handbrake` | 0 through 1. Adds rear brake torque. |

The starting setup assumes a roughly 1,100 kg chassis and a 120 Hz step.
Change `car.settings` after construction. Use metres, seconds, kilograms
and radians. `wheelbase`, `track` and `mount_y` locate the four mounts.
`travel` is full extension. At rest on flat ground, estimate compression
as mass times gravity divided by four times `spring` (N/m). Allow room
for both compression and rebound. The damping coefficients are in N·s/m.
`steer_rate` limits the rate of change of the central steering angle.
The demo also reduces keyboard steering at speed.

The automatic gearbox uses five overall forward `ratios`, `reverse_ratio`,
an idle speed and a rev limiter. `gear` is −1 in reverse, 0 in neutral and
1 through 5 in forward drive. `front_drive` splits torque between the
axles. Set it to 0 for rear drive or 1 for front drive. Engine and brake
torques are in N·m. Wheel `inertia` is in kg·m².

Longitudinal and lateral impulses share a friction limit proportional to
normal load. An empty surface material gives full configured tyre grip.
An explicit surface multiplies `grip` by its friction coefficient. Wheel
kinematics use the relative velocity at the contact point. A dynamic
support receives an equal and opposite impulse. All four wheels sample
the scene before any suspension or tyre impulses are applied.

### Inspecting a vehicle

`speed` is signed forward speed in m/s sampled before tyre impulses.
`grounded` counts loaded wheels. Wheel order is front left, front right,
rear left, rear right. Each wheel reports its local mount, suspension
extension, steering angle, spin in rad/s, rotation angle, world hit,
load in newtons, lateral and longitudinal slip speeds, and total
world-space impulse. An inconclusive cast sets `limited` and contributes
no support for that wheel.

This is a game vehicle model. Suspension casts only probe along local
down, so the chassis handles side impacts. The wheels have no separate
rigid bodies. The drivetrain approximates clutch slip and torque delivery.
It has no differential simulation, ABS or traction control. The solver
profile starts after vehicle input. Use the [driving workload](../../examples/playground/stress.marv)
to include suspension queries and input processing.

## Character movement

```marvin
use std.physics

fn main() {
    floor_face := Triangle{vec3(-8,0,-8), vec3(0,0,8), vec3(8,0,-8)}
    mesh := triangle_mesh([]Triangle{floor_face})
    player := Capsule{vec3(0,2,0), vec3(0,3,0), 0.4}
    result := mesh.move_capsule(&player, vec3(1,-3,0), 0.7)
    assert result.grounded && result.blocked
}
```

Pass a displacement, a positive-radius capsule and a minimum upward normal
component between zero and one. This is the cosine of the maximum walkable
angle from horizontal. The Y-up helper updates both endpoints, projects the
remaining displacement along blocking planes and returns `moved`, `blocked`,
the last blocking `normal`, `contacts` and `grounded`. It allows six contacts,
uses 0.00002 world units of separation and probes 0.0001 units down at the
end. The slope threshold classifies support. The game supplies gravity,
jumping, stair behaviour and input. Meshes are static and movement applies
no impulses to rigid bodies.

### Walking on stairs and slopes

Use `walk_capsule` for a Y-up character with an upright capsule. Put the
lower hemisphere centre in `a`. Pass the desired displacement for this
tick, including any gravity or jump displacement. The game owns velocity,
input, jumping and the response to crushing.

```marvin
settings := WalkSettings{min_ground_y: 0.7, step_height: 0.35, snap_down: 0.35}
result := world.walk_capsule(&player, displacement, settings)
```

- `min_ground_y` is the minimum upward component of a walkable normal.
  Zero selects 0.7 (roughly 46 degrees). Positive values through 1
  select a custom threshold. Uphill motion against steeper faces slides
  along the obstruction.
- `step_height` permits one step up per tick from a supported position.
  The controller checks overhead clearance, forward travel and a
  walkable landing before committing. A short stride can end on the
  rounded edge of a verified tread. Zero disables the step attempt.
- `snap_down` extends the downward support probe for a grounded walker
  crossing a descending slope or stair. Zero keeps the short probe.
  Positive vertical input detaches from support.
- `WalkResult` reports total `moved`, `grounded`, `ground_normal`,
  `stepped`, `blocked` and the last blocking `normal`. Use short ticks
  for staircases. The slide loop handles up to eight contacts.

### Moving platforms

The [walking example](../../examples/physics_walk.marv) walks up a riser
onto a lift, rides it three units upward and jumps off. Run it with
`./build/marvin run examples/physics_walk.marv`.

```marvin
platforms[0].previous = platforms[0].current
platforms[0].current.position.y += lift_dy
result := world.walk_capsule(&player, displacement, settings, platforms)
```

Each `CharacterPlatform` borrows a local `TriangleMesh` and has two
`PlatformPose` values holding world position and rotation. Initialise
both poses at the starting position. A nil mesh disables the slot.
Keep the platform triangles separate from the static world.

A rider follows the change in position and rotation of the support
point while remaining upright. `result.carried` is already included in
`result.moved`. When grounded, `platform` is zero for the static world or
the platform index plus one. A translating lift or wall can also push a
character it reaches between poses. The controller checks the carried
path against obstacles and reports `crushed` when the final platform
overlaps a blocked rider. It leaves the character on the obstacle's
safe side. Check this flag before continuing normal movement.

Platform transport uses the chord between the two poses. Swept pushes
against non-riders use translation only. Substep fast rotation, and
handle interactions between multiple moving platforms in game code.
These kinematic queries do not transfer impulses to dynamic bodies.

### Two-way character contacts

Reserve one box body and one child collider for an upright character.
`drive_character` replaces that box with a finite-mass, rotation-locked body,
disables its primary collider and uses the child for the capsule. It preserves
the child's collision filter. Each tick the caller supplies the intended
velocity including jump and gravity. The drive compensates for the mixed
solver's gravity so the player receives it once.

```marvin
// player_id is a combined body ID. child is a zero-based collider slot.
world.drive_character(player_id, child, player, velocity, 4, dt)
solver.step_mixed(balls, boxes, joints, dt)
motion := world.character_motion(player_id, player)
walk := level.walk_capsule(&player, motion, settings, platforms)
```

Read the solved box velocity before the next drive to retain knockback.
`BoxBody.lock_rotation` keeps its initial orientation and ignores torque.
Keep stairs and fixed level geometry on a layer ignored by the character
child when the walker handles them. Supply moving platforms for support
and carry. [Impact Hall](../../examples/playground/hall.marv) uses this
split so the player can walk through a swinging door, stand on a crate
and be knocked back by loose balls. The game reconciles the walker and
the rigid body each tick. The controller still decides how to handle a crush.

## Snapshots and replay

Reserve a checkpoint once per slot. Capture between steps, then restore into
a world with the same body and joint counts and the same solver capacities.
The destination keeps its own buffers. Both operations return false before
writing on a layout mismatch. A zero snapshot has no storage and a newly
reserved snapshot has no saved state.

```marvin
use std.physics

fn main() {
    balls := []BallBody{BallBody{shape: Sphere{vec3(0, 2, 0), 0.5}, inverse_mass: 1}}
    boxes := []BoxBody{}
    joints := []Joint{}
    solver := box_solver(1)
    solver.gravity.y = -10
    world := physics_world(&solver, balls, boxes)
    saved := physics_snapshot(world, joints)
    assert saved.capture(world, joints)
    solver.step_mixed(balls, boxes, joints, 1.0 / 120.0)
    after := balls[0]
    assert saved.restore(world, joints)
    solver.step_mixed(balls, boxes, joints, 1.0 / 120.0)
    assert balls[0] == after
}
```

For the sphere solver use `ball_snapshot(&solver, balls, walls)` and pass
those same three arguments to `capture` and `restore`. For boxes alone use
a mixed world with an empty sphere slice.

Snapshots store bodies, solver settings, material and filter edits, joint
state, warm contacts, sleep history, current results and trigger history as
applicable. Capture and restore copy slices without allocating. Each slot
reserves a full solver and its body arrays. Treat the slot as opaque.
Assigning it to another variable shares the same buffers. Keep the arena
and all referenced hulls and meshes alive and geometry unchanged. These
in-memory snapshots contain pointers and are unsuitable for disk or network
serialization.

Record game state separately, including any random generator, moving
platform history, held objects and the inputs applied on each fixed tick.
Replay with the same build, machine, time step and body ordering. Floating
point results may differ across targets or compiler settings.
[Impact Hall](../../examples/playground/replay.marv) demonstrates a ring of
checkpoints and tick commands. Use the game's tick counter for indexing.
The solver's internal tick can skip a value to invalidate cached contacts.

## Debug drawing

```marvin
debug := PhysicsDebug{lines: alloc[PhysicsLine](4096), shapes: true,
    contacts: true, joints: true, velocities: true}
world.debug_lines(joints, &debug)
for line in debug.lines[..debug.count] {
    // Draw line.a to line.b in world space using line.kind and line.body.
}
```

Each call resets the count and overflow flag. A zero configuration draws
nothing. The buffer fills with contacts first, then joints, velocities
and geometry. Check `debug.overflow` for truncation. No renderer or
per-call allocation is required.

- `shapes` draws enabled colliders including children, hulls and mesh
  triangles. The line kind distinguishes fixed, dynamic, sleeping,
  kinematic and trigger shapes. `bounds` adds world-axis aligned boxes.
- `contacts` uses the most recent collision events. Give the solver a
  nonzero pair capacity and check `event_overflow`. White normals in
  Impact Hall extend 0.24 world units. The impulse extension scales by
  0.06 units per newton-second up to two units. Each event uses body A.
- `joints` shows anchor connections, swing cones, hinge axes, reference arms and
  enabled angle limits. Joint lines use body B. `velocities` shows
  displacement at the current linear velocity over 0.1 seconds.

## Solver profiling

Set `solver.profiling = true` before a step to measure that step. Read
`solver.profile.total_ns` and the phase durations in nanoseconds. Preparation
includes validation and wake decisions. `advance_ns` covers continuous motion,
`warm_ns` covers contact preparation and cache reuse, and `solve_ns` covers
iterative contact and constraint solving. `events_ns` measures the mixed
solver's final event pass. `sleep_ns` includes saving state for the next
step. Work done inside another phase counts toward that phase. Unused phases
are zero. Timings exclude game code, snapshots, drawing and presentation.

Profiling defaults off. A disabled step clears the profile without reading
the clock. Restoring a snapshot restores the saved measurements and leaves
the destination's profiling switch alone. Never feed timings into replay
decisions.

## Repeatable measurement

The [Impact Hall replays](../../examples/playground/stress.marv) check
two previously stalled impact sequences, the current interactive hall and a
1,200-tick recording with profiling enabled. A 720-tick drive also covers
the jump, landing and service brakes. Run them with
`./build/marvin run examples/playground/stress.marv --count-memory`.
[Verification](../../verify.sh) requires no incomplete steps, event
overflow or tick allocations. Only the recording run permits slice copies
for its checkpoints. Each 240-tick window must
keep its 95th percentile within 8.33 ms. The test reports individual
misses separately. Timings cover simulation and impact
readout updates, plus character movement in the interactive replay. They
exclude drawing and presentation.

The [example](../../examples/physics.marv) drops 512 balls in 128 stacks
for 480 ticks at 120 Hz with eight solver passes. It checks the final height
error and speed and reports the last 240 tick durations. Pass `--active` to the example to disable sleeping. Compare both modes because
the last 240 ticks can be entirely asleep. The benchmark includes setup and teardown. The separate instrumented run asserts zero
arena allocations and zero slice copies during the tick loop.

```sh
./build/marvin bench examples/physics.marv --cpu native --runs 7 --save balls
./build/marvin bench examples/physics.marv --cpu native --runs 7 -- --active
./build/marvin run examples/physics.marv --cpu native --count-memory
```

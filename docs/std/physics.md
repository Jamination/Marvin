# Fixed-step physics

`use std.physics` for experimental 3D sphere and cuboid solvers and
kinematic capsule movement against static triangle meshes. The game owns the arrays and decides when to step them.
For collision tests alone see [std.geometry](geometry.md).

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
still be missed. The solver bounds work to 64 plus four iterations per
body across the step. On exhaustion or stalled progress, `unspent_time`
reports seconds of motion left. Gravity has already been applied for the
whole tick. Reduce the fixed step if this occurs regularly.

Mixed steps wake dynamic balls and rebuild contacts each tick. For
sphere-only simulations with fixed AABBs, `step_balls` also supports
warm starts and group sleeping. The [mixed example](../../examples/physics_mixed.marv)
measures 32 ball and cube stacks at 120 Hz and checks final heights.
Run `marvin run examples/physics_mixed.marv --cpu native --count-memory`
to check allocations and slice copies during the simulation.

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

## Repeatable measurement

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

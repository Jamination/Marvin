# Fixed-step sphere physics

`use std.physics` for an experimental 3D solver for solid balls and static
axis-aligned boxes. The game owns the arrays and decides when to step them.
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
  velocity before position, then resolves contacts in sorted order. Each pass
  rebuilds the box index. The default is six passes. More passes help stacks
  settle and cost more time. The solver's index is internal scratch. Do not
  share a solver across concurrent steps or use its index as a final snapshot.

## Prototype limits

Fast balls travelling at least half a radius in a tick sweep against fixed
boxes. They keep moving after impact up to a limit of four impacts per tick,
then discard remaining travel. Each such sweep scans the walls. Ball pairs
use discrete contacts, so fast balls can pass through other balls. Use smaller
steps for high relative speeds. This prototype has no moving boxes, joints,
sleeping, persistent contact cache or general convex shapes. Friction and
stacking are approximate. Results can depend on input order.

## Repeatable measurement

The [example](../../examples/physics.marv) drops 512 balls in 128 stacks
for 480 ticks at 120 Hz with eight solver passes. It checks the final height
error and speed and reports the last 240 tick durations. The benchmark
includes setup and teardown. The separate instrumented run asserts zero
arena allocations and zero slice copies during the tick loop.

```sh
./build/marvin bench examples/physics.marv --cpu native --runs 7 --save balls
./build/marvin run examples/physics.marv --cpu native --count-memory
```

# Networked physics

`use std.physics_net` for transport-independent replication, local prediction
and bounded rewind. The game owns identity, authority, commands, level data
and time. [Impact Hall](../../examples/playground/#network-play) uses
[std.rudp](rudp.md) for delivery. The module itself opens no sockets.

## Replicating bodies

Use a stable array slot per network object. Slot zero is valid. A zero
`NetPose` is absent and owner zero means unclaimed. Use `net_pose(body)`
for a ball or box, then set owner and visibility. On receipt, call
`body.apply_pose(p)` only for active poses. It writes transform, velocities
and sleep state and resets quiet time. Keep geometry, mass, joints, filters,
body creation and deletion in game code. Agree on the same slots at both ends.
Reset history when reusing an ID for a different object or add a generation
to the game's protocol to avoid blending unrelated objects.

```marvin
use std.physics_net

fn main() {
    tx := pose_stream(2, 32)
    rx := pose_stream(2, 32)
    poses := alloc[NetPose](2)
    visible := alloc[NetPose](2)
    weights := []u8{10, 1}
    packet := alloc[u8](1150)
    poses[0] = NetPose{active: true, rotation: quat(0, 0, 0, 1)}
    ack := 0
    for tick in 1..=60 {
        poses[0].position.x = f32(tick) / 60
        n := tx.encode_poses(tick, ack, poses, weights, packet)
        if n > 0 && rx.decode_poses(packet[..n], visible) {
            ack = rx.sequence
        }
    }
    assert visible[0].position.x == 1
}
```

Give each peer its own stream per direction. Send the receiver's latest
successfully decoded sequence back with its inputs. Only advance the
acknowledgement on success. Missing, expired or zero acknowledgements make
the encoder start from an empty frame. If decoding fails, keep displaying
the previous frame and repeat the last good acknowledgement or request
a fresh baseline with zero. Retain more pages than the number of packets
in a round trip, including jitter. Each page stores one quantized pose per
slot. Use 1–65,535 slots and at least two pages. Ticks and sequences start
at one and increase within the unsigned 32-bit range. Reset both streams
and discard in-flight messages before rollover or reconnect.

`net_interest(&index, sphere, ids, priority, weight)` clears priorities and
fills matches from a [spatial index](spatial.md). Provide scratch IDs for
the entire index and priorities covering every possible ID. Raise weights
afterwards for the local player, held objects or vehicles. Zero removes an
object. Higher weights win, with age added so lower priorities get turns.
The encoder skips records that cannot fit, saves exactly the state sent
and exposes `records` and `deferred`. A removal can also be deferred.
Budget for at least one full record and allow a larger initial packet
when all critical bodies must be present immediately.

### Packet layout

All fields are little-endian. A 20-byte header holds magic `MNP1`, sequence,
baseline sequence and simulation tick (four u32 values), then slot and record
counts (two u16 values). Each record has a u16 ID and a u8 mask. Bit 0 carries
active/sleep flags and a u16 owner, bit 1 position, bit 2 quaternion, bit 3
velocity and bit 4 angular velocity. Mask 32 alone removes a slot. Fields
follow in bit order. A full record costs 38 bytes. An unchanged frame costs
20 bytes. An invalid output budget or tick returns zero.

Positions use three signed i32 components at 1/1000 world unit, clamped to
±2,000,000 units. Normalized rotations use four signed i16 components
scaled by 32,767. Both velocities use signed i16 components at 1/64,
saturating at ±32767/64. Sleeping bodies send zero motion. Supply finite
values and valid rotations. The decoder rejects malformed lengths, repeated
IDs, invalid flags, missing baselines and stale frames before publishing.
This format provides no authentication or encryption.

## Prediction and presentation

Allocate `prediction[Command](initial, capacity)` once. Call
`predict(command, ctx, step)` once per local fixed step. The callback
`fn(*void, NetPose, Command) -> NetPose` must be safe to repeat. Send command
sequence numbers and repeat outstanding inputs until the host acknowledges
processing them. When the buffer fills, prediction returns false. Continue
sending pending commands. Avoid generating duplicate sounds or scoring
events during replay.

Call `reconcile(processed, authoritativePose, ctx, step)` on accepted updates.
It replays newer inputs and records `error` and `replayed`. Use
`presentation(dt, decay, snap)` once per render for visual position smoothing.
It decays the residual by a factor of max(0, 1 − dt × decay) and snaps above
the distance threshold. Collision and gameplay use `current`.

For remote bodies create `pose_history(slots, capacity)` with at least two
frames. Call `record(tick, poses)` in increasing order. Sample an absolute
fractional server tick slightly behind the latest update with
`sample_poses(tick, out)`. Positions and velocities blend linearly, rotations
use slerp and discrete fields change at the newer sample. Outside the window
it holds the nearest endpoint and returns false. Empty history writes nothing.

### Adaptive snapshot playback

Keep a zeroed `SnapshotClock` beside each incoming history. Both simulation
clocks must use the same tick rate. Their start times can differ. For each
accepted snapshot call
`clock.observe_snapshot(local, server, sent, received, interval)`.

- `local` is the arrival tick on the client and `server` is the snapshot tick.
- Echo the client's input send tick as `sent` along with the corresponding
  host receipt tick as `received`. Use two zeroes before the first echo.
  Start packet timestamps at one.
- `interval` is the expected number of simulation ticks between snapshots.
  For 30 snapshots per second at 60 Hz, pass 2.

Stale snapshots and impossible timing samples return false without changing
the clock. For a valid pose with unusable echo data, retry with two zeroes.
A fresh echo estimates round trip after subtracting time spent waiting on the
host. Once `synced`, adding `offset` to the local tick estimates the host tick.
Asymmetric routes can bias this estimate. Never use it to grant authority.

Each render, pass `clock.playback_tick(f64(localTick) + fraction)` to
`history.sample_poses`. Include the fractional simulation tick only once.
Playback waits at the first snapshot while the buffer fills. It increases
the target delay quickly when packets arrive unevenly and reduces it slowly
as delivery stabilises. The buffer ranges from one to four snapshot intervals
in addition to estimated travel time. Playback catches up at up to 110%
speed or skips ahead after a long interruption. It never reverses or runs
past the latest snapshot. `holds` counts samples clipped at that endpoint.
Keep enough history for the buffer and reset both objects on reconnect.
The clock uses no heap storage.

## Server decisions

- `ControlLease` starts free. Use `transfer(expected, next, tick, duration)`
  after validating permission. Save the resulting generation. Use
  `controller(tick)` for expiry and `relinquish(owner, generation)` on release.
  A delayed release cannot clear a newer grant.
- `history.rewind_cast(tick, shapes, scratch, origin, motion, skip)` checks a
  finite segment against historical spheres (positive radius) or oriented
  boxes (positive half extents). A zero shape opts out. Include occluders.
  Validate the shooter and bound the requested tick on the host. Out-of-range
  queries miss. The closest hit includes ID, point, normal and segment fraction.
- Allocate `island_replay(world, joints)` alongside a ring of
  [physics snapshots](physics.md#snapshots-and-replay). Call
  `begin_replay(&snapshot, seed, additionalContacts)` with mixed physics IDs.
  The scratch world includes dynamic bodies connected through joints and
  contacts, plus static geometry. Supply intervening contact edges, inspect
  `selected`, apply the correction in scratch, replay the game's forces and
  call `replay_step(dt)` for each lost substep. Then `commit_replay(world, joints)`
  merges only the selected bodies and associated joints. The next live solver
  step updates contact caches. Keep array layout and joint topology stable.

The replay solver inherits the source tree capacity, padding and motion
isolation settings at construction. It owns its scratch storage and runs
without the live worker pool.

Selective replay copies a full snapshot and steps a filtered world. It cannot
discover interactions with omitted moving bodies. Fall back to a live correction
for external forces, new contacts or ownership changes you cannot reconstruct.
Game events, input history, moving level geometry and side effects remain the
caller's responsibility. There is no cross-machine lockstep guarantee.

See the [transport and simulation](../../examples/playground/session.marv),
[loopback regression](../../examples/playground/network_test.marv) and
[codec tests](../../tests/std/physics_net.marv).

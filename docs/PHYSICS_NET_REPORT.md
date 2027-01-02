# Impact Hall multiplayer test report

2 January 2027

Open Impact Hall and press **F6**, then **H**. Open another copy and
press **F6**, then **Enter**. Use **Tab** to release the mouse when
switching windows. Try firing at the mannequin, racing for the car with
**V**, and aiming **E** at a crate stack under simulated delay.

[Controls and LAN setup](../examples/playground/#network-play) ·
[Library guide](std/physics_net.md) ·
[Four-player regression](../examples/playground/network_test.marv)

![Shared Impact Hall arena](../examples/playground/arena.png)

## What shipped

1. Stable game-owned slots, quantized poses, acknowledged deltas, sleeping
   suppression, octree interest queries and per-peer byte budgets.
2. Local movement prediction, replay of unacknowledged inputs, visual
   correction smoothing and buffered remote poses.
3. Historical sphere and box queries, expiring exclusive control, bandwidth
   priority and isolated replay of interacting bodies.
4. A dedicated four-player arena with a host and join menu, shared car,
   twelve crates, eight reusable projectiles, an articulated mannequin,
   network statistics and adjustable delay and loss.

The host owns the simulation. It runs two physics steps per 60 Hz input
tick and sends snapshots at 30 Hz. Clients submit controls. The game
predicts walking and jumping. Contacts with props are corrected by the host,
and the car and other shared bodies interpolate between snapshots.

## Measurements

The loopback regression used a host and three clients. The host and first
client each delayed outgoing gameplay messages by four ticks (66.7 ms)
and dropped 10% using a seeded generator. Other clients sent normally.

| Measurement | Result |
|---|---:|
| Snapshots accepted by the first client in eight simulated seconds | 217 |
| First client TX in the last second | 9,376 bytes |
| First client RX in the last second | 20,801 bytes |
| Full pose data over 210 snapshots | 270,630 bytes |
| Delta pose data over the same snapshots | 147,474 bytes |
| Pose payload reduction | 45.5% |

The last two encoders used the same visibility mask and quantization, a
2,048-byte budget and either an empty baseline or a baseline five updates
old. No delta records were deferred. This comparison excludes transport
headers, input traffic and retransmission. TX and RX are separate transport
counters. These values describe one workload and network configuration.

Run `./build/marvin run examples/playground/network_test.marv` from the
repository root. The test checks two launches, mannequin knockdown, vehicle
contention and movement, a late pulse, a crate replay, release on disconnect,
slot reuse, a network grab and input recovery after disabling delay.
Linux optimized, Linux unoptimized and Windows under Wine produced the
same snapshot comparison.

## Verification and limits

- Separate Linux windows and a Linux host with a Windows client under
  Wine passed with 50 ms added delay and 10% application loss on each side.
  Both runs fired twice and granted the car once. The clients accepted
  107 and 108 snapshots respectively in the final runs.
- The keyboard test opened the menu, hosted, changed delay and loss,
  rejected an invalid address, joined a second process by typed IPv4
  address, disconnected and returned to solo play. All five solo window
  smoke tests passed on Linux and under Wine.
- The native conformance suite passed 1,529 tests with 17 skips. WebAssembly
  passed 1,010 with 65 skips. The five tree tests passed. The unit test
  checked zero allocations in the measured codec, prediction and replay
  paths after setup. The documentation example compiled and ran.
- The compiler rebuilt identically across stages two and three. The
  Windows compiler under Wine reproduced both builds. ARM64 structural
  checks covered the game, network test and library test.

The full verification script passed. The game benchmarks met all budgets,
and the 420-frame solo warehouse stress run had a worst-window p95 of
11.49 ms with no frames over budget. The ten compiler benchmarks had a
geometric mean runtime ratio of 1.028 against clang -O2. These timings
measure the existing benchmark suite, separate from the online arena.

Testing used one computer. Physical LAN conditions, native Windows hardware
and public Internet play remain unverified. Use a trusted network. This
sample has no encryption, identity verification, matchmaking or NAT traversal.
The impairment controls leave transport handshakes and ping alone.

Historical pulses use a bounded target history and the host's current
shooter origin. Only suitable crate groups replay. If another player is
holding a crate or a recent interaction makes replay unsafe, the host can
apply the impulse in the current world. Other gameplay stays live. This is
a server-authoritative example with selective correction, without a
cross-platform deterministic lockstep guarantee.

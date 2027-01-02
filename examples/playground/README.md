# Impact Hall

Run from the Marvin repository root on Linux or Windows with a graphical desktop.

```sh
./build/marvin run examples/playground/main.marv
```

Press **F6** for [four-player network play](#network-play). See the [test report](../../docs/PHYSICS_NET_REPORT.md) for measurements.

![Holding and turning the teal practice crate](grab.png)

Click to capture the mouse if paused. Throw straight ahead to break the middle
pin. Each orange bar in the top right represents one intact pin. Shots arc under
gravity. Aim a little higher at long range.

- **WASD** moves, the mouse looks around and **Space** jumps.
- **Right click** grabs the object under the crosshair or drops it. Look
  down and right for the teal crate near the starting line. Try grabbing
  a corner to make the crate swing.
- **Q/E** rotates the held object. The **mouse wheel** adjusts reach.
- **Left click** throws the held object. With empty hands it launches
  a ball if the path is clear. The ninth ball reuses the oldest slot.
- **1–4** select steel, rubber, ice or felt for the next throw.
- **F** resets the hall and releases all four balls together. Watch
  rubber bounce, ice slide and felt stop as steel rolls on. The coloured
  lane marks are one metre apart. Try **T** before pressing **F**.
- **E** with empty hands pushes a nearby prop at the point you aim at. Try the handle side of
  the teal door, then push the end of the domino line from the side.
- **T** toggles one-fifth speed. **R** rebuilds the hall and resets the player.
- **H** toggles the control strip. **Tab** pauses and releases the mouse.
  Click to resume. **F11** toggles fullscreen and **Esc** exits.

Walk left of the stack and climb the stairs. Wait for the yellow platform to
come down, walk onto it and ride alongside the second teal crate. Try
carrying it back down, walking into the hinged door or bouncing a rubber
ball off a wall toward yourself.

![Steel, rubber, ice and felt balls in the Impact Hall comparison lanes](preview.png)

The lower left panel shows the last significant ball impact. It reports
approach speed in metres per second and normal impulse in newton-seconds.
A short flash marks the contact. Close hits within 20 ticks favour the
stronger impulse. All balls have the same mass, radius and starting speed
in the comparison. The coefficients are illustrative game settings.

## Physics trials

The headless runner drives the same two-player arena and physics steps
as the network host. From the repository root, record the car hitting the
mannequin and open the recording in Impact Hall.

```sh
./build/marvin run examples/playground/torture.marv --count-memory -- --cases 1 --seed 0 --record car.ihf
./build/marvin run examples/playground/main.marv -- --repro car.ihf
```

![Stepping through an off-centre impact in the recording viewer](playback.png)

Playback starts paused at the last recorded step. **Space** plays or
pauses, **Left** and **Right** move a single 1/120 second step, **Home**
and **End** jump to the endpoints, **A/D** orbit and **W/S** zoom.
**Escape** closes the viewer. Add `--snapshot` to render the final step
to `playback.png` without opening a window.

The default six trials cover the car impact, fast projectiles, overlapping
crates, a breakable rig, competing grabs and a heavy crate landing on a
light one. Seed zero recreates the original offset collision setup.
Further seeds cycle through the same scenarios with seeded variations.
Each runs for 420 physics steps. Use a wider range for a longer test.

```sh
./build/marvin run examples/playground/torture.marv --count-memory -- --seed 0 --cases 120 --failure failure.ihf
./build/marvin run examples/playground/main.marv -- --repro failure.ihf
```

The runner stops on the first failed check and returns 1. It writes
`failure.ihf` by default. Use `--failure path` to change the destination.
`--record path` also saves the first successful case when the first case
passes. Use distinct paths, since these files are overwritten. Invalid
arguments or a recording error return 2. Rerun a reported seed with
`--seed N --cases 1` to test the current build.

The checks cover incomplete motion, invalid or runaway poses, excessive
linear kinetic energy, anchor separation, joint angle violations, deep
box contacts, event overflow, contested ownership and, with
`--count-memory`, allocations in the measured step. These thresholds are
specific to the arena. The host retries once with two shorter steps when
it runs out of sweep time or tracked overlap exceeds 0.055 world units.
The trial fails on remaining lost time or a tracked box penetration above
0.3 units. The runner reports steps over 8,333 μs and peak time. Set
`--budget-us 8333` to fail on an individual slow step. Timing includes
simulation and retry work, excludes recording and varies with machine load.

An IHF1 file stores the seed, result, measurements and quantized body
poses for each valid frame. It uses the [physics pose codec](../../docs/std/physics_net.md).
Playback displays saved motion even after a solver change. It does not
restore solver caches or run a network connection. Invalid poses stop
capture at the previous valid frame. A process crash or failure before
the first valid frame cannot produce a viewable recording.

## Network play

Press **F6** from solo play to open the network screen. Choose **Host**
or press **H**. Up to three other players can join. In another copy of
Impact Hall, press **F6**, then **J**, type the host's IPv4 address and
press **Enter**. For two windows on one computer just press **F6**, then
**Enter** in the second window. The default is `127.0.0.1`. Click a window
to resume after switching focus.

![Impact Hall host and join menu](online.png)

The host listens on UDP port 29760 on all IPv4 interfaces. Use a trusted
local network and allow inbound UDP on that port if needed. Direct addresses
can include a port. There is no account service, encryption, relay, NAT
traversal or host migration. Use matching builds. Updated hosts also accept older HAL1 clients. Closing the
host ends the room. Solo play stays in memory while you are online.

![Two players in the shared physics arena](arena.png)

- **WASD**, mouse and **Space** move, aim and jump. The coloured squares
  show occupied player slots.
- **Left click** fires a ball. Aim at the articulated mannequin to knock it
  down and watch it recover. **Right click** grabs or drops a prop. Left
  click throws a held object.
- **E** fires a pulse. Aim at a crate stack to try a historical hit and
  watch the rewind counter. A busy stack may receive a live impulse instead.
- **V** takes or releases the shared car from anywhere. The driver operates
  it remotely. **WASD** drives, **Space** brakes and **Backspace** resets
  the car. Other players can take control after release or disconnect.
- **F3** toggles statistics. Ping is transport RTT. TX and RX count
  transport bytes per simulation second. Error is the latest local position
  correction in millimetres. Replayed counts pending commands reapplied on
  reconciliation. Rewinds counts successful crate replays on the host.
  Dropped counts locally discarded application messages and send failures.
  On clients, Game RTT includes artificial delay. Buffer shows the adaptive
  interpolation delay. Holds counts samples that ran out of snapshots.
  Prop Err shows the latest car or held body correction in millimetres.
- **F7** cycles added outbound delay from 0 to 200 ms in 50 ms steps.
  **F8** cycles outbound loss from 0 to 20% in 5% steps. These affect game
  messages, including input and snapshot acknowledgements. They leave
  transport pings and the connection handshake alone. Set both windows to
  50 ms for roughly 100 ms added round trip.
- **Tab** releases the mouse while the game continues. Click to resume.
  **F11** toggles fullscreen. **F6** or **Escape** leaves the room, then
  closes the network menu on a second press.

For scripts, start the executable with `--online`, `--host` or
`--join 127.0.0.1`. Run the four-player test without a display from the
repository root with `./build/marvin run examples/playground/network_test.marv`.

The host steps physics at 120 Hz, processes inputs at 60 Hz and sends
per-player snapshots at 30 Hz. Clients predict walking and jumping. Once
the host confirms control, they also predict driving, grabbing motion,
drops and throws. The host sends steering, gear and wheel speeds or the
local grab point alongside the pose. Clients replay pending inputs against
the floor and walls, then smooth small position and rotation corrections.
The host resolves collisions with moving objects and mannequin joints.
Those contacts can still produce visible corrections.

Remote bodies interpolate with a buffer of 2–8 game ticks (33–133 ms)
adjusted for packet timing. Try turning the car or swinging a crate with
50 ms of delay on each end, then vary the host delay and watch F3.
The host limits historical pulse queries to about 200 ms. Only isolated
crate groups are resimulated. The other solo rooms remain single-player.
See [std.physics_net](../../docs/std/physics_net.md) for the reusable pieces.

## Ragdoll lab

Press **J** or start with `--ragdoll`. Aim at the chest target and left-click.
The 15-body mannequin goes limp on a hard hit. After 1.5 seconds the pose
drives ramp up over one second. A spring supports the pelvis during recovery.

![The articulated training mannequin in the lab](ragdoll.png)

- **B** knocks the torso sideways and up. **L** toggles sustained limp mode.
- **N** cycles boxing, wings and running in place. The bar shows drive strength.
- **Right-click** a limb and move the mouse to pull it around. Left-click to
  release it with a throw. Grabbed limbs suspend recovery.
- **F3** shows joint cones, drive strength, the recovery countdown in ticks
  and the largest distance between paired anchors in millimetres.
- Try **T** for slow motion or **I** after a shot to revisit a ball impact.
  **J** resets the lab and **R** returns to the hall.

The [rig](dummy.marv) uses four hinges and ten swing and twist joints.
The renderer draws each simulated body directly. The routines supply
target orientations, so contacts can deflect a punch.

## Proving ground

Press **V** to enter or restart the driving course. You can also start
directly on the grid.

```sh
./build/marvin run examples/playground/main.marv -- --drive
```

![Driving towards the jump on the Impact Hall circuit](drive.png)

| Key | Action |
| --- | --- |
| **W / S** | Accelerate forward or in reverse. Hold the opposite direction to brake first. |
| **A / D** | Steer left or right |
| **Space** | Brake all four wheels |
| **Shift** | Apply the rear handbrake |
| **C** | Switch between chase and bonnet cameras |
| **Backspace** | Recover at the last gate with a three-second penalty |
| **F3** | Inspect suspension compression, wheel loads and contact impulses |
| **P**, **← / →**, **Enter** | Pause, step and replay the drive |
| **R** | Return to the original hall |

The clock starts on throttle input. Follow the highlighted gate and the
gold marker on the map. Drive through all eight gates in order and in
the correct direction to record a lap. Try the striped ramp on the first
straight, then brake before the right turn. The blue skid pad on the
return straight has reduced grip. Try a second lap with a different
braking point. Restarting clears the session best.

The [course](circuit.marv) uses [standard library vehicles](../../docs/std/physics.md#vehicles).
A test driver follows the centre line with steering and throttle inputs,
checks the jump and skid pad, then rewinds and replays the final bend.
Use `--drive --snapshot` for a chase camera still or add `--debug`
to inspect the suspension on the ramp.

## Warehouse

Press **G** to load 80 crates. Press it again for 160, then 240.
Each load rebuilds the room and clears the timeline. **B** blasts the
stacks apart. Use **T** for slow motion, **P** to pause and the arrow
keys to inspect a collision. **R** returns to the original hall.

![Warehouse blast with contact islands and solver timing](warehouse.png)

The warehouse uses the [accelerated solver](../../docs/std/physics.md#scaling-mixed-worlds).
**F3** shows the number of crates, available worker lanes, contact islands,
cached candidates and fallbacks. **CCD bodies** counts bodies in groups
that needed continuous collision detection. **Local retries** counts groups
given extra time to complete their sweeps. **Graph reuse** counts contact
passes that reused the same nearby pairs. The recorded blast can be
replayed with a different worker count. The example test checks the
resulting bodies and collision events against a serial replay.

Both the warehouse and multiplayer host use
[independent motion islands](../../docs/std/physics.md#independent-motion-islands).
A fast projectile can bounce repeatedly while distant crates advance once.
The dynamic AABB tree tracks moving crates. The player capsule pushes them
directly and uses upward contacts for jumping. Only the static room needs
a triangle mesh. The renderer skips crates outside the view and draws the
bands and labels on visible faces. After a hitch the warehouse runs at most
four 120 Hz ticks before polling input and drawing again. If the machine
stays below 30 FPS, simulation time slows down.

Start in the full warehouse with the following command.

```sh
./build/marvin run examples/playground/main.marv -- --warehouse
```

Add `--snapshot --debug` to capture the scripted blast at tick 84.

## Inspect a collision

Throw straight ahead, wait for the centre target to fall and press **I**.
Each press jumps back to the previous significant ball impact. The pink
marks on the timeline show those impacts. Step back one tick to see
the pin intact, then step forward to see the break.

![Impact Hall paused on the centre pin impact](debug.png)

| Key | Action |
| --- | --- |
| **F3** | Toggle the live inspector. Pausing or replaying always shows it. |
| **F4** | Cycle through collider outlines, axis-aligned bounds and contacts without outlines. |
| **P** | Pause or resume live control. Resuming from the past discards the later recording. |
| **Left / Right** | Step one 120 Hz tick. Hold **Shift** to move one second. Right at the end simulates with neutral input. |
| **Home / End** | Seek to the oldest or newest retained tick. |
| **Enter** | Replay from here, or replay the last three seconds at the end. Press again to pause playback. |
| **T** | Toggle slow motion during live play or replay. |

The inspector shows the original solver time in microseconds for each
tick. It also shows event and sleeping body counts. White lines show
contact normals, pink shows impulse, cyan shows velocity and orange
shows joint connections. The pink marker on an impact identifies its
position. The impact panel reports normal impulse in newton-seconds
and approach speed in metres per second.

[Replay](replay.marv) keeps up to ten seconds of input and profiling
samples. A checkpoint every 30 ticks limits seeks to 29 simulated steps.
The oldest quarter second expires together when the ring fills. Resetting
or switching trials clears history. [The inspector](inspect.marv) draws
the physics library's world-space lines in the software framebuffer.

## How it works

[hall.marv](hall.marv) runs the mixed solver at 120 Hz. Sphere IDs precede
box IDs. The floor anchors the limited hinge and three breakable pin joints.
The player uses an upright dynamic capsule to exchange impulses with props,
plus a mesh walker for stairs and platform carry. A crush respawns the player.
The lift uses a kinematic box. World casts select objects and check ball
clearance. A force-limited spring keeps held objects in the simulation.

[draw.marv](draw.marv) projects the same box corners used for collision into
a 960 × 540 software framebuffer. The shadows are projected onto the floor
and the balls use camera-facing discs. Trim, signs and lights are decorative.
[main.marv](main.marv) owns the window, input, clock and arena reset.

## Repeatable checks

From the repository root, run the simulation checks without a display, save
a PNG in the current directory, or exercise a real window for 60 frames.
The window check fires a scripted shot and requires the centre pin to break.
Add `--compare` to run the four-ball trial instead. The stress test checks
the 120 Hz simulation budget across two original replays, a trial with
the player, a recording trial, a drive over the jump and a ragdoll recovery trial.

The warehouse test crosses the front row of all three stacks. It budgets
16.67 ms for two simulation ticks, recording and software drawing per frame,
excluding window presentation. Each 60-frame window must meet that budget
at the 95th percentile. It also checks for solver resets, candidate overflow,
unexpected respawns and allocations during the run.

```sh
./build/marvin run examples/playground/test.marv
./build/marvin run examples/playground/stress.marv --count-memory
./build/marvin run examples/playground/main.marv -- --snapshot --compare
./build/marvin run examples/playground/main.marv -- --snapshot --debug
./build/marvin run examples/playground/main.marv -- --smoke
```

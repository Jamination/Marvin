# Impact Hall

Run from the Marvin repository root on Linux or Windows with a graphical desktop.

```sh
./build/marvin run examples/playground/main.marv
```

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
the 120 Hz simulation budget across the two original replays and one with the new player.

```sh
./build/marvin run examples/playground/test.marv
./build/marvin run examples/playground/stress.marv --count-memory
./build/marvin run examples/playground/main.marv -- --snapshot --compare
./build/marvin run examples/playground/main.marv -- --smoke
```

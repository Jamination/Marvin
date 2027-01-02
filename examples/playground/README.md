# Impact Hall

Run from the Marvin repository root on Linux or Windows with a graphical desktop.

```sh
./build/marvin run examples/playground/main.marv
```

![Impact Hall with the lift, stack, targets and hinge](preview.png)

Click to capture the mouse if paused. Throw straight ahead to break the middle
pin. Each orange bar in the top right represents one intact pin. Shots arc under
gravity. Aim a little higher at long range.

- **WASD** moves, the mouse looks around and **Space** jumps.
- **Left click** throws a ball. The ninth throw reuses the oldest ball.
- **E** pushes a nearby box at the point you aim at. Try the handle side of
  the teal door, then push the end of the domino line from the side.
- **T** toggles one-fifth speed. **R** rebuilds the hall and resets the player.
- **H** toggles the control strip. **Tab** pauses and releases the mouse.
  Click to resume. **F11** toggles fullscreen and **Esc** exits.

Walk left of the stack and climb the stairs. Wait for the yellow platform to
come down, walk onto it and ride up to the landing.

## How it works

[hall.marv](hall.marv) runs the mixed solver at 120 Hz. Sphere IDs precede
box IDs. The floor anchors the limited hinge and three breakable pin joints.
The character walks against a static triangle mesh and one local mesh per
moving box. The lift follows a prescribed path. The kinematic player pushes
with E and ignores loose balls. A crush respawns the player.

[draw.marv](draw.marv) projects the same box corners used for collision into
a 960 × 540 software framebuffer. The shadows are projected onto the floor
and the balls use camera-facing discs. Trim, signs and lights are decorative.
[main.marv](main.marv) owns the window, input, clock and arena reset.

## Repeatable checks

From the repository root, run the simulation checks without a display, save
a PNG in the current directory, or exercise a real window for 60 frames.
The window check fires a scripted shot and requires the centre pin to break.

```sh
./build/marvin run examples/playground/test.marv
./build/marvin run examples/playground/main.marv -- --snapshot
./build/marvin run examples/playground/main.marv -- --smoke
```

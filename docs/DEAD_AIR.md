# Marvin priorities from Dead Air

The game exposed a silent variable shadow, CPU costs in the renderer and gaps in the library. Keep the small, self-contained toolchain and use the game as a regression workload.

| Priority | Work | Acceptance check |
| --- | --- | --- |
| Critical | [Shadowing diagnostics](DIAGNOSTICS.md#w0007-shadowed-variable) — implemented | Catch an accidental inner `col := ...` in a renderer with an actionable warning. |
| Very high | [Native shader programming](SHADERS.md) — vertex, fragment, uniforms, textures, storage and compute implemented | Compile a typed Marvin vertex and fragment pair, validate the generated shader modules and draw an offscreen test image. |
| Very high | [Built-in profiler](PROFILING.md) — implemented for native programs | Identify expensive functions by time and call count without editing the application. |
| Very high | [Accelerated presentation](std/gfx.md) — implemented with [offscreen mesh drawing](std/gpu.md) | Present a low-resolution framebuffer at fullscreen with correct aspect ratio on Linux and Windows. Build toward buffers, textures, render targets and pipelines. |
| High | [Thread pool](std/jobs.md) — implemented | Reuse workers across frames with a parallel range API and a serial fallback. |
| High | [Formatter](DETAILS.md#marvin-fmt) — implemented | Expand partially multiline statement blocks consistently while preserving comments, opt-outs and idempotence. |
| Medium | [Networking conveniences](std/lan.md) — implemented | Expose local address discovery, packet serialization, connection management and LAN discovery. |

## Follow-up report

All seven initial acceptance checks now have an implementation. Dead Air uses
the new worker pool and networking helpers, with a separate experiment for
moving the world geometry to Vulkan.

### Worker pool and game timing

Both builds used the same final compiler, default settings, eight available
lanes and the same four-scene camera sweep with 360 frames per run. Six
paired runs alternated which build ran first. These are uncapped renderer
measurements without window submission, audio or frame pacing.

| Build | Median FPS across runs | Run range | Frames over 16.67 ms |
| --- | ---: | ---: | ---: |
| Original game workers | 173.18 | 172.00–174.25 | 0 / 2,160 |
| Final game with std.jobs | 172.53 | 167.34–175.72 | 0 / 2,160 |

The 0.38% difference is small compared with run-to-run variation. A preliminary
five-run comparison suggested a speedup, which did not hold up under the
matched rebuild. The main benefit is that games can share worker startup,
range scheduling, synchronization, scratch reclamation and shutdown. Dead Air
retains the per-lane depth buffers needed by its rasterizer.

### GPU geometry experiment

The [mesh API](std/gpu.md) moves reusable device, buffer, image and pipeline
code from the Vulkan example into the library. The example now consumes the
same code. Marvin vertex shaders accept a final `mat4` push constant for the
camera transform. The mesh test checks depth ordering and translation against
pixels read back from the GPU.

Dead Air uploaded 569,766 static faces once. The benchmark submitted visible
ranges from the same four camera sweeps to an RTX 2060 at 480×270. Each sample
timed command recording, submission, depth-tested drawing, a GPU fence and an
RGBA copy to the CPU. Upload, visibility selection and camera preparation were
outside the timed interval. Three runs of 360 frames gave the following results.

| Run | Median | P95 | P99 |
| --- | ---: | ---: | ---: |
| 1 | 2.143 ms | 2.405 ms | 3.084 ms |
| 2 | 2.226 ms | 2.942 ms | 3.408 ms |
| 3 | 2.145 ms | 2.439 ms | 2.759 ms |

A separate validation run passed. This experiment draws vertex colours and
depth. It omits the moving entities, torch, shadows, material shading, bloom,
HUD and presentation. The normal game keeps the full CPU renderer with GPU
presentation. Comparing this isolated pass with full-game FPS would overstate
the benefit. To repeat, run `marvin test gpu_scene.marv --filter "GPU world"`
from Dead Air.

### Formatting and networking

Multiline blocks now separate their contents from the braces. The formatter
continues to check token and comment preservation and idempotence. The tree
test also rebuilds the compiler from formatted sources.

The join screen can search for a host with Tab or a click. It fills in the
first matching address and waits for the player to connect. Manual IPv4 entry
still works. Direct and discovery handshakes passed between separate processes
on loopback. Both combinations of old and new protocol implementations
validated a client photograph. Physical LAN broadcast across two machines
was not exercised. Discovery and game packets remain unauthenticated.

### Verification

- Deterministic bootstrap passed, including the Windows compiler build.
- Linux conformance passed 1,291 tests with 22 skipped. The separate tree check passed.
- WebAssembly passed 858 tests with 65 skipped. UDP discovery requires native sockets.
- Windows under Wine passed all three build modes for each of the jobs and LAN tests.
- Dead Air passed 12 tests and both native targets built. Ten of eleven preview images
  were byte-identical. Only the join screen gained the LAN control.

## Dead Air presentation benchmark

The 480×270 CPU renderer fed a 1920×1080 fullscreen window on an NVIDIA
GeForce RTX 2060. The display was Xwayland on a private headless Weston
compositor with the NVIDIA GL renderer. Each run swept the same four scenes
(car, trail, entrance, mine) at 90 frames each, paced at 60 Hz, with default
quality settings and audio disabled. The run order rotated to give each
presenter a turn in each position. Validation was disabled for timing.

| Presenter | Median submission | P95 submission | Median frame | P95 frame | Frames over 16.67 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Marvin software | 4.731 ms | 7.031 ms | 12.355 ms | 15.308 ms | 16 / 1,080 |
| Dead Air XRender | 0.379 ms | 0.519 ms | 8.618 ms | 11.068 ms | 0 / 1,080 |
| Marvin Vulkan | 0.228 ms | 0.288 ms | 8.481 ms | 10.776 ms | 2 / 1,080 |

Each timing is the median of three per-run statistics. Deadline misses are
summed. Submission measures time in the presentation call, including waits.
Frame time includes submission and excludes pacing. These CPU measurements
cannot establish input-to-display latency, GPU completion time or scanout.
The new path cuts submission time by 95% against software and 40% against the
game's existing XRender path. Whole-frame time fell by about 1.6% against
XRender. Geometry and shading still run on the CPU. The next useful rendering
benchmark would move a scene pass to the GPU and measure that separately.

Run from the Dead Air source directory with a Vulkan-capable display. Check
the final presenter in each run so fallback is visible.

```sh
marvin build main.marv -o dead-air
for modes in "software native vulkan" "native vulkan software" "vulkan software native"
do
    for mode in $modes
    do
        ./dead-air --benchmark-window "$mode" --silent
    done
done
```

### Per-run results

All times below are microseconds.

| Run | Submit median | Submit P95 | Submit P99 | Frame median | Frame P95 | Frame P99 | Misses |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 software | 4796 | 7210 | 8514 | 12355 | 15656 | 17257 | 8 |
| 1 native | 356 | 477 | 577 | 8310 | 10795 | 12159 | 0 |
| 1 vulkan | 238 | 323 | 1008 | 8422 | 10749 | 16357 | 2 |
| 2 native | 379 | 519 | 635 | 8618 | 11388 | 12595 | 0 |
| 2 vulkan | 228 | 288 | 836 | 8481 | 10828 | 13788 | 0 |
| 2 software | 4533 | 7024 | 8869 | 12192 | 14671 | 16083 | 3 |
| 3 vulkan | 221 | 286 | 875 | 8648 | 10776 | 13198 | 0 |
| 3 software | 4731 | 7031 | 7784 | 12665 | 15308 | 17107 | 5 |
| 3 native | 390 | 527 | 607 | 8730 | 11068 | 11601 | 0 |

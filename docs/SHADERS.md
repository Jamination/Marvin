# Native shaders in Marvin

Write an ordinary Marvin function, test it on the CPU and compile it directly
to [SPIR-V 1.0](https://registry.khronos.org/SPIR-V/specs/unified1/SPIRV.html)
for Vulkan. The compiler needs no GPU, external shader compiler or Vulkan SDK.
The [runtime example](../examples/shader/runtime.marv) uses Vulkan 1.3 to
compare textured draws and particle updates with CPU results, check shadow
filtering and derivatives, and verify cross-lane data exchange.

## Try it

From the repository root, rebuild the example binaries and run the comparison.

```sh
bash examples/shader/build.sh
./build/marvin run examples/shader/runtime.marv
./build/marvin run examples/shader/batches.marv
./build/marvin run examples/shader/driven.marv
```

The script prints JSON interfaces for each build and runs `spirv-val` when
installed. The binaries are checked in so a regular Marvin build can
`embed("particles.comp.spv")`. Rebuild them after editing shader source.
For a sample image, `bash examples/shader/render.sh` draws the
[gradient](../examples/shader/gradient.marv) and saves `build/gradient.png`.

## Generate bindings and edit live

Use `--bindings NAME` in place of `--reflect` to print a Marvin module with
named host bindings for a graphics pair or a compute kernel. The
[material guide](std/material.md) walks through generation, live reloading
and the Afterglow scene. The generated layout tracks the shader interface
so edits that would invalidate existing bindings can be rejected safely.

## Check a graphics pipeline

Give both entry names from the same file. Without `-o`, Marvin validates the
pair in memory. With `-o PREFIX`, it writes `PREFIX.vert.spv` and
`PREFIX.frag.spv` after both stages compile and their interfaces match.

```sh
./build/marvin shader examples/shader/material.marv --vertex vertex --fragment fragment --binding-base 1 --json
./build/marvin shader examples/shader/material.marv --vertex vertex --fragment fragment --binding-base 1 -o build/material --reflect
```

- Varyings must agree in count, location and type. This deliberately catches
  unused vertex outputs as well as missing inputs. Built-in position and
  resources are excluded from the comparison.
- Vertex bindings begin at 0. In paired mode `--binding-base` sets the first
  **fragment** binding, regardless of flag order. A shared binding must
  have the same descriptor kind and Marvin layout in both stages. Names
  can differ. Matching types at the same binding refer to the **same
  resource**. Give independent resources different bindings.
- `--reflect` returns one JSON object with `vertex` and `fragment` interfaces.
  `--json` instead returns a diagnostics array, empty on success without
  warnings. E0903 reports the conflicting location or binding. Try omitting
  `--binding-base 1` above to see the camera and texture collide.
- Compile and interface errors leave both existing outputs untouched.
  The two filesystem writes are sequential. An I/O failure during the
  second write can leave only the first file updated.

## Debug a shader

Add `-g` to a stage or pair to embed the Marvin source path and complete
entry file, statement line and column mappings, and names for functions,
variables and resources in standard SPIR-V debug instructions. This also
works for compute. Inspect the module with a SPIR-V disassembler or GPU
debugger that reads these records. Support for stepping Marvin source
depends on the tool. Omit `-g` from distributed builds to keep source and
local paths private. Compiler diagnostics include the entry and reachable
helper call chain even without `-g`.

```sh
./build/marvin shader examples/shader/particles.marv --compute advance -g -o build/particles.debug.spv
spirv-dis build/particles.debug.spv
```

Use `--watch NAME` to display a fragment input or local as the output colour.
The shader evaluates its usual return expression, then reads the named
variable at that return. This preserves the pipeline interface. The
compiler resolves names in lexical scope, including shadowed locals.

```sh
bash examples/shader/render.sh --watch uv
./build/marvin shader examples/shader/material.marv --vertex vertex --fragment fragment --binding-base 1 --watch light -g -o build/watch
```

The first command saves `build/gradient-watch.png` with U in red and V in
green. The second builds a pair for the material example. Its light value
appears in grayscale. Pixels returning before the declaration appear magenta.

| Watched value | Fragment output |
| --- | --- |
| `bool` | Black or white, opaque |
| `f32` | Grayscale, opaque |
| `vec2` | Red and green, zero blue, opaque |
| `vec3` | RGB, opaque |
| `vec4` | Original RGBA, including alpha |
| Out of scope at a particular return | Opaque magenta |

A name missing at every return is an error. Helper-local values, resource
handles and arbitrary expressions cannot be watched directly. Assign the
value to an entry local first. Values follow normal attachment conversion
and blending, so remap negative values or large ranges for display on an
unsigned normalized target. `--reflect` adds a `watch` field to the fragment
interface for these builds. Remove `--watch` to restore the original colour.

## Compile one stage

```sh
./build/marvin shader examples/shader/material.marv --vertex vertex -o build/material.vert.spv --reflect
./build/marvin shader examples/shader/material.marv --fragment fragment --binding-base 1 -o build/material.frag.spv --reflect
./build/marvin shader examples/shader/particles.marv --compute advance --workgroup 64,1,1 -o build/particles.comp.spv --reflect
```

Select one unique, non-generic function defined in the input file. Each
binary exports `main`. A Marvin `main` is optional. The compiler type-checks
the program first, then walks the selected entry and its reachable helpers.
Use `--json` for diagnostics, including [E0903](DIAGNOSTICS.md#e0903-shader-subset)
for unsupported GPU code. Use `--reflect` separately for interface JSON on
successful compilation. The commands above compile each stage independently.

| Stage | Ordinary inputs | Result |
| --- | --- | --- |
| Vertex | Attributes at consecutive locations from 0 | Clip position as `vec4`, optionally followed by varyings in a tuple |
| Fragment | Interpolated varyings from location 0 | One `vec4` or a tuple of up to four `vec4` colours at consecutive locations from 0 |
| Compute | Optional `ShaderInvocation` with global `u32` fields `x`, `y`, `z` | No return value. Write storage slices. |

Location values are `f32`, `vec2`, `vec3` or `vec4`. A final plain `mat4`
vertex parameter is a 64-byte column-major push constant at offset zero.
It consumes no location or binding. See the [mesh](../examples/gpu/mesh.marv).

Vertex functions can call `vertex_index()` and `instance_index()` for the
Vulkan `u32` indices, including draw offsets. These built-ins do not consume
attribute locations. They require a GPU vertex invocation. Fragment tuple
outputs appear in reflection in attachment order. A fragment watch replaces
only location zero. Match the formats and count when creating the
[render targets](std/gpu.md#hdr-and-multiple-colour-targets).

## Descriptors and stage matching

Import `std.shader` for the CPU types and sampling function. Resource parameters
consume consecutive bindings in descriptor set zero, independent of locations.
The first binding defaults to 0. Set `--binding-base N` (0 through 65535) to
start elsewhere. Match the vertex `outputs` array to fragment `inputs`.
The built-in position is omitted from these arrays. Match every shared
binding by kind and layout, or give the stages disjoint ranges.

The [material](../examples/shader/material.marv) uses vertex binding 0 for
the camera. Its fragment interface with `--binding-base 1` is

```json
{
  "entry": "main", "stage": "fragment",
  "inputs": ["vec2"], "outputs": ["vec4"], "push_constant_bytes": 0,
  "bindings": [
    {"set": 0, "binding": 1, "name": "albedo", "type": "ShaderTexture", "kind": "combined_image_sampler"},
    {"set": 0, "binding": 2, "name": "tint", "type": "ShaderUniform[vec4]", "kind": "uniform_buffer"}
  ]
}
```

| Marvin parameter | Vulkan descriptor | Layout and access |
| --- | --- | --- |
| `ShaderUniform[vec4]` | Uniform buffer | Read `.value` at offset 0, 16 bytes |
| `ShaderUniform[mat4]` | Uniform buffer | Read `.value` at offset 0, four 16-byte columns |
| `ShaderMipTexture` | Combined image sampler | Trilinear mip chain, automatic or explicit level |
| `ShaderFloatImage` | Storage image | Compute read/write, `rgba32f`, mip 0 |
| `ShaderStorageImage` | Storage image | Compute read/write, `rgba8` UNORM, mip 0 |
| `ShaderShadow` | Combined image sampler | `sample_shadow(map, uv, reference)` compares depth at mip level 0 |
| `ShaderTexture` | Combined image sampler | `sample_2d(tex, uv)` returns `vec4` at explicit mip level 0 |
| `[]f32`, `[]u32`, `[]vec2`, `[]vec4` | Storage buffer | Runtime array at offset 0 with respective strides 4, 4, 8, 16 bytes |

Bind the underlying data. CPU slice headers and `ShaderTexture` structs
stay on the host. A CPU texture stores row-major float RGBA texels, width
and height. The reference sampler and [std.gpu](std/gpu.md) use nearest
filtering with clamp-to-edge addressing. Custom Vulkan samplers can differ.
Graphics stages can read storage. Only compute can write it. Pad triples
to `vec4` because CPU and GPU arrays of `vec3` can have different strides.

## Mipmapped sampling

Use a `ShaderMipTexture` for trilinear filtering. A `ShaderTexture` retains
its original nearest, level-zero behaviour. The paired-stage checker treats
the two sampler types as different binding contracts.

- `sample_lod(tex, uv, level)` takes normalized `vec2` coordinates and an
  explicit `f32` level in any shader stage. With `GPU_MIP_SAMPLER`, level 0
  is full resolution, 1 is the next smaller level and 0.5 blends the two.
  Levels clamp to the available chain. The CPU reference takes an array
  of `ShaderTexture` levels ordered from largest to smallest and uses
  bilinear filtering within each level.
- `sample_auto(tex, uv)` lets the GPU choose the level from screen-space
  derivatives. It has the same fragment-stage and uniform control-flow
  rules as `fwidth`. Calling it on the CPU panics.

See [mips.marv](../examples/shader/mips.marv) for a shader that puts four
different sampling modes into the output channels. See the [GPU guide](std/gpu.md#images-and-mipmaps)
for texture generation, binding and readback.

## Storage images

A compute entry can mix `ShaderStorageImage` and `ShaderFloatImage`
parameters. Floating-point images store four full-precision channels per
texel, preserving signed and high dynamic range values. Construct a CPU
float image from a row-major `[]vec4` and two `u32` dimensions. The
[visibility example](../examples/shader/visibility.marv) reads both formats
and writes a tone-mapped result. For RGBA8 images, use the following rules. Use `image_width`
and `image_height` for the actual level-zero extents. Both return `u32`.
`image_read(img, x, y)` returns normalized RGBA as a `vec4`.
`image_write(img, x, y, value)` converts back to RGBA8. Coordinates are
unsigned integer texel positions. Out-of-range reads return zero and
out-of-range writes have no effect. On the CPU construct the image from a
row-major byte slice and its width and height. Provide four bytes per pixel.

```marvin
use std.shader

fn resize(id: ShaderInvocation, t: ShaderMipTexture, dst: ShaderStorageImage) {
    uv := (vec2(f32(id.x), f32(id.y)) + 0.5) /
        vec2(f32(image_width(dst)), f32(image_height(dst)))
    image_write(dst, id.x, id.y, sample_lod(t, uv, 2.0))
}
```

Use distinct source and destination images when neighbouring invocations
could overwrite values needed by each other. An image has undefined initial
contents on the GPU. Write all texels before reading them. The
[image processing example](../examples/shader/process.marv) uses two images
with their roles reversed between dispatches.

## Shadow maps

`sample_shadow(map, uv, reference)` asks whether a point is visible from
the light. With the default comparison sampler it returns 1.0 when the
reference depth is less than or equal to the stored depth, otherwise 0.0.
Use normalized texture coordinates and Vulkan depth in [0, 1]. Subtract a
small bias from the reference to reduce self-shadowing. The default
sampler clamps at the edges. Test the light frustum explicitly when
points outside it should be fully lit.

The CPU reference takes `ShaderShadow{depths, width, height}` with row-major
`[]f32` depths. On the GPU bind a comparison sampler and depth image.
A regular colour texture and a comparison texture cannot share a binding,
even though both use a combined image sampler.

The [shadow example](../examples/shader/shadows.marv) includes a depth-only
vertex entry and a directional light material. The material projects world
positions into light space and averages four comparisons for a softer edge.
Its parameters are inverse map width, inverse map height, constant bias and
slope bias. The [GPU guide](std/gpu.md#shadow-passes) explains the two passes.

```sh
./build/marvin shader examples/shader/shadows.marv --vertex light_vertex -o build/depth.vert.spv
./build/marvin shader examples/shader/shadows.marv --vertex project --fragment shade_shadow --binding-base 1 --reflect -o build/filtered
```

## Screen-space derivatives

In fragment shaders, `ddx(v)` and `ddy(v)` measure change across neighbouring
fragments along screen X and Y. `fwidth(v)` adds their absolute values.
All three operate component by component on `f32`, `vec2`, `vec3` and `vec4`
and return the input type. For example, adapt a transition to the pixel
footprint of a signed distance field.

```marvin
use std.shader

fn coverage(distance: f32) -> vec4 {
    width := max(fwidth(distance), 0.00001)
    alpha := 1.0 - smoothstep(-0.5 * width, 0.5 * width, distance)
    return vec4(1.0, 1.0, 1.0, alpha)
}
```

Compute derivatives before early returns and outside loops, branches and
short-circuited operands. Marvin conservatively rejects these contexts even
if a particular condition happens to be uniform. The same check applies
when a helper calls a derivative. A single CPU invocation lacks neighbouring
fragments, so these functions panic on the CPU.

## Compute

```marvin
use std.shader

fn scale(id: ShaderInvocation, values: []f32, gain: ShaderUniform[vec4]) {
    i := id.x
    if i >= u32(len(values)) { return }
    values[i] *= gain.value.x
}
```

Reflection includes `workgroup`, defaulting to `[64,1,1]`. The compiler
accepts positive dimensions with product at most 1024 and Z at most 64.
Check the target device's limits too. Dispatch counts are groups. For
67 particles and 64 lanes per group, launch two groups. Use distinct output
indices per invocation.

GPU slice length comes from the bound descriptor range. Out-of-range GPU
reads yield zero and writes are skipped. Unsigned division and remainder
by zero yield zero on the GPU. Shift counts use the low five bits. Ordinary
CPU code retains its usual bounds and divide-by-zero panics. Guard the
operation explicitly for portable CPU execution. See [particles](../examples/shader/particles.marv)
and the deliberate [GPU bounds probe](../examples/shader/bounds.marv).

### Sharing data within a workgroup

`local_index()` returns a zero-based linear lane number with X varying
fastest. `workgroup_size()` returns the product of the three dimensions.
Both return `u32`. In the compute entry, declare shared storage with
`tile := shared_u32()`, `shared_f32()`, `shared_vec2()` or `shared_vec4()`.
Each declaration creates a separate array with one element per lane.
It consumes no descriptor binding. Reflection reports their combined size
in `shared_bytes`. Marvin limits the total to 16 KiB per workgroup.
Shared arrays have the same bounds guards as storage slices. Initialize
every element that another lane will read.

```marvin
use std.shader

fn neighbour(id: ShaderInvocation, data: []f32, output: []f32) {
    tile := shared_f32()
    lane := local_index()
    tile[lane] = data[id.x]
    workgroup_barrier()
    output[id.x] = tile[(lane + 1) % workgroup_size()]
}
```

Dispatch this example in one dimension. Every lane reaches the barrier,
including lanes outside the input range, which contribute zero. For a
partially filled group the last active lane may read a padded zero.
The [exchange example](../examples/shader/exchange.marv) demonstrates a
second barrier after writes to a storage buffer.

`workgroup_barrier()` waits for the entire group and makes earlier shared
array, storage image and storage buffer writes visible to its lanes. Place barriers and
shared declarations directly in the compute entry outside branches and
loops, before any early return. If some lanes have no work, guard their
calculations and let all lanes continue to the barrier. A barrier cannot
order different workgroups or resolve concurrent writes to one element.
Use separate synchronized dispatches for global dependencies. Workgroup
operations panic on the CPU.

### GPU atomics

Compute entries accept Marvin's existing atomic syntax on `[]u32` storage
buffers and `shared_u32()` arrays. Pass the address of a directly indexed
element. Other pointers, floating-point atomics and image atomics are
unsupported.

```marvin
use std.shader

fn histogram(id: ShaderInvocation, bins: []u32, values: []u32) {
    if id.x >= u32(len(values)) { return }
    bucket := values[id.x] & 255
    atomic_add(&bins[bucket], 1)
}
```

Initialize all 256 bins to zero before dispatch. For contended counters,
[paint](../examples/shader/process.marv) shows how to aggregate within a
workgroup before adding one total per group.

| Operation | GPU result and ordering |
| --- | --- |
| `atomic_load(&a[i])` | Current value, acquire |
| `atomic_store(&a[i], v)` | No result, release |
| `atomic_add`, `atomic_sub`, `atomic_swap`, `atomic_and`, `atomic_or`, `atomic_xor` | Previous value, acquire-release |
| `old, ok := atomic_cas(&a[i], expected, replacement)` | Previous value and whether the exchange succeeded, acquire-release on success and acquire on failure |

GPU scope is workgroup for shared arrays and device for storage buffers.
The CPU's sequential consistency guarantee does not extend to GPU shaders.
Out-of-range atomics do nothing and return zero where applicable. An
out-of-range compare-and-swap returns `(0, false)` even for expected zero.
Ordinary CPU indexing retains bounds checks. Avoid concurrent atomic and
ordinary accesses to the same word. An atomic operation cannot make other
workgroups reach a synchronization point. Use a subsequent dispatch for
a phase that requires all groups to finish.

## Supported code

- Use `f32`, `u32`, `bool`, float vectors and `mat4`. Use explicit types
  for integer locals and casts between `u32` and `f32`. GPU integers and loop
  counters are unsigned 32-bit values. Keep arithmetic in range when
  comparing with a wider CPU counter.
- Use file constants, `:=`, typed locals, assignment, compound assignment,
  component writes on local vectors, constructors and swizzle reads.
  Matrix multiplication supports `mat4 * vec4` and `mat4 * mat4`.
- Use short-circuit logic, comparisons on scalars, `if` statements and
  expressions, early returns, `while`, `loop`, half-open `for i in 0..n`,
  `break` and `continue`. Ensure loops terminate.
- Helpers in the entry file take values and return one value. Pass sampled
  colours or loaded elements to helpers. Access resources directly in the
  entry. Recursion, overloaded and generic helpers, allocation, I/O, arbitrary
  pointers and host library calls are unsupported.
- Math includes dot, cross, length, length_sq, distance, normalize, reflect,
  min, max, clamp, saturate, lerp, step, smoothstep, abs, sign, trunc, floor,
  ceil, fract, radians, degrees, trigonometry, powers, logarithms and square
  roots where a matching Marvin overload exists. Zero vectors normalize to
  zero. Floating-point rounding can differ across devices. Compare with a
  tolerance and keep inputs within each operation's domain.

Single-stage invocations skip cross-stage checks. Use paired mode in CI.
Pipeline creation, device limits, resource lifetimes and synchronization remain
the renderer's responsibility. The [GPU guide](std/gpu.md) covers the
synchronous helpers and lower-level Vulkan path.

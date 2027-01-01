# std.gltf

Load a self-contained [glTF 2.0 binary](https://github.com/KhronosGroup/glTF/blob/main/specification/2.0/Specification.adoc) without a GPU or scene hierarchy. Keep the input alive while using the parsed document or its encoded textures.

```marvin
bytes, ok := read_bytes("assets/models/ship.glb")
assert ok
model, problem := glb_parse(bytes)
assert problem == "", problem
part, reason := glb_primitive(&model, 0, 0)
assert reason == "", reason
```

- `glb_parse` reads a JSON chunk and one BIN chunk. Inspect `model.root` with [std.asset](asset.md)'s JSON accessors. Primitives and animation channels decode on demand. Check each error string.
- `glb_primitive` selects mesh and primitive indices. The result has positions, optional normals and UVs, and u32 triangle indices. Non-indexed geometry receives sequential indices. Interleaved float attributes and unsigned 8/16/32-bit indices are supported. Positions are in mesh space. Apply node transforms in your own code.
- `part.material` supplies base colour, metallic and roughness factors and optional encoded PNG or JPEG base-colour bytes. Use `display_texture` to upload those bytes. Expand indices into GpuVertex records or use [gpu_mesh_create](material.md) for indexed input. The shader chooses how to interpret the second vec4.
- `glb_track(&model, animation, channel)` returns a target node index, path, key times in seconds and values. `glb_sample(&track, seconds)` clamps at the ends and returns a vec4. Use xyz for translation or scale, and xyzw for quaternion rotation. LINEAR rotation uses spherical interpolation. STEP holds the preceding key.

This is a runtime subset for exported game assets. Use triangles, float attributes, TEXCOORD_0 and embedded images. External resources, sparse accessors, required extensions, skinning, morph targets, cubic animation and complete PBR material rendering are outside this API. Additional unrequested attributes are ignored. The loader checks ranges when decoding each requested view. It is not a complete glTF validator.

## Draw a textured primitive

In the [3D template](../PROJECTS.md), replace the mesh shader with this pair.
The second vertex field carries texture coordinates. This example displays
the base texture as stored and leaves lighting and the material factors to you.

```marvin
use std.shader

fn vertex(p: vec4, coords: vec4, transform: mat4) -> (vec4, vec2) {
    return (transform * p, coords.xy)
}

fn fragment(uv: vec2, tex: ShaderMipTexture) -> vec4 {
    return sample_auto(tex, uv)
}
```

Pass `[]i32{GPU_MIP_SAMPLER}` as the descriptor kinds to display_open.
Use the following helper once during loading for a primitive with an embedded
base-colour image.

```marvin
use std.display
use std.gltf

fn upload_part(d: *GpuDisplay, part: *GlbPrimitive) -> (GpuBuffer, GpuImage) {
    assert len(part.uv) == len(part.positions) && len(part.material.texture) > 0
    vertices := alloc[GpuVertex](len(part.indices))
    for i, index in part.indices {
        k := i64(index)
        uv := part.uv[k]
        vertices[i] = GpuVertex{vec4(part.positions[k], 1.0), vec4(uv.x, uv.y, 0.0, 0.0)}
    }
    mesh, reason := display_mesh(d, vertices)
    assert reason == "", reason
    texture, why := display_texture(d, part.material.texture, true)
    assert why == "", why
    return (mesh, texture)
}
```

Prepare the ranges and bindings once. The transform maps mesh coordinates to clip space.

```marvin
mesh, texture := upload_part(d, &part)
ranges := []GpuRange{GpuRange{0, u32(len(part.indices))}}
resources := []GpuResource{gpu_mipmapped(&texture)}
// Inside the event loop
failure := display_draw(d, &mesh, ranges, transform, resources)
assert failure == "", failure
```

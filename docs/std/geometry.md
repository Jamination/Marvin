# std.geometry

These helpers extend the built-in [math](math.md) types. Matrices multiply column vectors. Use clip depth 0 to 1.

```marvin
view_projection := perspective_vk(1.0, 16.0 / 9.0, 0.1, 100.0) * look_at(vec3(0,0,4), vec3(0.0), vec3(0,1,0))
visible := intersects(frustum(view_projection), Sphere{vec3(0.0), 1.0})
ray := picking_ray(inverse(view_projection), vec2(0.0))
```

- `frustum(matrix)` extracts six inward planes. `intersects(frustum, sphere)` and `intersects(frustum, box)` conservatively reject objects outside a plane. They can return true near a corner even when the object misses it.
- `transform_bounds(matrix, box)` computes world AABB bounds under affine transforms, including shear or negative scale. `intersects(box, sphere)` includes contact.
- `picking_ray(inverse_view_projection, ndc)` starts at the near plane. For perspective_vk the upper-left pixel maps near (-1,-1) and the center to (0,0).
- `ray_triangle(ray, a, b, c)` returns ray parameter, barycentric weights in vertex order and a hit flag. Both faces count. A unit direction gives distance. Check the flag before using the other results.

## Contacts and sweeps

```marvin
use std.geometry

fn main() {
    player := Sphere{vec3(-3, 0, 0), 0.5}
    wall := Aabb{vec3(0, -2, -2), vec3(0.1, 2, 2)}
    motion := vec3(5, 0, 0)
    h := sweep(player, motion, wall)
    assert h.hit && h.fraction == 0.5
    player.center += motion * h.fraction
    c := contact(player, wall)
    assert c.hit && c.depth == 0.0
}
```

Both arguments can be a `Sphere` or an `Aabb` in any order. Supply finite
coordinates and displacements at ordinary game scale. Zero radius and zero
box widths are valid. Negative radii or reversed bounds give a miss.

- `contact(a, b)` returns a `Contact`. Check `hit` first. Move **a** by
  `normal * depth` to remove penetration. A touch has depth zero. The normal
  is unit length. For equal escape distances prefer X, then Y, then Z and
  the positive direction for a sign tie. Coincident spheres use +X.
- `sweep(a, motion, b)` returns a `SweepHit` with the same fields and a
  `fraction` from zero to one. Translate **a** by `motion * fraction` to
  reach the first contact. For two moving objects pass their relative
  displacement, then advance each by its own displacement times that fraction.
  Initial contact counts even when stationary or separating. Check the sign
  of `dot(motion, normal)` before bouncing. Only initial overlap has depth.
- The sphere vs box sweep tests the rounded edges and corners by splitting
  the path where it crosses face planes. It uses double precision for the
  quadratic root. The public shapes and results use single precision.
- `sphere_bounds(s)` gives a sphere's enclosing box. All these queries use
  stack or caller storage.

## Spatial queries

Call `index := box_index(capacity)` once. `index.rebuild(boxes)` copies the
bounds into that storage and sorts by minimum X, breaking ties by original
array index. Supply ordered bounds and stay within capacity. Rebuild after
moving objects. A fresh empty index has no matches.

| Operation | Result |
| --- | --- |
| `index.query(region, ids)` | Total touching or overlapping boxes. Writes up to `len(ids)` original indices. A larger result means the output was truncated. |
| `index.cast_segment(origin, motion)` | Closest input index and `SweepHit` over the segment, or `-1` and a miss. The lower index wins equal fractions. |
| `it := index.box_pairs()` then `i, j, ok := it.next_pair()` | Each overlapping pair once with `i < j`. Stop when `ok` is false. Finish before rebuilding. |

Rebuild takes O(n log n). Queries scan up to the end of the relevant X range.
Pair iteration stops each inner scan once boxes cease to overlap along X.
Many boxes sharing that axis can still take quadratic time. Shape tests
can discard false positives from enclosing boxes. No query grows the index.

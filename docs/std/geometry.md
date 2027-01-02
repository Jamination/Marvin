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

For incremental updates by object ID, nearest objects, octrees, quadtrees
and hash grids, see [std.spatial](spatial.md).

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

## Dynamic AABB tree

Use a fixed-capacity tree when many boxes move short distances between
queries. Array indices are stable collider IDs. Zero is a valid ID.
The internal tree reserves slot zero for an empty link.

```marvin
tree := aabb_tree(len(boxes), 4096, 0.05)
pairs := tree.tree_pairs(boxes)
loop {
    i, j, ok := pairs.next_pair()
    if !ok { break }
    // Each touching or overlapping pair appears once with i < j.
}
```

`tree_pairs` refits the tree and borrows the exact bounds. Finish iterating
before editing the bounds or refitting again. The tree keeps padded leaves,
rebalances after insertion and removal, and updates cached pairs involving
changed leaves. Iteration checks exact bounds in ascending ID-pair order.
If `tree.overflow` is true, the iterator scans all pairs in that order.
No refit or query allocates. A changed body count rebuilds the tree.

For region queries call `tree.refit(boxes)` or `tree.refit(boxes, omit)`
with one boolean per box to omit disabled slots. `tree.query(region, ids)`
returns the total candidate count and fills as many IDs as fit. Test those
IDs against your current bounds to reject padding. Traversal order can
change as the tree balances. A zero tree can be queried as empty.
Use the constructor before adding boxes.

## Oriented boxes

An `Obb` holds a world `center`, local `half` extents and a quaternion
`rotation`. The zero quaternion is treated as identity. Convert an AABB
with `oriented_box(box)`. Use `obb_bounds(box)` for an enclosing AABB and
`closest_point(box, p)` for a point in or on the box.

`contact(a, b)` accepts two oriented boxes or an oriented box paired with
an AABB or sphere in either order. Box pairs test the six face normals
and nine edge cross products. Nearly parallel edges with squared cross
length below 1e-12 are skipped. `sweep(sphere, motion, box)` casts in the
fixed box's local frame. Extents must be nonnegative.

`box_manifold(a, b)` returns a `BoxManifold` with the separation normal
for the first box, penetration depth and world-space `points[..count]`.
Zero points means no contact. Clipping the incident face against the
reference face gives up to eight points. An edge pair gives one midpoint
between the closest points on the two edges. An optional third argument
admits small positive gaps with zero penetration depth.

Use `sweep_rotating(a, da, turn_a, b, db, turn_b)` for two oriented boxes
or `sweep_rotating(sphere, motion, box, box_motion, turn)` for a sphere and
a box. Supply total displacements over the interval. Each turn vector
gives a world-space axis with magnitude in radians. For example,
`vec3(0, PI, 0)` turns halfway around Y. Use
`moved_box(box, motion, turn, fraction)` to evaluate a pose.

A `RotationCast` reports `hit`, `fraction` in [0, 1] and the normal for the
first shape at impact. Gaps up to 0.00001 count as hits. Check `limited`
before treating a miss as clear. If progress stalls or 64 iterations run
out, the fraction gives the conservative advance reached so far. Recast
the remaining motion from that pose.

For a shape mounted away from its rotation centre, use `sweep_orbit(a, b)`.
Each `OrbitShape` contains an initial world-space `shape: Obb`, a world
`pivot`, its linear displacement `motion` and a world-axis `turn` vector.
A positive `radius` selects a sphere at `shape.center`. Add a positive
`half_segment` for a capsule along the rotated local Y axis.
`orbit_capsule(o)` returns its world endpoints and radius. Zero radius
and zero half length select the box. Set `pivot` to the initial centre for rotation in place. The result
uses the same `RotationCast` limits as `sweep_rotating`.

## Convex hulls

`convex_hull(points)` builds an outward-facing triangulated surface from
4 to 64 local-space points. It allocates its own vertices and faces.
Duplicate points and interior points are allowed. Empty faces indicate
invalid input, including collinear or coplanar sets. Keep input near its
local origin. The builder uses a tolerance of about one millionth of
the cloud's extent. The result stores local bounds and an inner radius
for the physics sweep threshold.

Set `OrbitShape.hull` or `OrbitShape.mesh` to a pointer to a built hull
or triangle mesh. The local origin goes to `shape.center` and
`shape.rotation` orients the geometry. Leave `radius` zero. A mesh must
remain stationary. `orbit_bounds(o)` returns a world-space bounding box.

`surface_manifold(a, b)` returns up to eight contact points. An overload
accepts a gap tolerance and a preferred mesh normal, with zero vector
selecting the deepest face. Hull tests use face normals and edge cross
products as separating axes. Sphere tests use the closest surface point.
`sweep_orbit(a, b)` includes hulls and indexed meshes in its conservative
advancement. `sweep_surface(a, b, true)` skips initially non-closing mesh
faces for rigid-body motion. Check `limited` on all sweeps. Detailed
hull pairs cost more per axis, so use small point sets for moving bodies.

## Capsules and triangle meshes

`Capsule{a, b, radius}` uses the centres of the two hemispheres. Equal
endpoints give a sphere. `capsule_bounds(c)` returns its AABB.
`contact(c, other)` tests another capsule, a sphere or a `Triangle{a,b,c}`.
Triangle vertices are in world coordinates. The triangle is double-sided.
`closest_point(triangle, p)` includes edges and vertices. A sphere or
capsule can also be swept against an individual triangle.

`mesh := triangle_mesh(faces)` copies the triangle slice and builds a
bounding volume hierarchy (BVH) over the face bounds. It splits the
widest centroid axis at the median and stores up to four faces per leaf.
A query skips a whole subtree on a bounds miss. Segment, sphere, capsule
and rigid-body queries share the hierarchy. Each traversal uses a local
cursor with no heap allocations. Construction takes additional time and
linear storage. Keep the snapshot in a long-lived arena and rebuild it
when geometry changes. Each query returns `(face_index, SweepHit)` with
index -1 on a miss. Original input order breaks equal-time ties.

| Query | Behaviour |
| --- | --- |
| `mesh.cast_segment(origin, motion)` | First face along the finite segment. The normal points against travel. Parallel and degenerate triangles are skipped. |
| `mesh.cast_sphere(s, motion)` | First blocking face for a moving sphere. |
| `mesh.cast_capsule(c, motion)` | First blocking face for a translating capsule. Use a positive radius. |

Volume casts advance towards the nearest triangle feature along successive
separating normals. They ignore separating or parallel touches at the start
while retaining penetrations. Within the broad-phase candidates a gap of
0.00001 world units counts as contact. At the 32-iteration limit the cast
conservatively stops, so grazing motion can stop early. Very deep penetration
can require several corrections. Use [move_capsule](physics.md#character-movement)
to slide along blocking faces.

The [mesh benchmark](../../examples/physics_mesh_bench.marv) reports build
time separately from 4,096 segment casts and 4,096 capsule casts over
32,768 triangles. It verifies the original face IDs and checks allocation
counts when instrumented.

```sh
./build/marvin bench examples/physics_mesh_bench.marv --cpu native --runs 5
./build/marvin run examples/physics_mesh_bench.marv --cpu native --count-memory
```

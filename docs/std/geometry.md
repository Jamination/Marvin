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

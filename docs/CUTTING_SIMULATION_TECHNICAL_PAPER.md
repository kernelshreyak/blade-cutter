# A Real-Time Mesh Cutting Prototype in Godot 4

## Abstract

Real-time mesh cutting is a challenging problem that combines computational geometry, collision detection, mesh reconstruction, and rigid-body simulation. This paper presents a complete runtime mesh slicing system implemented in Godot 4.6 using only GDScript and the built-in physics engine. The system supports collision-driven cutting, triangle-plane clipping, interpolation of geometric attributes, reconstruction of closed intersection contours, cap generation, runtime mesh reconstruction, collision shape generation, and physical separation of resulting fragments.

The implementation is designed as an educational and reproducible prototype rather than a production-optimized solution. Particular emphasis is placed on algorithmic clarity, modular architecture, and numerical robustness. The resulting system can slice arbitrary manifold meshes in real time, generating watertight output geometry suitable for subsequent physical simulation.

The project demonstrates that a complete mesh-cutting pipeline can be implemented entirely within Godot's scripting environment without external geometry libraries or native extensions. The paper discusses the underlying algorithms, system architecture, implementation tradeoffs, current limitations, and potential directions for future development.

# Introduction

Interactive destruction and cutting systems are a long-standing challenge in computer graphics, game development, and physically based simulation. While modern game engines provide mature support for rigid-body dynamics, collision detection, and rendering, they typically do not include built-in facilities for runtime modification of arbitrary mesh topology. As a result, implementing convincing cutting behavior requires combining techniques from computational geometry, numerical simulation, and real-time physics.

A cutting operation differs fundamentally from conventional collision response. Instead of merely detecting contact between objects, the simulation must determine how a geometric surface intersects a solid volume, generate new boundary geometry along the intersection, reconstruct valid output meshes, and update the physical representation of the resulting fragments. These requirements make real-time mesh cutting significantly more complex than standard rigid-body interactions.

The objective of this project is to investigate whether a complete runtime mesh slicing pipeline can be implemented using only Godot 4.6 and GDScript, without external geometry libraries, native extensions, or custom engine modifications. The resulting prototype focuses on algorithmic correctness, modular system design, and educational value rather than production-level optimization.

The implemented system allows a user-controlled knife to slice arbitrary cuttable objects during runtime. When a valid cutting motion is detected, the target mesh is intersected by a cutting plane derived from the blade's orientation and motion. The mesh is then partitioned into two closed fragments through triangle-plane clipping, intersection loop reconstruction, cap generation, and mesh rebuilding. The original object is replaced by two independent rigid bodies that participate in the physics simulation as separate entities.

Several design goals guided the development of the prototype:

* Support real-time slicing of arbitrary manifold meshes.
* Preserve geometric continuity through watertight mesh reconstruction.
* Generate valid collision geometry for resulting fragments.
* Remain entirely within the standard Godot 4.6 toolchain.
* Maintain readable and well-structured code suitable for study and experimentation.

Although the current implementation is intended primarily as a technical demonstration, the underlying architecture provides a foundation for more advanced systems involving material properties, fracture mechanics, soft-body interactions, procedural destruction, and physically motivated cutting behavior.

The remainder of this paper describes the architecture of the system, the geometric algorithms used for mesh slicing, the integration with Godot's physics engine, and the limitations and future directions of the prototype.


## Architecture Overview

The simulation is split into four responsibilities:

```text
res://scripts/Blade.gd
```

Owns player input, blade velocity, cut plane construction, and collision/sweep checks.

```text
res://scripts/Cuttable.gd
```

Owns object-level slicing, replacement of the original rigid body, collision shape generation, mass assignment, separation impulses, damping, and cleanup.

```text
res://scripts/MeshSlicer.gd
```

Owns the geometry algorithm: triangle classification, clipping, cap generation, mesh construction, and volume estimation.

```text
res://scripts/DebugDraw3D.gd
```

Owns visualization of the cut plane and generated intersection edges.

This separation keeps the geometry algorithm independent from input and scene management. It also allows any `RigidBody3D` with `Cuttable.gd` and a `MeshInstance3D` child to participate in the cutting simulation.

## Blade Model and Cut Detection

The blade is controlled kinematically. Mouse motion moves the blade in the camera plane, while keyboard input controls orientation:

`W/S`: pitch

`A/D`: yaw

`Q/E`: roll

Arrow keys move the blade through the scene for coarse positioning. Up/Down move in camera depth, Left/Right move laterally, and Page Up/Page Down move vertically.

Blade velocity is estimated per physics frame:

```text
velocity = (current_position - previous_position) / delta_time
```

A cut is attempted only when blade speed exceeds the configured `min_cut_speed`. This avoids accidental slicing from resting contact and gives the user a clear speed-based interaction model.

The implementation also requires motion through the blade's cutting plane:

```gdscript
plane_cross_speed = abs(dot(velocity, blade_plane_normal))
```

The cut proceeds only when `plane_cross_speed >= min_plane_cross_speed`. This prevents a stationary blade, stale overlap event, or motion mostly along the face of the blade from splitting an object.

Two detection paths are used:

`Area3D` overlap detection handles normal contact when the blade intersects a target. Overlaps are sampled only after the current physics-frame velocity is computed, so touch alone does not trigger slicing.

A ray sweep from the previous blade position to the current blade position catches fast movement that could otherwise tunnel through a body between physics frames.

Continuous collision detection is enabled on cuttable bodies and generated pieces, but the ray sweep is still useful because the blade itself is kinematic and moved directly by input.

## Cutting Plane Definition

Each cut is represented by a plane:

```text
P = blade global position
N = blade local X axis in world space
```

The blade mesh is thin along local X, so local X is treated as the cutting plane normal. The plane equation is:

```text
dot(N, X - P) = 0
```

Before slicing, the plane is transformed from world space into the local coordinate system of the mesh being cut:

```gdscript
local_origin = inverse(body_global_transform) * world_origin
local_normal = inverse(body_basis) * world_normal
```

Performing the geometry operation in mesh-local space keeps generated vertices compatible with the original `ArrayMesh` data and avoids baking world transforms into the mesh.

## Triangle Classification

For each triangle vertex `v`, the slicer computes signed distance to the cut plane:

```text
d = dot(N, v - P)
```

A vertex is on the positive side when `d >= -epsilon` and on the negative side when `d <= epsilon`. A small epsilon absorbs floating-point noise near the cutting plane.

Triangles are handled in three cases:

Fully positive: copied unchanged to the positive output mesh.

Fully negative: copied unchanged to the negative output mesh.

Crossing: clipped against the plane, producing one polygon for each side.

Coplanar triangles are duplicated to both sides. They do not contribute cap edges because they already lie on the cut plane.

## Triangle-Plane Clipping

Crossing triangles are clipped with a Sutherland-Hodgman style pass over the triangle edges. Each edge can contribute:

A retained endpoint if it stays inside the requested half-space.

An interpolated intersection vertex if the edge crosses the plane.

For an edge from vertex `a` to vertex `b`, with signed distances `da` and `db`, the interpolation fraction is:

```gdscript
t = da / (da - db)
```

The generated vertex is:

```gdscript
position = lerp(a.position, b.position, t)
normal = normalize(lerp(a.normal, b.normal, t))
uv = lerp(a.uv, b.uv, t)
```

The current prototype uses only flat base-color materials, but UVs are still preserved where available. Keeping UV data in the pipeline makes the slicer compatible with textured meshes later.

The clipped polygon has either three or four vertices. It is triangulated with a simple fan because it comes from clipping one original triangle by a half-space and therefore remains convex.

## Intersection Segment Collection

Every crossing source triangle contributes one segment on the cutting plane. These segments are not merely debug output; they are the boundary curves used to create cap geometry.

The slicer records the two farthest distinct intersection points for a crossing triangle. This is important for near-coplanar edges, where numerical tolerance may temporarily produce more than two candidate points.

## Loop Reconstruction

Cap generation requires closed contours. The slicer converts unordered triangle intersection segments into one or more loops:

Segment endpoints are snapped to a small grid key. This merges endpoints that should be identical but differ by tiny floating-point errors.

An adjacency graph is built from snapped endpoints.

Edges are walked until they return to the starting key.

Loops with at least three unique points are kept.

For a valid closed manifold mesh, the plane intersection should form closed loops. A simple convex object cut once normally produces one loop. More complex manifold meshes can produce multiple loops if the plane crosses separate components or tunnels.

## Cap Triangulation

Each 3D loop is projected into a 2D coordinate frame on the cutting plane:

```gdscript
u = dot(point - plane_origin, tangent)
v = dot(point - plane_origin, bitangent)
```

Godot's `Geometry2D.triangulate_polygon()` triangulates the projected polygon. The resulting triangle indices are mapped back to the original 3D loop points.

Each cap triangle is emitted twice:

Positive output mesh gets a cap with normal `-plane_normal`.

Negative output mesh gets a cap with normal `plane_normal`.

This creates closed, watertight pieces rather than merely splitting the side triangles and leaving open holes. Cap triangles use a separate red base-color material so the cut surface is visually obvious.

Generated materials are double-sided as a defensive rendering choice. The geometric winding is still corrected per output side, but double-sided materials prevent visually missing faces while the prototype is being tuned.

## Mesh Reconstruction

The output meshes are built as non-indexed triangle arrays:

```gdscript
Mesh.ARRAY_VERTEX
Mesh.ARRAY_NORMAL
Mesh.ARRAY_TEX_UV
```

Non-indexed output intentionally duplicates vertices along clipped edges and caps. This is simpler and more correct for the prototype because cap vertices need different normals than adjacent side faces. It also avoids accidental smoothing across the cut boundary.

Original surface materials are preserved per source surface, and cap geometry is appended as an additional surface with the cap material.

## Physics Replacement

When slicing succeeds, the original `Cuttable` body is removed and replaced by two independent `RigidBody3D` instances:

Each piece receives its generated mesh.

Each piece receives a `ConvexPolygonShape3D` built from the generated mesh vertices.

Each piece inherits the original body's linear and angular velocity.

Each piece receives a small separation impulse along opposite sides of the cutting plane.

The impulse is intentionally modest. Earlier high impulse values made pieces fly away too quickly, which made the cut hard to inspect. The current behavior clamps maximum linear and angular speed, applies damping, and removes generated pieces after a configurable lifetime.

## Collision Shape Strategy

Godot's `ConvexPolygonShape3D` is used for generated pieces. The slicer collects unique vertices from the output mesh and supplies them as the convex point cloud.

This is robust for the prototype's cubes, cylinders, and spheres, and it avoids external plugins or expensive runtime concave collision generation. The tradeoff is that deeply concave generated pieces will receive a convex approximation for physics. The visual mesh can be more detailed than the collision hull.

## Mass and Volume Approximation

Mass is derived from an approximate closed mesh volume:

```gdscript
volume += dot(a, cross(b, c)) / 6
```

Each triangle contributes the signed volume of a tetrahedron formed with the origin. The absolute total gives the mesh volume when triangle winding is consistent and the mesh is closed.

The body mass is then:

```gdscript
mass = max(min_mass, volume * density)
```

If volume estimation fails or returns a near-zero value, the code falls back to the mesh bounding box volume. This keeps primitive meshes and edge cases physically usable during rapid iteration.

## Debug Instrumentation

The prototype includes three debugging aids:

On-screen blade speed is displayed every frame.

`F2` toggles viewport wireframe debug rendering.

`F3` toggles the most recent cut plane and intersection edges.

The slicer prints mesh statistics before and after each cut:

Input vertex, triangle, and surface counts.

Positive and negative output triangle counts.

Number of reconstructed cap loops.

Number of cap triangles per side.

These statistics are useful for diagnosing failed cuts, missing loops, and unexpectedly dense output geometry.

## Current Limitations

The implementation assumes the source mesh is manifold enough for cut segments to form closed loops.

Generated collision is convex, so physics for concave visual pieces is approximate.

The cap triangulation handles simple valid loops well, but polygon holes are not explicitly represented as nested contours.

The blade is kinematic and input-driven, not a fully physical rigid body.

The implementation favors readable GDScript over aggressive optimization. Very high-poly meshes should be simplified before runtime slicing.

## Future Work

A production version could improve the prototype in several directions:

Replace convex piece collision with convex decomposition for large concave fragments.

Track nested cap loops and holes explicitly before triangulation.

Add fracture thresholds based on material toughness and blade angle.

Use object-specific density and material response values.

Pool generated rigid bodies and meshes to reduce allocation spikes.

Add optional texture-space cap UV controls when textured objects are introduced.

## Reproducibility

Open the project in Godot 4.6 and run `main.tscn`.

The implementation requires no external addons or native plugins.

Primary project files:

```text
res://main.tscn
res://scenes/Cuttable.tscn
res://scripts/Blade.gd
res://scripts/Cuttable.gd
res://scripts/MeshSlicer.gd
res://scripts/DebugDraw3D.gd
```

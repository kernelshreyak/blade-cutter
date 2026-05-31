# Blade Cutter Prototype Setup

## Godot Version

Open the project root in Godot 4.6. No external plugins are required.

The main scene is configured in `project.godot`:

```ini
[application]
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.6", "Forward Plus")
```

The project uses Godot built-in 3D physics with continuous collision detection enabled on the blade targets and generated cut pieces.

## Scene Hierarchy

`main.tscn`

```text
Node3D (Main.gd)
  DirectionalLight3D
  Camera3D
  WorldEnvironment
  Ground
    MeshInstance3D
    CollisionShape3D
  Blade (Blade.gd)
    MeshInstance3D
    Area3D
      CollisionShape3D
  CuttableObjects
    Cube1 (Cuttable.gd)
      MeshInstance3D
      CollisionShape3D
  DebugDraw (DebugDraw3D.gd)
  UI
    Speed
```

`scenes/Cuttable.tscn`

```text
Cuttable (RigidBody3D, Cuttable.gd)
  MeshInstance3D
  CollisionShape3D
```

## Controls

Mouse movement moves the blade across the camera plane.

Mouse wheel moves the blade in camera depth for quick adjustment.

`W/S` pitches the blade.

`A/D` yaws the blade.

`Q/E` rolls the blade.

Up/Down arrow keys move the blade forward and backward in camera depth.

Left/Right arrow keys move the blade laterally for coarse positioning.

Page Up/Page Down move the blade vertically for coarse positioning.

`F2` toggles viewport wireframe debug draw.

`F3` toggles the latest cut plane/intersection debug draw.

`Esc` releases the mouse and `Enter` captures it again.

## Cutting Notes

Any body running `Cuttable.gd` and in the `Cuttable` group can be sliced.

The slicer clips each source triangle against the blade plane, creates two new meshes, builds cap triangles from closed intersection loops, and replaces the original body with two new `RigidBody3D` pieces.

Cutting is frame-gated by blade motion. A resting blade can overlap a cuttable object without slicing it; the blade must exceed both the total speed threshold and the plane-crossing speed threshold before a cut is attempted.

Generated collision uses `ConvexPolygonShape3D` from the new mesh vertices. Mass is estimated from closed triangle volume, with a bounding-box fallback for simple primitive meshes.

Prototype objects use only flat `StandardMaterial3D` base colors. UVs are still preserved in generated mesh arrays where available, but no texture resources are used.

Cut pieces are damped, speed-clamped, and removed after a configurable lifetime so they stay readable near the arena before cleanup.

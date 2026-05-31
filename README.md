# Blade Cutter

A real-time 3D mesh cutting simulation built with **Godot 4.6** and **pure GDScript**.

Blade Cutter demonstrates a complete runtime slicing pipeline where a user-controlled knife can physically cut arbitrary 3D objects. Each cut performs actual geometric reconstruction, collision generation, and rigid-body creation in real time.

## Demo Video

📹 Watch the project showcase:

[![Watch Video Here](https://img.youtube.com/vi/rIWg9LfOECw/0.jpg)](https://www.youtube.com/watch?v=rIWg9LfOECw)

https://www.youtube.com/watch?v=rIWg9LfOECw

## Features

* 🔪 Real-time knife cutting
* 📐 Runtime cutting plane generation
* 🔺 Triangle-plane clipping
* 🧩 Procedural mesh reconstruction
* 🔴 Watertight cap generation
* ⚙️ Convex collision hull generation
* 📦 Dynamic rigid-body fragment creation
* 📊 Runtime volume and mass estimation
* 🛠️ Wireframe and geometry debugging tools

## How It Works

When a valid cutting motion is detected:

1. Blade velocity and cutting direction are evaluated.
2. A cutting plane is generated from the blade transform.
3. Mesh triangles are classified against the plane.
4. Intersected triangles are clipped and reconstructed.
5. Intersection contours are converted into closed loops.
6. Cap geometry is generated to create watertight fragments.
7. New collision hulls are generated.
8. The original object is replaced with two independent rigid bodies.

The result is a physically interactive cutting simulation rather than a simple visual effect.

## Technical Highlights

The project explores several topics in computational geometry and simulation:

* Runtime geometry processing
* Triangle-plane intersection algorithms
* Mesh reconstruction
* Cap triangulation
* Collision generation
* Physics simulation
* Volume estimation
* Digital twin and manufacturing simulation concepts

Everything is implemented using Godot's built-in systems without:

* External geometry libraries
* Native plugins
* Engine modifications
* Third-party slicing frameworks

## Getting Started

Open the project in **Godot 4.6** and run:

```text
main.tscn
```

Setup details, controls, scene hierarchy, and project settings are documented in:

📖 [docs/SETUP.md](docs/SETUP.md)

## Documentation

A detailed technical paper describing the slicing algorithm, geometry pipeline, collision generation, and physics integration is available here:

📄 [CUTTING_SIMULATION_TECHNICAL_PAPER.md](docs/CUTTING_SIMULATION_TECHNICAL_PAPER.md)

## Applications

Potential applications include:

* Manufacturing simulation
* Machining and CNC simulation
* Surgical simulation
* Robotics
* Digital twins
* Interactive physics environments
* Educational computational geometry tools
* Destruction and fracture systems

## Future Work

Planned improvements include:

* Material-dependent cutting resistance
* Fracture mechanics
* Improved collision generation
* Performance optimization for high-poly meshes
* Manufacturing workflow simulation
* Advanced sim-to-real applications

## License

See the repository license for details.

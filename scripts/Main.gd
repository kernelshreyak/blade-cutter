extends Node3D

const CUTTABLE_SCENE := preload("res://scenes/Cuttable.tscn")

@export var cuttable_parent_path: NodePath = NodePath("CuttableObjects")
@export var blade_path: NodePath = NodePath("Blade")
@export var camera_path: NodePath = NodePath("Camera3D")
@export var debug_draw_path: NodePath = NodePath("DebugDraw")
@export var debug_print_stats := false

var _cuttable_parent: Node3D
var _blade: Blade
var _camera: Camera3D
var _debug_draw: DebugDraw3D
var _wireframe_enabled := false


func _ready() -> void:
	_cuttable_parent = get_node_or_null(cuttable_parent_path) as Node3D
	_blade = get_node_or_null(blade_path) as Blade
	_camera = get_node_or_null(camera_path) as Camera3D
	_debug_draw = get_node_or_null(debug_draw_path) as DebugDraw3D

	if _blade != null:
		_blade.cut_debug_requested.connect(_on_cut_debug_requested)

	_spawn_prototype_content()


func _process(delta: float) -> void:
	_follow_blade(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2:
			_wireframe_enabled = not _wireframe_enabled
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if _wireframe_enabled else Viewport.DEBUG_DRAW_DISABLED
		elif event.keycode == KEY_F3 and _debug_draw != null:
			_debug_draw.visible = not _debug_draw.visible


func _follow_blade(delta: float) -> void:
	if _camera == null or _blade == null:
		return

	var target := _blade.global_position + Vector3(0.0, 2.2, 4.6)
	_camera.global_position = _camera.global_position.lerp(target, 1.0 - exp(-5.0 * delta))
	_camera.look_at(_blade.global_position, Vector3.UP)


func _spawn_prototype_content() -> void:
	if _cuttable_parent == null:
		return

	var material := _make_cuttable_material()

	_configure_existing_cuttable("Cube1", _make_box_mesh(Vector3(1.0, 1.0, 1.0)), material, Vector3(-1.9, 1.2, 0.0))
	_spawn_cuttable("Cube2", _make_box_mesh(Vector3(0.85, 1.25, 0.85)), material, Vector3(1.8, 1.4, -0.25))
	_spawn_cuttable("Cylinder1", _make_cylinder_mesh(), material, Vector3(0.0, 1.3, -1.8))
	_spawn_cuttable("Sphere1", _make_sphere_mesh(), material, Vector3(0.0, 1.55, 1.75))
	_spawn_cuttable("Sphere2", _make_sphere_mesh(), material, Vector3(2.6, 1.55, 1.25))


func _configure_existing_cuttable(node_name: String, mesh: Mesh, material: Material, spawn_position: Vector3) -> void:
	var existing := _cuttable_parent.get_node_or_null(node_name)
	if existing is Cuttable:
		existing.global_position = spawn_position
		existing.configure_mesh(mesh, material)


func _spawn_cuttable(node_name: String, mesh: Mesh, material: Material, spawn_position: Vector3) -> void:
	var body := CUTTABLE_SCENE.instantiate() as Cuttable
	body.name = node_name
	_cuttable_parent.add_child(body)
	body.global_position = spawn_position
	body.configure_mesh(mesh, material)


func _on_cut_debug_requested(plane_origin: Vector3, plane_normal: Vector3, intersection_segments: Array, stats: Dictionary) -> void:
	if _debug_draw != null:
		_debug_draw.draw_cut(plane_origin, plane_normal, intersection_segments)
	if debug_print_stats:
		if stats.has("before") and stats.has("after"):
			print("[Main] Slice stats: ", stats)


func _make_box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _make_cylinder_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.5
	mesh.bottom_radius = 0.5
	mesh.height = 2.0
	mesh.radial_segments = 32
	mesh.rings = 1
	return mesh


func _make_sphere_mesh() -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = 0.6
	mesh.height = 1.2
	mesh.radial_segments = 32
	mesh.rings = 16
	return mesh


func _make_cuttable_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.88, 0.68, 0.34)
	material.roughness = 0.86
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

extends Node3D
class_name Blade

signal cut_debug_requested(plane_origin: Vector3, plane_normal: Vector3, intersection_segments: Array, stats: Dictionary)

@export var speed_label_path: NodePath
@export var camera_path: NodePath
@export var mouse_sensitivity := 0.012
@export var depth_mouse_sensitivity := 0.018
@export var keyboard_move_speed := 2.0
@export var keyboard_lateral_speed := 1.4
@export var rotation_speed := 2.8
@export var min_cut_speed := 2.5
@export var min_plane_cross_speed := 0.75
@export var min_cut_displacement := 0.01
@export var cut_cooldown := 0.18
@export var sweep_collision_mask := 1
@export var blade_height := 0.95
@export var blade_length := 1.75
@export var blade_thickness := 0.055
@export var handle_length := 0.72
@export var handle_radius := 0.075

var velocity := Vector3.ZERO

var _camera: Camera3D
var _speed_label: Label
var _area: Area3D
var _blade_mesh_instance: MeshInstance3D
var _previous_position := Vector3.ZERO
var _frame_displacement := Vector3.ZERO
var _frame_can_cut := false
var _last_cut_time_by_body := {}


func _ready() -> void:
	_camera = get_node_or_null(camera_path) as Camera3D
	_speed_label = get_node_or_null(speed_label_path) as Label
	_area = get_node_or_null("Area3D") as Area3D
	_blade_mesh_instance = get_node_or_null("MeshInstance3D") as MeshInstance3D
	_previous_position = global_position
	_build_butcher_knife_visual()

	if _area != null:
		_area.monitoring = true
		_area.monitorable = true

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_move_from_mouse(event.relative)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_translate_in_camera_depth(-depth_mouse_sensitivity * 18.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_translate_in_camera_depth(depth_mouse_sensitivity * 18.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		elif event.keycode == KEY_ENTER:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta: float) -> void:
	_apply_keyboard_motion(delta)
	_apply_keyboard_rotation(delta)

	_frame_displacement = global_position - _previous_position
	velocity = _frame_displacement / maxf(delta, 0.0001)
	_frame_can_cut = _has_active_cut_motion()
	_update_speed_label()

	if _frame_can_cut:
		_try_sweep_cut()
	if _frame_can_cut and _area != null:
		for body in _area.get_overlapping_bodies():
			_try_cut(body)

	_previous_position = global_position


func get_cut_plane_origin() -> Vector3:
	return global_position


func get_cut_plane_normal() -> Vector3:
	# The blade mesh is thin on local X, so local X is treated as the plane normal.
	return global_transform.basis.x.normalized()


func _build_butcher_knife_visual() -> void:
	if _blade_mesh_instance == null:
		return

	var blade_mesh := _make_cleaver_blade_mesh()
	blade_mesh.surface_set_material(0, _make_blade_material())
	_blade_mesh_instance.mesh = blade_mesh

	var handle := get_node_or_null("Handle") as MeshInstance3D
	if handle == null:
		handle = MeshInstance3D.new()
		handle.name = "Handle"
		add_child(handle)

	var handle_mesh := CylinderMesh.new()
	handle_mesh.height = handle_length
	handle_mesh.top_radius = handle_radius
	handle_mesh.bottom_radius = handle_radius
	handle_mesh.radial_segments = 16
	handle.mesh = handle_mesh
	handle.material_override = _make_handle_material()
	handle.position = Vector3(0.0, blade_height * 0.16, blade_length * 0.5 + handle_length * 0.42)
	handle.rotation_degrees.x = 90.0


func _make_cleaver_blade_mesh() -> ArrayMesh:
	var half_thickness := blade_thickness * 0.5
	var z_back := -blade_length * 0.48
	var z_front := blade_length * 0.5
	var z_tip := blade_length * 0.35
	var y_top := blade_height * 0.48
	var y_bottom_back := -blade_height * 0.42
	var y_bottom_front := -blade_height * 0.5
	var y_tip := -blade_height * 0.2

	var front_face := [
		Vector3(half_thickness, y_top, z_back),
		Vector3(half_thickness, y_top, z_front),
		Vector3(half_thickness, y_tip, z_front),
		Vector3(half_thickness, y_bottom_front, z_tip),
		Vector3(half_thickness, y_bottom_back, z_back)
	]
	var back_face := []
	for point in front_face:
		back_face.append(Vector3(-half_thickness, point.y, point.z))

	var vertices: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var uvs: Array[Vector2] = []

	_add_visual_polygon(vertices, normals, uvs, front_face, Vector3.RIGHT)
	var reversed_back := back_face.duplicate()
	reversed_back.reverse()
	_add_visual_polygon(vertices, normals, uvs, reversed_back, Vector3.LEFT)

	for i in range(front_face.size()):
		var next_i := (i + 1) % front_face.size()
		_add_visual_quad(vertices, normals, uvs, front_face[i], front_face[next_i], back_face[next_i], back_face[i])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(vertices)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(normals)
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(uvs)

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_visual_polygon(vertices: Array[Vector3], normals: Array[Vector3], uvs: Array[Vector2], points: Array, normal: Vector3) -> void:
	for i in range(1, points.size() - 1):
		_add_visual_triangle(vertices, normals, uvs, points[0], points[i], points[i + 1], normal)


func _add_visual_quad(vertices: Array[Vector3], normals: Array[Vector3], uvs: Array[Vector2], a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	_add_visual_triangle(vertices, normals, uvs, a, b, c, normal)
	_add_visual_triangle(vertices, normals, uvs, a, c, d, normal)


func _add_visual_triangle(vertices: Array[Vector3], normals: Array[Vector3], uvs: Array[Vector2], a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	normals.append(normal)
	normals.append(normal)
	normals.append(normal)
	uvs.append(Vector2(a.z, a.y))
	uvs.append(Vector2(b.z, b.y))
	uvs.append(Vector2(c.z, c.y))


func _make_blade_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.82, 0.86, 0.87)
	material.metallic = 0.8
	material.roughness = 0.22
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _make_handle_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.09, 0.075, 0.055)
	material.roughness = 0.72
	return material


func _move_from_mouse(relative: Vector2) -> void:
	if _camera == null:
		global_position += Vector3(relative.x, -relative.y, 0.0) * mouse_sensitivity
		return

	var camera_basis := _camera.global_transform.basis
	global_position += camera_basis.x * relative.x * mouse_sensitivity
	global_position += camera_basis.y * -relative.y * mouse_sensitivity


func _translate_in_camera_depth(amount: float) -> void:
	if _camera == null:
		global_position.z += amount
	else:
		global_position += -_camera.global_transform.basis.z * amount


func _apply_keyboard_motion(delta: float) -> void:
	var camera_basis := Basis.IDENTITY
	if _camera != null:
		camera_basis = _camera.global_transform.basis

	if Input.is_key_pressed(KEY_UP):
		global_position += -camera_basis.z * keyboard_move_speed * delta
	if Input.is_key_pressed(KEY_DOWN):
		global_position += camera_basis.z * keyboard_move_speed * delta
	if Input.is_key_pressed(KEY_LEFT):
		global_position += -camera_basis.x * keyboard_lateral_speed * delta
	if Input.is_key_pressed(KEY_RIGHT):
		global_position += camera_basis.x * keyboard_lateral_speed * delta
	if Input.is_key_pressed(KEY_PAGEUP):
		global_position += Vector3.UP * keyboard_lateral_speed * delta
	if Input.is_key_pressed(KEY_PAGEDOWN):
		global_position += Vector3.DOWN * keyboard_lateral_speed * delta


func _apply_keyboard_rotation(delta: float) -> void:
	var pitch := 0.0
	var yaw := 0.0
	var roll := 0.0

	if Input.is_key_pressed(KEY_W):
		pitch += 1.0
	if Input.is_key_pressed(KEY_S):
		pitch -= 1.0
	if Input.is_key_pressed(KEY_D):
		yaw += 1.0
	if Input.is_key_pressed(KEY_A):
		yaw -= 1.0
	if Input.is_key_pressed(KEY_E):
		roll += 1.0
	if Input.is_key_pressed(KEY_Q):
		roll -= 1.0

	var amount := rotation_speed * delta
	if pitch != 0.0:
		rotate_object_local(Vector3.RIGHT, pitch * amount)
	if yaw != 0.0:
		rotate_object_local(Vector3.UP, yaw * amount)
	if roll != 0.0:
		rotate_object_local(Vector3.FORWARD, roll * amount)


func _update_speed_label() -> void:
	if _speed_label != null:
		_speed_label.text = "Blade speed: %.2f m/s" % velocity.length()


func _try_sweep_cut() -> void:
	if _frame_displacement.length_squared() < min_cut_displacement * min_cut_displacement:
		return

	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(_previous_position, global_position, sweep_collision_mask)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit := space_state.intersect_ray(query)

	if hit.has("collider"):
		_try_cut(hit.collider)


func _try_cut(body: Object) -> void:
	if body == null or not body.has_method("try_slice"):
		return

	if not _frame_can_cut:
		return

	var now := Time.get_ticks_msec() / 1000.0
	var id := body.get_instance_id()
	if _last_cut_time_by_body.has(id) and now - _last_cut_time_by_body[id] < cut_cooldown:
		return

	_last_cut_time_by_body[id] = now
	var plane_origin := get_cut_plane_origin()
	var plane_normal := get_cut_plane_normal()
	var result: Dictionary = body.try_slice(plane_origin, plane_normal, velocity)

	if result.get("sliced", false):
		cut_debug_requested.emit(
			plane_origin,
			plane_normal,
			result.get("intersection_segments", []),
			{
				"before": result.get("stats_before", {}),
				"after": result.get("stats_after", {})
			}
		)


func _has_active_cut_motion() -> bool:
	if _frame_displacement.length() < min_cut_displacement:
		return false
	if velocity.length() < min_cut_speed:
		return false

	# The sheet-like blade cuts only when it is moving through its broad plane.
	# Resting overlap, slow nudges, and motion mostly along the blade face do not cut.
	var plane_cross_speed := absf(velocity.dot(get_cut_plane_normal()))
	return plane_cross_speed >= min_plane_cross_speed

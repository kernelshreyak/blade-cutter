extends RigidBody3D
class_name Cuttable

@export var min_cut_speed := 2.5
@export var density := 1.0
@export var separation_impulse_scale := 0.12
@export var debug_print_stats := false
@export var max_cut_depth := 5
@export var piece_lifetime_seconds := 12.0
@export var auto_remove_after := 0.0
@export var max_piece_speed := 4.0
@export var max_piece_angular_speed := 6.0
@export var piece_linear_damp := 1.6
@export var piece_angular_damp := 2.4
@export var cap_material: Material

var _slice_in_progress := false


func _ready() -> void:
	add_to_group("Cuttable")
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	linear_damp = piece_linear_damp
	angular_damp = piece_angular_damp

	if cap_material == null:
		cap_material = _make_default_cap_material()

	var mesh_instance := _get_mesh_instance()
	if mesh_instance != null and mesh_instance.mesh != null:
		_rebuild_collision(mesh_instance.mesh)
		_update_mass_from_mesh(mesh_instance.mesh)

	if auto_remove_after > 0.0:
		_start_removal_timer()


func configure_mesh(mesh: Mesh, material: Material = null) -> void:
	var mesh_instance := _get_mesh_instance()
	if mesh_instance == null:
		mesh_instance = MeshInstance3D.new()
		mesh_instance.name = "MeshInstance3D"
		add_child(mesh_instance)

	mesh_instance.mesh = mesh
	if material != null:
		_make_material_double_sided(material)
		for surface_index in range(mesh.get_surface_count()):
			mesh.surface_set_material(surface_index, material)
		mesh_instance.set_surface_override_material(0, material)

	_rebuild_collision(mesh)
	_update_mass_from_mesh(mesh)


func try_slice(plane_origin_world: Vector3, plane_normal_world: Vector3, blade_velocity_world: Vector3) -> Dictionary:
	if _slice_in_progress:
		return {"sliced": false, "reason": "Slice already in progress."}

	if max_cut_depth <= 0:
		return {"sliced": false, "reason": "Max cut depth reached."}

	var speed := blade_velocity_world.length()
	if speed < min_cut_speed:
		return {"sliced": false, "reason": "Blade speed below threshold."}

	var mesh_instance := _get_mesh_instance()
	if mesh_instance == null or mesh_instance.mesh == null:
		return {"sliced": false, "reason": "Cuttable has no mesh."}

	_slice_in_progress = true

	# MeshSlicer works in mesh-local coordinates, so the world-space blade plane
	# is transformed into this rigid body's local space before clipping starts.
	var local_origin := global_transform.affine_inverse() * plane_origin_world
	var local_normal := (global_transform.basis.inverse() * plane_normal_world).normalized()
	var result := MeshSlicer.slice_mesh(mesh_instance.mesh, local_origin, local_normal, cap_material)

	if not result.get("ok", false):
		_slice_in_progress = false
		return {"sliced": false, "reason": result.get("reason", "Unknown slicing failure.")}

	if debug_print_stats:
		_print_stats(result)

	var parent := get_parent()
	var positive_piece := _spawn_piece(
		"%s_Positive" % name,
		result["positive_mesh"],
		result["positive_collision_points"],
		result["positive_volume"]
	)
	var negative_piece := _spawn_piece(
		"%s_Negative" % name,
		result["negative_mesh"],
		result["negative_collision_points"],
		result["negative_volume"]
	)

	parent.add_child(positive_piece)
	parent.add_child(negative_piece)
	positive_piece.global_transform = global_transform
	negative_piece.global_transform = global_transform
	positive_piece.linear_velocity = linear_velocity
	negative_piece.linear_velocity = linear_velocity
	positive_piece.angular_velocity = angular_velocity
	negative_piece.angular_velocity = angular_velocity

	var impulse := maxf(0.1, speed * separation_impulse_scale)
	var normal := plane_normal_world.normalized()
	positive_piece.apply_central_impulse(normal * impulse + blade_velocity_world * 0.015)
	negative_piece.apply_central_impulse(-normal * impulse + blade_velocity_world * 0.015)
	positive_piece.clamp_motion_after_cut()
	negative_piece.clamp_motion_after_cut()

	var world_segments: Array = []
	for segment in result["intersection_segments"]:
		world_segments.append([
			global_transform * segment[0],
			global_transform * segment[1]
		])

	queue_free()

	return {
		"sliced": true,
		"intersection_segments": world_segments,
		"stats_before": result["stats_before"],
		"stats_after": result["stats_after"]
	}


func _spawn_piece(piece_name: String, mesh: Mesh, collision_points: PackedVector3Array, volume: float) -> Cuttable:
	var body := Cuttable.new()
	body.name = piece_name
	body.min_cut_speed = min_cut_speed
	body.density = density
	body.separation_impulse_scale = separation_impulse_scale
	body.debug_print_stats = debug_print_stats
	body.max_cut_depth = max_cut_depth - 1
	body.piece_lifetime_seconds = piece_lifetime_seconds
	body.auto_remove_after = piece_lifetime_seconds
	body.max_piece_speed = max_piece_speed
	body.max_piece_angular_speed = max_piece_angular_speed
	body.piece_linear_damp = piece_linear_damp
	body.piece_angular_damp = piece_angular_damp
	body.cap_material = cap_material
	body.collision_layer = collision_layer
	body.collision_mask = collision_mask
	body.continuous_cd = true
	body.linear_damp = piece_linear_damp
	body.angular_damp = piece_angular_damp
	body.mass = maxf(0.05, volume * density)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "MeshInstance3D"
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance)

	var collision_shape := CollisionShape3D.new()
	collision_shape.name = "CollisionShape3D"
	var shape := ConvexPolygonShape3D.new()
	shape.points = collision_points
	collision_shape.shape = shape
	body.add_child(collision_shape)

	return body


func clamp_motion_after_cut() -> void:
	if linear_velocity.length() > max_piece_speed:
		linear_velocity = linear_velocity.normalized() * max_piece_speed
	if angular_velocity.length() > max_piece_angular_speed:
		angular_velocity = angular_velocity.normalized() * max_piece_angular_speed


func _get_mesh_instance() -> MeshInstance3D:
	for child in get_children():
		if child is MeshInstance3D:
			return child
	return null


func _rebuild_collision(mesh: Mesh) -> void:
	var collision_shape := _get_collision_shape()
	if collision_shape == null:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "CollisionShape3D"
		add_child(collision_shape)

	var shape := ConvexPolygonShape3D.new()
	shape.points = MeshSlicer.collect_mesh_vertices(mesh)
	collision_shape.shape = shape


func _get_collision_shape() -> CollisionShape3D:
	for child in get_children():
		if child is CollisionShape3D:
			return child
	return null


func _update_mass_from_mesh(mesh: Mesh) -> void:
	var volume := MeshSlicer.approximate_mesh_volume(mesh)
	if volume <= 0.0:
		var aabb := mesh.get_aabb()
		volume = maxf(0.05, aabb.size.x * aabb.size.y * aabb.size.z)
	mass = maxf(0.05, volume * density)


func _make_default_cap_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.876, 0.29, 0.086, 1.0)
	material.roughness = 0.72
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _make_material_double_sided(material: Material) -> void:
	if material is BaseMaterial3D:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED


func _start_removal_timer() -> void:
	await get_tree().create_timer(auto_remove_after).timeout
	if is_instance_valid(self):
		queue_free()


func _print_stats(result: Dictionary) -> void:
	var before: Dictionary = result["stats_before"]
	var after: Dictionary = result["stats_after"]
	print(
		"[Cuttable] %s before: %d vertices, %d triangles, %d surfaces" %
		[name, before["vertices"], before["triangles"], before["surfaces"]]
	)
	print(
		"[Cuttable] %s after: +%d tris / -%d tris, cap loops=%d, cap tris per side=%d" %
		[name, after["positive_triangles"], after["negative_triangles"], after["cap_loops"], after["cap_triangles_each_side"]]
	)

extends Node3D
class_name DebugDraw3D

@export var plane_size := 2.2
@export var visible_seconds := 2.0

var _plane_mesh_instance: MeshInstance3D
var _segment_mesh_instance: MeshInstance3D
var _hide_at_time := 0.0


func _ready() -> void:
	_plane_mesh_instance = MeshInstance3D.new()
	_plane_mesh_instance.name = "PlaneDebugMesh"
	_plane_mesh_instance.material_override = _make_plane_material()
	add_child(_plane_mesh_instance)

	_segment_mesh_instance = MeshInstance3D.new()
	_segment_mesh_instance.name = "IntersectionDebugMesh"
	_segment_mesh_instance.material_override = _make_line_material()
	add_child(_segment_mesh_instance)

	visible = false


func _process(_delta: float) -> void:
	if visible and Time.get_ticks_msec() / 1000.0 > _hide_at_time:
		visible = false


func draw_cut(plane_origin: Vector3, plane_normal: Vector3, intersection_segments: Array) -> void:
	_draw_plane(plane_origin, plane_normal.normalized())
	_draw_segments(intersection_segments)
	_hide_at_time = Time.get_ticks_msec() / 1000.0 + visible_seconds
	visible = true


func _draw_plane(origin: Vector3, normal: Vector3) -> void:
	var plane_frame := _plane_frame(normal)
	var tangent: Vector3 = plane_frame["tangent"]
	var bitangent: Vector3 = plane_frame["bitangent"]
	var half := plane_size * 0.5
	var p0 := origin + (-tangent - bitangent) * half
	var p1 := origin + (tangent - bitangent) * half
	var p2 := origin + (tangent + bitangent) * half
	var p3 := origin + (-tangent + bitangent) * half

	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p0)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p1)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p2)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p0)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p2)
	mesh.surface_set_normal(normal)
	mesh.surface_add_vertex(p3)
	mesh.surface_end()
	_plane_mesh_instance.mesh = mesh


func _draw_segments(segments: Array) -> void:
	if segments.is_empty():
		_segment_mesh_instance.mesh = null
		return

	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for segment in segments:
		mesh.surface_add_vertex(segment[0])
		mesh.surface_add_vertex(segment[1])
	mesh.surface_end()
	_segment_mesh_instance.mesh = mesh


func _plane_frame(normal: Vector3) -> Dictionary:
	var reference_axis := Vector3.UP
	if absf(normal.dot(reference_axis)) > 0.92:
		reference_axis = Vector3.RIGHT
	var tangent := reference_axis.cross(normal).normalized()
	var bitangent := normal.cross(tangent).normalized()
	return {"tangent": tangent, "bitangent": bitangent}


func _make_plane_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.1, 0.65, 1.0, 0.22)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	return material


func _make_line_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.92, 0.05)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	return material

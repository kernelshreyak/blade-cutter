extends RefCounted
class_name MeshSlicer

const EPSILON := 0.00005
const SNAP := 0.0005
const MIN_VOLUME := 0.0001
const CAP_UV_SCALE := 0.5

class SliceVertex:
	var position: Vector3
	var normal: Vector3
	var uv: Vector2

	func _init(p_position := Vector3.ZERO, p_normal := Vector3.UP, p_uv := Vector2.ZERO) -> void:
		position = p_position
		normal = p_normal
		uv = p_uv


static func slice_mesh(source_mesh: Mesh, plane_origin: Vector3, plane_normal: Vector3, cap_material: Material = null) -> Dictionary:
	var normal := plane_normal.normalized()
	if source_mesh == null or normal.length_squared() < EPSILON:
		return {"ok": false, "reason": "Missing mesh or invalid cutting plane."}

	# Each original mesh surface is clipped independently so material slots can be
	# preserved. Cap triangles are appended as one extra surface at the end.
	var positive_surfaces: Array = []
	var negative_surfaces: Array = []
	var materials: Array[Material] = []
	var intersection_segments: Array = []
	var before_triangle_count := 0

	for surface_index in range(source_mesh.get_surface_count()):
		positive_surfaces.append(_new_surface_data())
		negative_surfaces.append(_new_surface_data())
		materials.append(source_mesh.surface_get_material(surface_index))

		var arrays := source_mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_NORMAL] != null:
			normals = arrays[Mesh.ARRAY_NORMAL]
		if arrays[Mesh.ARRAY_TEX_UV] != null:
			uvs = arrays[Mesh.ARRAY_TEX_UV]
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]

		if indices.size() > 0:
			for i in range(0, indices.size(), 3):
				before_triangle_count += 1
				_process_triangle(
					_make_vertex(indices[i], vertices, normals, uvs),
					_make_vertex(indices[i + 1], vertices, normals, uvs),
					_make_vertex(indices[i + 2], vertices, normals, uvs),
					plane_origin,
					normal,
					positive_surfaces[surface_index],
					negative_surfaces[surface_index],
					intersection_segments
				)
		else:
			for i in range(0, vertices.size(), 3):
				before_triangle_count += 1
				_process_triangle(
					_make_vertex(i, vertices, normals, uvs),
					_make_vertex(i + 1, vertices, normals, uvs),
					_make_vertex(i + 2, vertices, normals, uvs),
					plane_origin,
					normal,
					positive_surfaces[surface_index],
					negative_surfaces[surface_index],
					intersection_segments
				)

	if intersection_segments.is_empty():
		return {"ok": false, "reason": "Cutting plane did not cross the mesh."}

	# Intersections from clipped triangles form one or more closed edge loops on a
	# manifold mesh. Those loops are triangulated to seal both output meshes.
	var plane_frame := _make_plane_frame(normal)
	var loops := _build_intersection_loops(intersection_segments)
	var positive_cap := _new_surface_data()
	var negative_cap := _new_surface_data()
	_add_caps(loops, plane_origin, normal, plane_frame, positive_cap, negative_cap)

	if positive_cap["vertices"].size() == 0 or negative_cap["vertices"].size() == 0:
		return {"ok": false, "reason": "Could not build closed cap loops from intersections."}

	positive_surfaces.append(positive_cap)
	negative_surfaces.append(negative_cap)
	materials.append(cap_material)

	var positive_mesh := _build_mesh(positive_surfaces, materials)
	var negative_mesh := _build_mesh(negative_surfaces, materials)
	var positive_points := collect_mesh_vertices(positive_mesh)
	var negative_points := collect_mesh_vertices(negative_mesh)
	var positive_volume := approximate_mesh_volume(positive_mesh)
	var negative_volume := approximate_mesh_volume(negative_mesh)

	if positive_points.size() < 4 or negative_points.size() < 4:
		return {"ok": false, "reason": "A sliced side had too few points for a convex collision shape."}

	if positive_volume < MIN_VOLUME or negative_volume < MIN_VOLUME:
		return {"ok": false, "reason": "A sliced side was too small to keep."}

	return {
		"ok": true,
		"positive_mesh": positive_mesh,
		"negative_mesh": negative_mesh,
		"positive_collision_points": positive_points,
		"negative_collision_points": negative_points,
		"positive_volume": positive_volume,
		"negative_volume": negative_volume,
		"intersection_segments": intersection_segments,
		"stats_before": {
			"surfaces": source_mesh.get_surface_count(),
			"triangles": before_triangle_count,
			"vertices": collect_mesh_vertices(source_mesh).size()
		},
		"stats_after": {
			"positive_triangles": _count_surface_triangles(positive_surfaces),
			"negative_triangles": _count_surface_triangles(negative_surfaces),
			"cap_loops": loops.size(),
			"cap_triangles_each_side": positive_cap["vertices"].size() / 3
		}
	}


static func collect_mesh_vertices(mesh: Mesh) -> PackedVector3Array:
	var points := PackedVector3Array()
	var seen := {}
	if mesh == null:
		return points

	for surface_index in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var key := _point_key(vertex)
			if not seen.has(key):
				seen[key] = true
				points.append(vertex)

	return points


static func approximate_mesh_volume(mesh: Mesh) -> float:
	var signed_volume := 0.0
	for surface_index in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]

		if indices.size() > 0:
			for i in range(0, indices.size(), 3):
				signed_volume += _signed_tetra_volume(vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]])
		else:
			for i in range(0, vertices.size(), 3):
				signed_volume += _signed_tetra_volume(vertices[i], vertices[i + 1], vertices[i + 2])

	return absf(signed_volume)


static func _process_triangle(
	a: SliceVertex,
	b: SliceVertex,
	c: SliceVertex,
	plane_origin: Vector3,
	plane_normal: Vector3,
	positive_surface: Dictionary,
	negative_surface: Dictionary,
	intersection_segments: Array
) -> void:
	# Triangles wholly on one side are copied as-is. Crossing triangles are clipped
	# into a 3- or 4-vertex polygon on each side, then fan-triangulated.
	var triangle := [a, b, c]
	var distances := [
		_plane_distance(a.position, plane_origin, plane_normal),
		_plane_distance(b.position, plane_origin, plane_normal),
		_plane_distance(c.position, plane_origin, plane_normal)
	]
	var positive_count := 0
	var negative_count := 0

	for distance in distances:
		if distance >= -EPSILON:
			positive_count += 1
		if distance <= EPSILON:
			negative_count += 1

	if positive_count == 3 and negative_count < 3:
		_add_triangle(positive_surface, a, b, c)
		return

	if negative_count == 3 and positive_count < 3:
		_add_triangle(negative_surface, a, b, c)
		return

	if positive_count == 3 and negative_count == 3:
		# Coplanar triangles are duplicated. They normally occur only when a mesh face
		# already lies on the cut plane and should not create a new cap edge.
		_add_triangle(positive_surface, a, b, c)
		_add_triangle(negative_surface, a, b, c)
		return

	var positive_polygon := _clip_triangle(triangle, distances, true)
	var negative_polygon := _clip_triangle(triangle, distances, false)
	_triangulate_fan(positive_surface, positive_polygon)
	_triangulate_fan(negative_surface, negative_polygon)

	var segment := _triangle_intersection_segment(triangle, distances)
	if segment.size() == 2 and segment[0].distance_squared_to(segment[1]) > EPSILON * EPSILON:
		intersection_segments.append(segment)


static func _clip_triangle(vertices: Array, distances: Array, keep_positive: bool) -> Array:
	var output: Array = []

	for i in range(vertices.size()):
		var current: SliceVertex = vertices[i]
		var next: SliceVertex = vertices[(i + 1) % vertices.size()]
		var current_distance: float = distances[i]
		var next_distance: float = distances[(i + 1) % distances.size()]
		var current_inside := _inside_half_space(current_distance, keep_positive)
		var next_inside := _inside_half_space(next_distance, keep_positive)

		if current_inside and next_inside:
			output.append(next)
		elif current_inside and not next_inside:
			output.append(_interpolate_at_plane(current, next, current_distance, next_distance))
		elif not current_inside and next_inside:
			output.append(_interpolate_at_plane(current, next, current_distance, next_distance))
			output.append(next)

	return output


static func _triangle_intersection_segment(vertices: Array, distances: Array) -> Array:
	var points: Array[Vector3] = []

	for i in range(3):
		var next_i := (i + 1) % 3
		var d0: float = distances[i]
		var d1: float = distances[next_i]
		var p0: Vector3 = vertices[i].position
		var p1: Vector3 = vertices[next_i].position

		if absf(d0) <= EPSILON and not _contains_point(points, p0):
			points.append(p0)
		if d0 * d1 < -EPSILON * EPSILON:
			var t := d0 / (d0 - d1)
			var p := p0.lerp(p1, t)
			if not _contains_point(points, p):
				points.append(p)
		if absf(d1) <= EPSILON and not _contains_point(points, p1):
			points.append(p1)

	if points.size() > 2:
		# A triangle can contribute more than two numerically distinct points when one
		# edge lies nearly on the plane. Keep the longest pair so the loop builder has
		# one unambiguous segment for this triangle.
		var best := [points[0], points[1]]
		var best_length := 0.0
		for i in range(points.size()):
			for j in range(i + 1, points.size()):
				var length := points[i].distance_squared_to(points[j])
				if length > best_length:
					best_length = length
					best = [points[i], points[j]]
		return best

	return points


static func _build_intersection_loops(segments: Array) -> Array:
	# Segment endpoints are snapped into stable keys so tiny floating-point
	# differences do not prevent neighboring triangles from sharing loop vertices.
	var nodes := {}
	var adjacency := {}

	for segment in segments:
		var a: Vector3 = segment[0]
		var b: Vector3 = segment[1]
		var key_a := _point_key(a)
		var key_b := _point_key(b)
		if key_a == key_b:
			continue

		nodes[key_a] = a
		nodes[key_b] = b
		if not adjacency.has(key_a):
			adjacency[key_a] = []
		if not adjacency.has(key_b):
			adjacency[key_b] = []
		if not adjacency[key_a].has(key_b):
			adjacency[key_a].append(key_b)
		if not adjacency[key_b].has(key_a):
			adjacency[key_b].append(key_a)

	var used_edges := {}
	var loops: Array = []

	for start_key in adjacency.keys():
		for first_next in adjacency[start_key]:
			var first_edge_key := _edge_key(start_key, first_next)
			if used_edges.has(first_edge_key):
				continue

			var loop: Array = [nodes[start_key]]
			var previous_key := ""
			var current_key: String = start_key
			var next_key: String = first_next
			var closed := false

			for _step in range(adjacency.size() + segments.size() + 4):
				used_edges[_edge_key(current_key, next_key)] = true
				previous_key = current_key
				current_key = next_key

				if current_key == start_key:
					closed = true
					break

				loop.append(nodes[current_key])
				var candidates: Array = adjacency.get(current_key, [])
				var found_next := ""
				for candidate in candidates:
					if candidate == previous_key:
						continue
					if not used_edges.has(_edge_key(current_key, candidate)):
						found_next = candidate
						break

				if found_next == "" and candidates.size() > 0:
					for candidate in candidates:
						if candidate != previous_key:
							found_next = candidate
							break

				if found_next == "":
					break

				next_key = found_next

			if closed and loop.size() >= 3:
				loops.append(_remove_near_duplicate_loop_points(loop))

	return loops


static func _add_caps(
	loops: Array,
	plane_origin: Vector3,
	plane_normal: Vector3,
	plane_frame: Dictionary,
	positive_cap: Dictionary,
	negative_cap: Dictionary
) -> void:
	for loop in loops:
		# Godot triangulates in 2D, so project the 3D contour into the cut plane.
		# Winding is corrected per output side after triangulation.
		var points_3d: Array = loop
		var points_2d := PackedVector2Array()
		for point in points_3d:
			points_2d.append(_project_to_plane_2d(point, plane_origin, plane_frame))

		var triangle_indices := Geometry2D.triangulate_polygon(points_2d)
		if triangle_indices.size() < 3:
			continue

		for i in range(0, triangle_indices.size(), 3):
			var p0: Vector3 = points_3d[triangle_indices[i]]
			var p1: Vector3 = points_3d[triangle_indices[i + 1]]
			var p2: Vector3 = points_3d[triangle_indices[i + 2]]

			_add_oriented_cap_triangle(positive_cap, p0, p1, p2, -plane_normal, plane_origin, plane_frame)
			_add_oriented_cap_triangle(negative_cap, p0, p1, p2, plane_normal, plane_origin, plane_frame)


static func _add_oriented_cap_triangle(
	surface: Dictionary,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	target_normal: Vector3,
	plane_origin: Vector3,
	plane_frame: Dictionary
) -> void:
	var winding_normal := (p1 - p0).cross(p2 - p0)
	if winding_normal.dot(target_normal) < 0.0:
		var tmp := p1
		p1 = p2
		p2 = tmp

	_add_triangle(
		surface,
		SliceVertex.new(p0, target_normal, _cap_uv(p0, plane_origin, plane_frame)),
		SliceVertex.new(p1, target_normal, _cap_uv(p1, plane_origin, plane_frame)),
		SliceVertex.new(p2, target_normal, _cap_uv(p2, plane_origin, plane_frame))
	)


static func _build_mesh(surfaces: Array, materials: Array[Material]) -> ArrayMesh:
	var mesh := ArrayMesh.new()

	for i in range(surfaces.size()):
		var surface: Dictionary = surfaces[i]
		if surface["vertices"].size() < 3:
			continue

		# Vertices are emitted as non-indexed triangles. This keeps clipped edge
		# interpolation simple and avoids sharing vertices with different cap normals.
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(surface["vertices"])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(surface["normals"])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(surface["uvs"])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

		var material: Material = null
		if i < materials.size():
			material = materials[i]
		if material != null:
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)

	return mesh


static func _make_vertex(index: int, vertices: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array) -> SliceVertex:
	var normal := Vector3.UP
	var uv := Vector2.ZERO

	if index < normals.size():
		normal = normals[index]
	if index < uvs.size():
		uv = uvs[index]

	return SliceVertex.new(vertices[index], normal, uv)


static func _new_surface_data() -> Dictionary:
	return {
		"vertices": [],
		"normals": [],
		"uvs": []
	}


static func _add_triangle(surface: Dictionary, a: SliceVertex, b: SliceVertex, c: SliceVertex) -> void:
	for vertex in [a, b, c]:
		surface["vertices"].append(vertex.position)
		surface["normals"].append(vertex.normal.normalized())
		surface["uvs"].append(vertex.uv)


static func _triangulate_fan(surface: Dictionary, polygon: Array) -> void:
	if polygon.size() < 3:
		return

	for i in range(1, polygon.size() - 1):
		_add_triangle(surface, polygon[0], polygon[i], polygon[i + 1])


static func _interpolate_at_plane(a: SliceVertex, b: SliceVertex, distance_a: float, distance_b: float) -> SliceVertex:
	var t := distance_a / (distance_a - distance_b)
	return SliceVertex.new(
		a.position.lerp(b.position, t),
		a.normal.lerp(b.normal, t).normalized(),
		a.uv.lerp(b.uv, t)
	)


static func _inside_half_space(distance: float, keep_positive: bool) -> bool:
	if keep_positive:
		return distance >= -EPSILON
	return distance <= EPSILON


static func _plane_distance(point: Vector3, plane_origin: Vector3, plane_normal: Vector3) -> float:
	return plane_normal.dot(point - plane_origin)


static func _make_plane_frame(normal: Vector3) -> Dictionary:
	var reference_axis := Vector3.UP
	if absf(normal.dot(reference_axis)) > 0.92:
		reference_axis = Vector3.RIGHT

	var tangent := reference_axis.cross(normal).normalized()
	var bitangent := normal.cross(tangent).normalized()
	return {"tangent": tangent, "bitangent": bitangent}


static func _project_to_plane_2d(point: Vector3, plane_origin: Vector3, plane_frame: Dictionary) -> Vector2:
	var local := point - plane_origin
	return Vector2(local.dot(plane_frame["tangent"]), local.dot(plane_frame["bitangent"]))


static func _cap_uv(point: Vector3, plane_origin: Vector3, plane_frame: Dictionary) -> Vector2:
	return _project_to_plane_2d(point, plane_origin, plane_frame) * CAP_UV_SCALE


static func _point_key(point: Vector3) -> String:
	return "%d:%d:%d" % [
		roundi(point.x / SNAP),
		roundi(point.y / SNAP),
		roundi(point.z / SNAP)
	]


static func _edge_key(a: String, b: String) -> String:
	if a < b:
		return "%s|%s" % [a, b]
	return "%s|%s" % [b, a]


static func _contains_point(points: Array, point: Vector3) -> bool:
	for existing in points:
		if existing.distance_squared_to(point) <= EPSILON * EPSILON:
			return true
	return false


static func _remove_near_duplicate_loop_points(loop: Array) -> Array:
	var cleaned: Array[Vector3] = []
	for point in loop:
		if cleaned.is_empty() or cleaned.back().distance_squared_to(point) > EPSILON * EPSILON:
			cleaned.append(point)
	if cleaned.size() > 1 and cleaned[0].distance_squared_to(cleaned.back()) <= EPSILON * EPSILON:
		cleaned.pop_back()
	return cleaned


static func _count_surface_triangles(surfaces: Array) -> int:
	var count := 0
	for surface in surfaces:
		count += int(surface["vertices"].size() / 3)
	return count


static func _signed_tetra_volume(a: Vector3, b: Vector3, c: Vector3) -> float:
	return a.dot(b.cross(c)) / 6.0

extends RefCounted
## Dom 装甲只使用顶点、法线与分面材质。平面和网格均在骨架局部空间。

const EPS := 0.00001


static func split(mesh: ArrayMesh, plane: Plane) -> Array[ArrayMesh]:
	var halves: Array[ArrayMesh] = [ArrayMesh.new(), ArrayMesh.new()]
	var edges := {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var points := [PackedVector3Array(), PackedVector3Array()]
		var shading := [PackedVector3Array(), PackedVector3Array()]
		for start in range(0, indices.size(), 3):
			var poly := [PackedVector3Array(), PackedVector3Array()]
			var smooth := [PackedVector3Array(), PackedVector3Array()]
			var seam := PackedVector3Array()
			for k in 3:
				var a := indices[start + k]
				var b := indices[start + (k + 1) % 3]
				var da := plane.distance_to(vertices[a])
				var db := plane.distance_to(vertices[b])
				for side in 2:
					if da * (1 - side * 2) >= -EPS:
						poly[side].append(vertices[a])
						smooth[side].append(normals[a])
				if absf(da) <= EPS:
					seam.append(vertices[a])
				elif da * db < 0.0 and absf(db) > EPS:
					var t := da / (da - db)
					var p := vertices[a].lerp(vertices[b], t)
					var n := normals[a].lerp(normals[b], t).normalized()
					seam.append(p)
					for side in 2:
						poly[side].append(p)
						smooth[side].append(n)
			if seam.size() == 2:
				_connect(edges, seam[0], seam[1])
			for side in 2:
				for k in range(2, poly[side].size()):
					for index in [0, k - 1, k]:
						points[side].append(poly[side][index])
						shading[side].append(smooth[side][index])
		for side in 2:
			_surface(halves[side], points[side], shading[side], mesh.surface_get_material(surface))
	if edges.is_empty() or halves[0].get_surface_count() == 0 or halves[1].get_surface_count() == 0:
		return []
	var caps := _caps(edges, plane)
	if caps.is_empty():
		return []
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = Color(1.8, 0.23, 0.03)
	hot.cull_mode = BaseMaterial3D.CULL_DISABLED
	hot.resource_name = "CutCap"
	for side in 2:
		var cap_normals := PackedVector3Array()
		cap_normals.resize(caps.size())
		cap_normals.fill(plane.normal * (side * 2 - 1))
		_surface(halves[side], caps, cap_normals, hot)
	return halves


static func _surface(mesh: ArrayMesh, points: PackedVector3Array, normals: PackedVector3Array, material: Material) -> void:
	if points.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _connect(edges: Dictionary, a: Vector3, b: Vector3) -> void:
	# 材质缝两侧的索引不同，按交点位置连接。
	var x := Vector3i((a * 10000.0).round())
	var y := Vector3i((b * 10000.0).round())
	if x == y:
		return
	if not edges.has(x):
		edges[x] = {}
	if not edges.has(y):
		edges[y] = {}
	edges[x][y] = true
	edges[y][x] = true


static func _caps(edges: Dictionary, plane: Plane) -> PackedVector3Array:
	var result := PackedVector3Array()
	var u := plane.normal.cross(Vector3.UP if absf(plane.normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := plane.normal.cross(u)
	while not edges.is_empty():
		var first: Vector3i = edges.keys()[0]
		var current := first
		var contour := PackedVector2Array()
		while edges.has(current):
			var p := Vector3(current) / 10000.0
			contour.append(Vector2(p.dot(u), p.dot(v)))
			var next: Vector3i = edges[current].keys()[0]
			edges[current].erase(next)
			edges[next].erase(current)
			if edges[current].is_empty():
				edges.erase(current)
			if edges[next].is_empty():
				edges.erase(next)
			current = next
			if current == first:
				break
		if contour.size() < 3:
			continue
		var triangles := Geometry2D.triangulate_polygon(contour)
		if triangles.is_empty():
			# 开口装甲或自交轮廓以该轮廓的凸包兜底。
			contour = Geometry2D.convex_hull(contour)
			contour.resize(contour.size() - 1)
			triangles = Geometry2D.triangulate_polygon(contour)
		for i in triangles:
			result.append(plane.get_center() + u * contour[i].x + v * contour[i].y)
	return result

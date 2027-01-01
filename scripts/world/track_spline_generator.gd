class_name TrackSplineGenerator
extends Path3D

## Single source of truth for the closed Desert Canyon Circuit (used by both
## Stage 2 greybox test circuit and Stage 3 Desert Canyon terrain/road).
## Generates deterministic closed Curve3D, road mesh + Layer 1 collision,
## graded shoulders, Layer 2 side containment walls, and spline query helpers.

const LAYER_DRIVABLE: int = 1
const LAYER_OBSTACLES: int = 2

@export var road_width: float = 12.0
@export var shoulder_width: float = 3.5
@export var barrier_offset_from_center: float = 9.5
@export var barrier_height: float = 2.6
@export var sample_step_m: float = 4.0
@export var build_greybox_visuals: bool = true
@export var start_line_offset: float = 32.0

var track_length: float = 0.0
var water_zone_start_offset: float = 0.0
var water_zone_end_offset: float = 0.0

var _road_body: StaticBody3D = null
var _barrier_body: StaticBody3D = null
var _water_marker: MeshInstance3D = null


func _ready() -> void:
	ensure_curve_built()
	if build_greybox_visuals and _road_body == null:
		build_greybox_circuit()


func ensure_curve_built() -> void:
	if curve != null and curve.point_count >= 8 and track_length > 100.0:
		return
	_create_deterministic_canyon_curve()


func _create_deterministic_canyon_curve() -> void:
	# Deterministic ~1,040m closed loop designed around the 4 Level 1 Canyon Rush zones:
	#   Zone 1 (0..220m):   Start/Finish Straight & Fast Sweeper (flat y = 0)
	#   Zone 2 (220..520m): Red Stone Gorge & Banked Hairpin (rises to y = +5.2m)
	#   Zone 3 (520..760m): Shallow Water Crossing Canyon Dip (drops to y = -2.2m)
	#   Zone 4 (760..1040m): Sand Dune Ridge & Return Sweeper (crests y = +4.2m -> 0)
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),         # Start straight south end
		Vector3(0.0, 0.0, -70.0),       # Start/Finish arch straight (offset ~32m)
		Vector3(2.0, 0.2, -145.0),      # Fast straight exit
		Vector3(34.0, 1.4, -205.0),     # Wide sweeping right entry into gorge
		Vector3(96.0, 3.0, -230.0),     # Gorge fast right-hander
		Vector3(162.0, 4.6, -210.0),    # Climbing gorge approach
		Vector3(204.0, 5.2, -155.0),    # Gorge outer sweep before hairpin
		Vector3(212.0, 4.8, -88.0),     # Hairpin entry
		Vector3(168.0, 3.8, -48.0),     # Signature Red Stone Hairpin apex
		Vector3(114.0, 2.2, -74.0),     # Hairpin exit switchback
		Vector3(98.0, 0.2, -12.0),      # Descending toward riverbed dip
		Vector3(136.0, -1.8, 52.0),     # Water crossing entry
		Vector3(166.0, -2.2, 112.0),    # Shallow Water Crossing basin
		Vector3(132.0, -1.0, 168.0),    # Climbing out of riverbed
		Vector3(64.0, 2.0, 186.0),      # Sand Dune Ridge climb
		Vector3(-6.0, 4.2, 158.0),      # Dune ridge crest & natural arch zone
		Vector3(-34.0, 2.2, 98.0),      # Fast sweeping return bend
		Vector3(-12.0, 0.4, 44.0),      # Final corner onto start straight
	]

	var scale_xz: float = 0.86
	var new_curve := Curve3D.new()
	new_curve.bake_interval = 1.0
	var count: int = pts.size()
	var scaled_pts: Array[Vector3] = []
	for p in pts:
		scaled_pts.append(Vector3(p.x * scale_xz, p.y, p.z * scale_xz))
	for i in range(count):
		var p_prev: Vector3 = scaled_pts[(i - 1 + count) % count]
		var p_curr: Vector3 = scaled_pts[i]
		var p_next: Vector3 = scaled_pts[(i + 1) % count]
		# Catmull-Rom smooth tangents (clamped for clean non-kinking corners)
		var tangent: Vector3 = (p_next - p_prev) * 0.24
		new_curve.add_point(p_curr, -tangent, tangent)
	# Close loop seamlessly back to point 0 with matching handles
	var first_in: Vector3 = new_curve.get_point_in(0)
	var first_out: Vector3 = new_curve.get_point_out(0)
	new_curve.add_point(scaled_pts[0], first_in, first_out)

	curve = new_curve
	track_length = curve.get_baked_length()
	# Water crossing sits cleanly around the riverbed basin (~56%..65% of loop)
	water_zone_start_offset = track_length * 0.57
	water_zone_end_offset = track_length * 0.65


func get_track_length() -> float:
	ensure_curve_built()
	return track_length


func wrap_offset(offset: float) -> float:
	ensure_curve_built()
	if track_length <= 0.001:
		return 0.0
	return fposmod(offset, track_length)


func sample_transform_at_offset(offset: float) -> Transform3D:
	ensure_curve_built()
	var s: float = wrap_offset(offset)
	var pos: Vector3 = curve.sample_baked(s, true)
	var ahead_pos: Vector3 = curve.sample_baked(wrap_offset(s + 1.5), true)
	var behind_pos: Vector3 = curve.sample_baked(wrap_offset(s - 1.5), true)
	var forward: Vector3 = (ahead_pos - behind_pos).normalized()
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD

	# Godot forward is -Z, right is +X, up is +Y
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	var up: Vector3 = right.cross(forward).normalized()
	var basis := Basis(right, up, -forward)
	return global_transform * Transform3D(basis, pos)


func get_closest_offset_world(world_pos: Vector3) -> float:
	ensure_curve_built()
	var local_pos: Vector3 = to_local(world_pos)
	return wrap_offset(curve.get_closest_offset(local_pos))


func get_signed_lateral_offset(world_pos: Vector3, spline_offset: float) -> float:
	var xf: Transform3D = sample_transform_at_offset(spline_offset)
	return (world_pos - xf.origin).dot(xf.basis.x)


func get_curvature_ahead(offset: float, look_ahead_m: float) -> float:
	# Returns maximum horizontal heading change (radians) between offset and offset + look_ahead_m.
	ensure_curve_built()
	var xf0: Transform3D = sample_transform_at_offset(offset)
	var f0: Vector3 = -xf0.basis.z
	f0.y = 0.0
	f0 = f0.normalized()

	var max_angle: float = 0.0
	var steps: int = 4
	for i in range(1, steps + 1):
		var sample_s: float = wrap_offset(offset + look_ahead_m * (float(i) / float(steps)))
		var xfi: Transform3D = sample_transform_at_offset(sample_s)
		var fi: Vector3 = -xfi.basis.z
		fi.y = 0.0
		fi = fi.normalized()
		var ang: float = f0.angle_to(fi)
		max_angle = maxf(max_angle, ang)
	return max_angle


func get_reset_transform_for_offset(offset: float, lateral_offset: float = 0.0) -> Transform3D:
	var xf: Transform3D = sample_transform_at_offset(offset)
	var flat_fwd: Vector3 = -xf.basis.z
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() < 0.001:
		flat_fwd = Vector3.FORWARD
	else:
		flat_fwd = flat_fwd.normalized()
	var upright_basis: Basis = Basis.looking_at(flat_fwd, Vector3.UP)
	var pos: Vector3 = xf.origin + upright_basis.x * lateral_offset + Vector3(0.0, 0.25, 0.0)
	return Transform3D(upright_basis, pos)


func build_greybox_circuit() -> void:
	ensure_curve_built()
	_clear_generated_geometry()

	var seg_count: int = maxi(48, int(round(track_length / sample_step_m)))
	var step: float = track_length / float(seg_count)

	# Pre-sample cross-section frames
	var frames: Array[Transform3D] = []
	frames.resize(seg_count)
	for i in range(seg_count):
		frames[i] = sample_transform_at_offset(float(i) * step)

	var road_half: float = road_width * 0.5
	var total_half: float = road_half + shoulder_width
	var wall_half: float = barrier_offset_from_center

	# Materials
	var road_mat := StandardMaterial3D.new()
	road_mat.albedo_texture = _make_road_grid_texture()
	road_mat.roughness = 0.88

	var shoulder_mat := StandardMaterial3D.new()
	shoulder_mat.albedo_color = Color(0.56, 0.48, 0.39)
	shoulder_mat.roughness = 0.94

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.68, 0.34, 0.24)
	wall_mat.roughness = 0.85

	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.16, 0.48, 0.68, 0.72)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.18

	# Build Road Surface + Graded Shoulders (Layer 1: world_drivable)
	var st_road := SurfaceTool.new()
	st_road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_shoulder := SurfaceTool.new()
	st_shoulder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_water := SurfaceTool.new()
	st_water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()

	for i in range(seg_count):
		var next_i: int = (i + 1) % seg_count
		var f0: Transform3D = frames[i]
		var f1: Transform3D = frames[next_i]
		var v0: float = float(i) * step * 0.25
		var v1: float = float(i + 1) * step * 0.25

		var p0_l: Vector3 = f0.origin - f0.basis.x * road_half
		var p0_r: Vector3 = f0.origin + f0.basis.x * road_half
		var p1_l: Vector3 = f1.origin - f1.basis.x * road_half
		var p1_r: Vector3 = f1.origin + f1.basis.x * road_half

		var s0_l: Vector3 = f0.origin - f0.basis.x * total_half - Vector3(0.0, 0.18, 0.0)
		var s0_r: Vector3 = f0.origin + f0.basis.x * total_half - Vector3(0.0, 0.18, 0.0)
		var s1_l: Vector3 = f1.origin - f1.basis.x * total_half - Vector3(0.0, 0.18, 0.0)
		var s1_r: Vector3 = f1.origin + f1.basis.x * total_half - Vector3(0.0, 0.18, 0.0)

		# Road main quad (Godot CW front-face when viewed from +Y -> +Y upward normal!)
		_add_uv_quad(st_road, p0_l, p1_l, p1_r, p0_r, Vector2(0, v0), Vector2(0, v1), Vector2(1, v1), Vector2(1, v0))
		_append_quad_faces(col_faces, p0_l, p1_l, p1_r, p0_r)

		# Left & Right drivable shoulders (+Y upward normal)
		_add_uv_quad(st_shoulder, s0_l, s1_l, p1_l, p0_l, Vector2(0, v0), Vector2(0, v1), Vector2(1, v1), Vector2(1, v0))
		_append_quad_faces(col_faces, s0_l, s1_l, p1_l, p0_l)
		_add_uv_quad(st_shoulder, p0_r, p1_r, s1_r, s0_r, Vector2(0, v0), Vector2(0, v1), Vector2(1, v1), Vector2(1, v0))
		_append_quad_faces(col_faces, p0_r, p1_r, s1_r, s0_r)

		# Stage 2 greybox water crossing indicator strip (non-colliding visual cue, +Y normal)
		var s_mid: float = (float(i) + 0.5) * step
		if s_mid >= water_zone_start_offset and s_mid <= water_zone_end_offset:
			var wl0: Vector3 = p0_l + Vector3(0.0, 0.12, 0.0)
			var wr0: Vector3 = p0_r + Vector3(0.0, 0.12, 0.0)
			var wl1: Vector3 = p1_l + Vector3(0.0, 0.12, 0.0)
			var wr1: Vector3 = p1_r + Vector3(0.0, 0.12, 0.0)
			_add_uv_quad(st_water, wl0, wl1, wr1, wr0, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))

	st_road.generate_normals()
	st_shoulder.generate_normals()

	_road_body = StaticBody3D.new()
	_road_body.name = "GeneratedRoadBody"
	_road_body.collision_layer = LAYER_DRIVABLE
	_road_body.collision_mask = 0

	var road_mi := MeshInstance3D.new()
	road_mi.name = "RoadMesh"
	road_mi.mesh = st_road.commit()
	road_mi.material_override = road_mat
	_road_body.add_child(road_mi)

	var shoulder_mi := MeshInstance3D.new()
	shoulder_mi.name = "ShoulderMesh"
	shoulder_mi.mesh = st_shoulder.commit()
	shoulder_mi.material_override = shoulder_mat
	_road_body.add_child(shoulder_mi)

	var col_shape := ConcavePolygonShape3D.new()
	col_shape.backface_collision = true
	col_shape.set_faces(col_faces)
	var col_node := CollisionShape3D.new()
	col_node.shape = col_shape
	_road_body.add_child(col_node)
	add_child(_road_body)

	# Water indicator visual
	st_water.generate_normals()
	_water_marker = MeshInstance3D.new()
	_water_marker.name = "WaterZoneGreyboxMarker"
	_water_marker.mesh = st_water.commit()
	_water_marker.material_override = water_mat
	add_child(_water_marker)

	# Build Continuous Side Barriers (Layer 2: world_obstacles)
	var st_wall := SurfaceTool.new()
	st_wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall_faces := PackedVector3Array()

	for i in range(seg_count):
		var next_i: int = (i + 1) % seg_count
		var f0: Transform3D = frames[i]
		var f1: Transform3D = frames[next_i]
		var h_vec := Vector3(0.0, barrier_height, 0.0)
		var base_drop := Vector3(0.0, -0.5, 0.0)

		# Left barrier inner face (Godot CW facing +X toward track)
		var lb0: Vector3 = f0.origin - f0.basis.x * wall_half + base_drop
		var lb1: Vector3 = f1.origin - f1.basis.x * wall_half + base_drop
		var lt0: Vector3 = lb0 + h_vec
		var lt1: Vector3 = lb1 + h_vec
		_add_uv_quad(st_wall, lb0, lt0, lt1, lb1, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
		_append_quad_faces(wall_faces, lb0, lt0, lt1, lb1)
		_add_uv_quad(st_wall, lb1, lt1, lt0, lb0, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))

		# Right barrier inner face (Godot CW facing -X toward track)
		var rb0: Vector3 = f0.origin + f0.basis.x * wall_half + base_drop
		var rb1: Vector3 = f1.origin + f1.basis.x * wall_half + base_drop
		var rt0: Vector3 = rb0 + h_vec
		var rt1: Vector3 = rb1 + h_vec
		_add_uv_quad(st_wall, rb1, rt1, rt0, rb0, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
		_append_quad_faces(wall_faces, rb1, rt1, rt0, rb0)
		_add_uv_quad(st_wall, rb0, rt0, rt1, rb1, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))

	st_wall.generate_normals()
	_barrier_body = StaticBody3D.new()
	_barrier_body.name = "GeneratedTrackBarriers"
	_barrier_body.collision_layer = LAYER_OBSTACLES
	_barrier_body.collision_mask = 0

	var wall_mi := MeshInstance3D.new()
	wall_mi.name = "BarrierMesh"
	wall_mi.mesh = st_wall.commit()
	wall_mi.material_override = wall_mat
	_barrier_body.add_child(wall_mi)

	var wall_col := ConcavePolygonShape3D.new()
	wall_col.backface_collision = true
	wall_col.set_faces(wall_faces)
	var wall_col_node := CollisionShape3D.new()
	wall_col_node.shape = wall_col
	_barrier_body.add_child(wall_col_node)
	add_child(_barrier_body)


func _clear_generated_geometry() -> void:
	for n in [_road_body, _barrier_body, _water_marker]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	_road_body = null
	_barrier_body = null
	_water_marker = null


func _add_uv_quad(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2
) -> void:
	st.set_uv(uva); st.add_vertex(a)
	st.set_uv(uvb); st.add_vertex(b)
	st.set_uv(uvc); st.add_vertex(c)

	st.set_uv(uva); st.add_vertex(a)
	st.set_uv(uvc); st.add_vertex(c)
	st.set_uv(uvd); st.add_vertex(d)


func _append_quad_faces(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	faces.append(a); faces.append(b); faces.append(c)
	faces.append(a); faces.append(c); faces.append(d)


func _make_road_grid_texture() -> ImageTexture:
	var w: int = 256
	var h: int = 256
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in range(h):
		for x in range(w):
			var base: Color = Color(0.32, 0.29, 0.26)
			# Subtle tire-track shading + dashed centerline + crisp road edge lines
			var u: float = float(x) / float(w)
			var v: float = float(y) / float(h)
			if u < 0.035 or u > 0.965:
				base = Color(0.86, 0.82, 0.74)
			elif absf(u - 0.5) < 0.015 and v < 0.52:
				base = Color(0.82, 0.68, 0.30)
			elif ((x / 32) + (y / 32)) % 2 == 0:
				base = base.lightened(0.04)
			img.set_pixel(x, y, base)
	return ImageTexture.create_from_image(img)

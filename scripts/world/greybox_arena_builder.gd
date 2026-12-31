class_name GreyboxArenaBuilder
extends Node3D

## Procedurally builds the Stage 1 greybox vehicle physics proving ground:
## - Flat 280m x 280m drivable floor (Layer 1) with 1m/4m checkerboard scale grid
## - 12m-wide straightaway reference markings
## - Washboard speed bumps (Layer 1)
## - Jump ramp + flat landing strip (Layer 1)
## - Sloped hill + plateau (Layer 1)
## - Perimeter walls + crash barriers + slalom pillars (Layer 2)

const LAYER_DRIVABLE: int = 1
const LAYER_OBSTACLES: int = 2

var _floor_mat: StandardMaterial3D
var _lane_mat: StandardMaterial3D
var _bump_mat: StandardMaterial3D
var _ramp_mat: StandardMaterial3D
var _hill_mat: StandardMaterial3D
var _obstacle_mat: StandardMaterial3D


func _ready() -> void:
	_create_materials()
	_build_base_floor()
	_build_reference_straightaway()
	_build_washboard_bumps()
	_build_jump_ramp()
	_build_sloped_hill()
	_build_obstacles_and_perimeter()
	_tint_dummy_vehicle()


func _tint_dummy_vehicle() -> void:
	var dummy_body: MeshInstance3D = get_node_or_null("TestDummyVehicle/VisualPivot/BodyRoot/BodyMesh") as MeshInstance3D
	if dummy_body != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.14, 0.56, 0.68)
		mat.roughness = 0.42
		mat.metallic = 0.15
		dummy_body.material_override = mat


func _create_materials() -> void:
	var grid_tex: ImageTexture = _make_checker_texture(256, Color(0.50, 0.52, 0.55), Color(0.42, 0.44, 0.47))

	_floor_mat = StandardMaterial3D.new()
	_floor_mat.albedo_texture = grid_tex
	_floor_mat.uv1_triplanar = true
	_floor_mat.uv1_scale = Vector3(0.25, 0.25, 0.25)  # 4m checker tiles
	_floor_mat.roughness = 0.90

	_lane_mat = StandardMaterial3D.new()
	_lane_mat.albedo_color = Color(0.24, 0.25, 0.27)
	_lane_mat.roughness = 0.85

	_bump_mat = StandardMaterial3D.new()
	_bump_mat.albedo_color = Color(0.76, 0.62, 0.22)
	_bump_mat.roughness = 0.80

	_ramp_mat = StandardMaterial3D.new()
	_ramp_mat.albedo_color = Color(0.28, 0.56, 0.72)
	_ramp_mat.roughness = 0.78

	_hill_mat = StandardMaterial3D.new()
	_hill_mat.albedo_color = Color(0.45, 0.62, 0.44)
	_hill_mat.roughness = 0.85

	_obstacle_mat = StandardMaterial3D.new()
	_obstacle_mat.albedo_color = Color(0.78, 0.26, 0.20)
	_obstacle_mat.roughness = 0.70


func _make_checker_texture(size: int, c1: Color, c2: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var half: int = size / 2
	for y in range(size):
		for x in range(size):
			var is_light: bool = ((x < half) != (y < half))
			var col: Color = c1 if is_light else c2
			if x == 0 or y == 0 or x == half or y == half:
				col = col.darkened(0.18)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _add_static_box(
	parent: Node3D,
	box_name: String,
	pos: Vector3,
	size: Vector3,
	rot_deg: Vector3,
	layer: int,
	mat: Material
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = box_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = pos
	body.rotation_degrees = rot_deg

	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)

	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)

	parent.add_child(body)
	return body


func _add_wedge_ramp(
	parent: Node3D,
	ramp_name: String,
	origin: Vector3,
	width: float,
	length: float,
	height: float,
	facing_neg_z: bool,
	mat: Material
) -> StaticBody3D:
	# Builds a crisp triangular prism ramp flush with y=0 at entry and rising to `height`.
	var body := StaticBody3D.new()
	body.name = ramp_name
	body.collision_layer = LAYER_DRIVABLE
	body.collision_mask = 0
	body.position = origin

	var hw: float = width * 0.5
	var z_low: float = length * 0.5 if facing_neg_z else -length * 0.5
	var z_high: float = -length * 0.5 if facing_neg_z else length * 0.5

	var pts := PackedVector3Array([
		Vector3(-hw, 0.0, z_low),
		Vector3(hw, 0.0, z_low),
		Vector3(-hw, 0.0, z_high),
		Vector3(hw, 0.0, z_high),
		Vector3(-hw, height, z_high),
		Vector3(hw, height, z_high),
	])

	var convex := ConvexPolygonShape3D.new()
	convex.points = pts
	var col := CollisionShape3D.new()
	col.shape = convex
	body.add_child(col)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Order vertices CCW for outward normals depending on direction
	if facing_neg_z:
		# Sloped top face
		_add_quad(st, pts[0], pts[1], pts[5], pts[4])
		# Vertical back face (z_high)
		_add_quad(st, pts[4], pts[5], pts[3], pts[2])
		# Bottom face
		_add_quad(st, pts[2], pts[3], pts[1], pts[0])
		# Left triangle (-hw)
		_add_tri(st, pts[0], pts[4], pts[2])
		# Right triangle (+hw)
		_add_tri(st, pts[1], pts[3], pts[5])
	else:
		_add_quad(st, pts[1], pts[0], pts[4], pts[5])
		_add_quad(st, pts[5], pts[4], pts[2], pts[3])
		_add_quad(st, pts[3], pts[2], pts[0], pts[1])
		_add_tri(st, pts[0], pts[2], pts[4])
		_add_tri(st, pts[1], pts[5], pts[3])

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	body.add_child(mi)

	parent.add_child(body)
	return body


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_tri(st, a, b, c)
	_add_tri(st, a, c, d)


func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _build_base_floor() -> void:
	_add_static_box(
		self,
		"GroundFloor",
		Vector3(0.0, -1.0, 0.0),
		Vector3(280.0, 2.0, 280.0),
		Vector3.ZERO,
		LAYER_DRIVABLE,
		_floor_mat
	)


func _build_reference_straightaway() -> void:
	# Pure visual 12m-wide lane reference strip flush on floor (no collision interference).
	var lane := MeshInstance3D.new()
	lane.name = "ReferenceRoad12m"
	var quad := PlaneMesh.new()
	quad.size = Vector2(12.0, 190.0)
	lane.mesh = quad
	lane.material_override = _lane_mat
	lane.position = Vector3(0.0, 0.015, -5.0)
	add_child(lane)

	# White border lines marking exact 12m road width
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.92, 0.92, 0.92)
	stripe_mat.roughness = 0.8
	for side in [-1.0, 1.0]:
		var stripe := MeshInstance3D.new()
		var sm := PlaneMesh.new()
		sm.size = Vector2(0.25, 190.0)
		stripe.mesh = sm
		stripe.material_override = stripe_mat
		stripe.position = Vector3(side * 5.88, 0.02, -5.0)
		add_child(stripe)


func _build_washboard_bumps() -> void:
	# 6 smooth drivable speed bumps along x = -18m (from z = 15 down to z = -25)
	var group := Node3D.new()
	group.name = "WashboardZone"
	add_child(group)

	for i in range(6):
		var z_pos: float = 15.0 - float(i) * 7.5
		var bump_h: float = 0.22 + (0.04 if (i % 2 == 1) else 0.0)
		# Symmetrical double-wedge bump: 1.6m up + 1.6m down = 3.2m smooth crest
		_add_wedge_ramp(group, "BumpUp_%d" % i, Vector3(-18.0, 0.0, z_pos + 0.8), 10.0, 1.6, bump_h, true, _bump_mat)
		_add_wedge_ramp(group, "BumpDown_%d" % i, Vector3(-18.0, 0.0, z_pos - 0.8), 10.0, 1.6, bump_h, false, _bump_mat)


func _build_jump_ramp() -> void:
	# Smooth ~13-degree launch ramp along x = +18m (z = 12 to z = 4) rising to 1.45m
	var group := Node3D.new()
	group.name = "JumpRampZone"
	add_child(group)
	_add_wedge_ramp(group, "LaunchRamp", Vector3(18.0, 0.0, 8.0), 10.0, 6.4, 1.45, true, _ramp_mat)


func _build_sloped_hill() -> void:
	# Gentle ~11.5-degree hill + plateau + exit ramp along x = +44m
	var group := Node3D.new()
	group.name = "SlopedHillZone"
	add_child(group)
	_add_wedge_ramp(group, "HillClimb", Vector3(44.0, 0.0, 16.0), 14.0, 12.0, 2.4, true, _hill_mat)
	_add_static_box(group, "HillPlateau", Vector3(44.0, 1.2, 0.0), Vector3(14.0, 2.4, 20.0), Vector3.ZERO, LAYER_DRIVABLE, _hill_mat)
	_add_wedge_ramp(group, "HillDescent", Vector3(44.0, 0.0, -16.0), 14.0, 12.0, 2.4, false, _hill_mat)


func _build_obstacles_and_perimeter() -> void:
	var group := Node3D.new()
	group.name = "ObstaclesAndWalls"
	add_child(group)

	# Perimeter walls (280m x 280m arena)
	var wall_h: float = 4.0
	var wall_t: float = 2.0
	_add_static_box(group, "WallNorth", Vector3(0.0, wall_h * 0.5, -139.0), Vector3(280.0, wall_h, wall_t), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)
	_add_static_box(group, "WallSouth", Vector3(0.0, wall_h * 0.5, 139.0), Vector3(280.0, wall_h, wall_t), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)
	_add_static_box(group, "WallWest", Vector3(-139.0, wall_h * 0.5, 0.0), Vector3(wall_t, wall_h, 280.0), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)
	_add_static_box(group, "WallEast", Vector3(139.0, wall_h * 0.5, 0.0), Vector3(wall_t, wall_h, 280.0), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)

	# Dedicated crash-test barrier block on the west lane (x = -42m, z = -10m)
	_add_static_box(group, "CrashBarrierBlock", Vector3(-42.0, 1.5, -10.0), Vector3(12.0, 3.0, 2.4), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)

	# Slalom bollards on the skidpad (x = -42m, z = 20..60m)
	for i in range(4):
		var z_p: float = 60.0 - float(i) * 14.0
		var x_off: float = -36.0 if (i % 2 == 0) else -48.0
		_add_static_box(group, "SlalomPillar_%d" % i, Vector3(x_off, 1.25, z_p), Vector3(1.5, 2.5, 1.5), Vector3.ZERO, LAYER_OBSTACLES, _obstacle_mat)

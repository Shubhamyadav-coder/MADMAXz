extends SceneTree

var _failures: Array[String] = []


func _check(condition: bool, label: String) -> void:
	if condition:
		print("[PASS] ", label)
	else:
		print("[FAIL] ", label)
		_failures.append(label)


func _has_key_binding(action_name: StringName, expected_keycode: int) -> bool:
	if not InputMap.has_action(action_name):
		return false
	for event in InputMap.action_get_events(action_name):
		if event is InputEventKey:
			if event.keycode == expected_keycode or event.physical_keycode == expected_keycode:
				return true
	return false


func _init() -> void:
	print("=== STAGE 0 FOUNDATION AUTOMATED CHECK ===")

	# 1. Engine version check
	var ver: Dictionary = Engine.get_version_info()
	_check(ver.major == 4 and ver.minor == 8 and ver.status == "stable", "Godot version is 4.8 stable (%d.%d.%s)" % [ver.major, ver.minor, ver.status])

	# 2. Renderer & Display
	var renderer: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	_check(renderer == "forward_plus", "Renderer is forward_plus (actual: %s)" % renderer)
	var vw: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var vh: int = int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	_check(vw == 1920 and vh == 1080, "Viewport configured for 1920x1080 (actual: %dx%d)" % [vw, vh])

	# 3. Physics clock & 3D Physics Interpolation
	var hz: int = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 0))
	_check(hz == 60, "Physics tick rate is 60 Hz (actual: %d)" % hz)
	var interp: bool = bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))
	_check(interp == true, "3D Physics Interpolation enabled (actual: %s)" % str(interp))

	# 4. Standardized 3D Collision Layers
	var expected_layers := {
		"layer_names/3d_physics/layer_1": "world_drivable",
		"layer_names/3d_physics/layer_2": "world_obstacles",
		"layer_names/3d_physics/layer_3": "vehicles",
		"layer_names/3d_physics/layer_4": "triggers",
	}
	for setting_key in expected_layers:
		var actual_val: String = str(ProjectSettings.get_setting(setting_key, ""))
		_check(actual_val == expected_layers[setting_key], "%s == '%s' (actual: '%s')" % [setting_key, expected_layers[setting_key], actual_val])

	# 5. Input Map Actions & Key Bindings
	var expected_inputs := {
		&"accelerate": [KEY_W, KEY_UP],
		&"brake_reverse": [KEY_S, KEY_DOWN],
		&"steer_left": [KEY_A, KEY_LEFT],
		&"steer_right": [KEY_D, KEY_RIGHT],
		&"handbrake": [KEY_SPACE],
		&"nitro": [KEY_SHIFT],
		&"reset_vehicle": [KEY_R],
		&"pause": [KEY_ESCAPE],
	}
	for action_name in expected_inputs:
		_check(InputMap.has_action(action_name), "Input action '%s' exists" % String(action_name))
		for key_code in expected_inputs[action_name]:
			_check(_has_key_binding(action_name, key_code), "Input action '%s' binds keycode %d" % [String(action_name), key_code])

	# 6. Main Scene Load & Instantiation
	var main_scene_path: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(main_scene_path == "res://scenes/main/main.tscn", "Main scene path is res://scenes/main/main.tscn")
	var packed: Resource = load(main_scene_path)
	_check(packed is PackedScene, "Main scene loads as PackedScene")
	if packed is PackedScene:
		var inst: Node = (packed as PackedScene).instantiate()
		_check(inst != null and inst is Node3D, "Main scene instantiates cleanly as Node3D")
		if inst != null:
			inst.free()

	print("=== SUMMARY: %d failure(s) ===" % _failures.size())
	quit(0 if _failures.is_empty() else 1)

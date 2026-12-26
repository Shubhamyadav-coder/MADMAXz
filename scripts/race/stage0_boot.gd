extends Node3D

@onready var _status_label: Label = $CanvasLayer/PanelContainer/MarginContainer/VBoxContainer/StatusLabel


func _ready() -> void:
	var version_info: Dictionary = Engine.get_version_info()
	var version_str: String = "%d.%d.%s" % [version_info.major, version_info.minor, version_info.status]
	var physics_hz: int = Engine.physics_ticks_per_second
	var interp: bool = ProjectSettings.get_setting("physics/common/physics_interpolation", false)
	var renderer: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"))

	if _status_label != null:
		_status_label.text = "Godot %s | Renderer: %s | Physics: %d Hz | Interpolation: %s" % [
			version_str,
			renderer,
			physics_hz,
			"ON" if interp else "OFF",
		]
	print("[CanyonRush] Stage 0 boot OK — Godot %s (%s, %d Hz, interp=%s)" % [
		version_str,
		renderer,
		physics_hz,
		str(interp),
	])

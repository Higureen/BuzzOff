extends MeshInstance3D

@export var flash_intensity: float = 0.85
@export var fade_time: float = 0.7

var _material: ShaderMaterial
var _tween: Tween


func _ready() -> void:
	_material = material_override as ShaderMaterial
	_material.set_shader_parameter("intensity", 0.0)
	hide()
	GameManager.player_bitten.connect(_flash)


func _flash() -> void:
	if _tween != null:
		_tween.kill()

	show()
	_material.set_shader_parameter("intensity", flash_intensity)

	_tween = create_tween()
	_tween.tween_method(
		func(v: float) -> void:
			_material.set_shader_parameter("intensity", v),
		flash_intensity,
		0.0,
		fade_time
	)
	_tween.finished.connect(hide)

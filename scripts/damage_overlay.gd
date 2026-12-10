extends MeshInstance3D

@export var flash_intensity: float = 0.85
@export var fade_time: float = 0.7
@export var warning_interval: float = 30.0

@export_group("Low health pulse")
@export var low_health_threshold: int = 1
@export var pulse_min: float = 0.15   # dimmest point of the pulse
@export var pulse_max: float = 0.45   # brightest point of the pulse
@export var pulse_rate: float = 1.3   # pulses per second
@export var pulse_fade_speed: float = 3.0

@export_group("Heal flash")
@export var heal_intensity: float = 0.6
@export var heal_fade_time: float = 0.9
@export var damage_color: Color = Color(0.8, 0.0, 0.0)
@export var heal_color: Color = Color(0.1, 0.9, 0.2)


@onready var _warning_sound: AudioStreamPlayer = $WarningSound
@onready var _warning_sound2: AudioStreamPlayer = $WarningSound2

var _warning_timer: float = 0.0
var _material: ShaderMaterial
var _flash: float = 0.0        # bite flash, tweened down to 0
var _low_amount: float = 0.0   # 0..1, fades the pulse in and out
var _low_health: bool = false
var _time: float = 0.0
var _tween: Tween
var _heal: float = 0.0
var _heal_tween: Tween

func _ready() -> void:
	_material = material_override as ShaderMaterial
	_material.set_shader_parameter("intensity", 0.0)
	hide()

	GameManager.player_bitten.connect(_on_bitten)
	GameManager.game_data_changed.connect(_update_low_health)
	_update_low_health()
	
	GameManager.player_healed.connect(_on_healed)



func _update_low_health() -> void:
	var was_low := _low_health

	_low_health = (
		GameManager.run_active
		and GameManager.health > 0
		and GameManager.health <= low_health_threshold
	)

	if _low_health and not was_low:
		_warning_sound.play()
		_warning_timer = warning_interval  # next sound comes after 30 s              # play right away, then every interval


func _on_bitten() -> void:
	if _tween != null:
		_tween.kill()

	_flash = flash_intensity
	_tween = create_tween()
	_tween.tween_property(self, "_flash", 0.0, fade_time)
	
func _on_healed() -> void:
	if _heal_tween != null:
		_heal_tween.kill()

	_heal = heal_intensity
	_heal_tween = create_tween()
	_heal_tween.tween_property(self, "_heal", 0.0, heal_fade_time)

func _process(delta: float) -> void:
	_time += delta

	_low_amount = move_toward(
		_low_amount,
		1.0 if _low_health else 0.0,
		delta * pulse_fade_speed
	)

	var wave: float = sin(_time * TAU * pulse_rate) * 0.5 + 0.5
	var pulse: float = lerpf(pulse_min, pulse_max, wave) * _low_amount

	# The brighter of the two wins, so a bite flash shows over the pulse
	var red_value: float = maxf(_flash, pulse)
	var value: float = maxf(red_value, _heal)

	# Green only while the heal flash is the strongest thing on screen
	var tint: Color = heal_color if _heal > red_value else damage_color
	_material.set_shader_parameter("tint", tint)
	_material.set_shader_parameter("intensity", value)
	visible = value > 0.001
	if _low_health:
		_warning_timer -= delta
		if _warning_timer <= 0.0:
			_warning_timer = warning_interval
			_warning_sound2.play()
	else:
		_warning_sound.stop()
		_warning_sound2.stop()

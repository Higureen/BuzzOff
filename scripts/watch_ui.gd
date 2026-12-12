extends Control

var _last_health: int = -1
var _flash_left: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	GameManager.game_data_changed.connect(_update_health)
	_update_health()


func _update_health() -> void:
	if _last_health >= 0 and GameManager.health < _last_health:
		_flash_left = 0.3

	_last_health = GameManager.health
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_flash_left = maxf(0.0, _flash_left - delta)

	if GameManager.health <= 1 or _flash_left > 0.0:
		queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var maximum: int = maxi(GameManager.MAX_HEALTH, 1)
	var health: int = clampi(GameManager.health, 0, maximum)
	var ratio: float = float(health) / float(maximum)

	var color := Color(0.3, 1.0, 0.75)

	if health <= 1:
		color = Color(1.0, 0.2, 0.18)
	elif health <= 2:
		color = Color(1.0, 0.65, 0.15)

	var pulse: float = 1.0

	if health <= 1:
		pulse = 0.65 + 0.35 * (
			sin(_time * TAU * 1.2) * 0.5 + 0.5
		)

	color = Color(
		color.r * pulse,
		color.g * pulse,
		color.b * pulse,
		1.0
	)

	# tamsus apvalus ekranas
	draw_circle(
		center,
		125.0,
		Color(0.025, 0.04, 0.055)
	)

	# trumpas blyksnis gavus zala
	if _flash_left > 0.0:
		draw_circle(
			center,
			122.0,
			Color(
				0.8, 0.05, 0.03,
				_flash_left / 0.3 * 0.4
			)
		)

	# gyvybiu lanko fonas
	var start: float = deg_to_rad(120.0)
	var finish: float = deg_to_rad(420.0)

	draw_arc(
		center,
		99.0,
		start,
		finish,
		80,
		Color(0.12, 0.17, 0.2),
		12.0,
		true
	)

	# likusios gyvybes
	if health > 0:
		draw_arc(
			center,
			99.0,
			start,
			lerpf(start, finish, ratio),
			80,
			color,
			12.0,
			true
		)

	_draw_centered("♥", center.y - 5.0, 48, color)
	_draw_centered(
		"%d / %d" % [health, maximum],
		center.y + 44.0,
		36,
		Color(0.92, 0.96, 1.0)
	)


func _draw_centered(
	value: String,
	baseline: float,
	font_size: int,
	color: Color
) -> void:
	var font: Font = get_theme_default_font()

	var text_size: Vector2 = font.get_string_size(
		value,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size
	)

	draw_string(
		font,
		Vector2((size.x - text_size.x) * 0.5, baseline),
		value,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		color
	)

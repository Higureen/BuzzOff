extends Node3D

@export var open_angle := 105.0      # how far the door opens (degrees)
@export var direction := 1.0         # set to -1 if it opens toward the wrong side
@export var both_ways_vr := true     # VR grab can push it either way
@export var grab_action := "grip_click"
@export var required_waves := 0      # 0 = door is never locked
@export var desktop_test := true     # press T to toggle (testing only)
@export var locked_sound: AudioStream

@onready var body_shape: CollisionShape3D = $DoorBody/CollisionShape3D
@onready var label: Label3D = $StatusLabel
@export var grab_distance: float = 0.25

@onready var left_controller: XRController3D = (
	get_tree().current_scene.get_node_or_null("XROrigin3D/LeftHand")
)

@onready var right_controller: XRController3D = (
	get_tree().current_scene.get_node_or_null("XROrigin3D/RightHand")
)

@onready var knob_shape: CollisionShape3D = $Knob/CollisionShape3D
var locked := false
var haptic_cooldown := 0.0
var closed_y := 0.0
var angle := 0.0
var tween: Tween
var sound_player: AudioStreamPlayer3D

var hovering := {}
var hand: XRController3D = null
var grab_angle := 0.0
var angle_start := 0.0


func _ready():
	closed_y = rotation.y
	$Knob.area_entered.connect(_on_enter)
	$Knob.area_exited.connect(_on_exit)

	sound_player = AudioStreamPlayer3D.new()
	sound_player.stream = locked_sound
	add_child(sound_player)

	GameManager.waves_changed.connect(_update_lock)
	_update_lock()


func _set_angle(a: float):
	angle = a
	rotation.y = closed_y + angle


func _update_lock():
	var should_lock = GameManager.waves_survived < required_waves
	if should_lock and not locked and abs(angle) > 0.01:
		# re-lock (e.g. new run): swing shut
		if tween:
			tween.kill()
		tween = create_tween()
		tween.tween_method(_set_angle, angle, 0.0, 0.4)
	locked = should_lock
	_update_label()


func _update_label():
	label.visible = locked
	if locked:
		label.text = "🔒\nWave %d/%d" % [
			mini(GameManager.waves_survived, required_waves), required_waves]


func _locked_feedback(controller: XRController3D = null):
	if haptic_cooldown > 0.0:
		return
	haptic_cooldown = 0.6
	if sound_player.stream:
		sound_player.play()
	if controller:
		controller.trigger_haptic_pulse("haptic", 0.0, 0.6, 0.15, 0.0)


func _on_enter(area):
	if area.is_in_group("hand") and area.get_parent() is XRController3D:
		hovering[area.get_parent()] = true


func _on_exit(area):
	if area.get_parent() in hovering:
		hovering.erase(area.get_parent())


func _hand_angle(h: XRController3D) -> float:
	var v = get_parent().to_local(h.global_position) - position
	return atan2(v.x, v.z)


func _process(delta: float) -> void:
	haptic_cooldown = maxf(0.0, haptic_cooldown - delta)

	if hand == null:
		for controller in [left_controller, right_controller]:
			if not is_instance_valid(controller):
				continue

			if not controller.get_is_active():
				continue

			var distance: float = controller.global_position.distance_to(
				knob_shape.global_position
			)

			if distance > grab_distance:
				continue

			# "grip" yra soninio mygtuko nuspaudimo stiprumas
			if controller.get_float("grip") < 0.6:
				continue

			if locked:
				_locked_feedback(controller)
				continue

			hand = controller
			grab_angle = _hand_angle(hand)
			angle_start = angle

			if tween:
				tween.kill()

			break

	else:
		if not is_instance_valid(hand):
			hand = null

		elif not hand.get_is_active():
			hand = null

		elif hand.get_float("grip") < 0.3:
			hand = null

		else:
			var diff: float = angle_difference(
				grab_angle,
				_hand_angle(hand)
			)

			var minimum_angle: float = (
				-deg_to_rad(open_angle)
				if both_ways_vr
				else 0.0
			)

			var new_angle: float = clampf(
				angle_start + diff * direction,
				minimum_angle,
				deg_to_rad(open_angle)
			)

			_set_angle(new_angle)

	body_shape.disabled = absf(angle) > deg_to_rad(5.0)

# Cia tiesiog desktop test script


func _unhandled_input(event):
	if not desktop_test:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		var cam = get_viewport().get_camera_3d()
		if cam == null or cam.global_position.distance_to(global_position) > 3.0:
			return
		if locked:
			_locked_feedback()
			return
		var opening = abs(angle) < deg_to_rad(5.0)
		var target = deg_to_rad(open_angle) if opening else 0.0
		if tween:
			tween.kill()
		tween = create_tween()
		tween.tween_method(_set_angle, angle, target, 0.6)

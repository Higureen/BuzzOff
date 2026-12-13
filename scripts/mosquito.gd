extends Area3D

enum State { APPROACH, FLEE, LANDING, RESTING }
@onready var model: Node3D = $MeshInstance3D
@onready var damaged_model: Node3D = get_node_or_null("DamagedModel")
@onready var anim: AnimationPlayer = model.find_child("AnimationPlayer", true, false)

var _damaged_anim: AnimationPlayer
var _is_damaged: bool = false
@export var approach_speed: float = 0.45
@export var attack_speed: float = 1.7
@export var turn_speed: float = 8.0
@export var model_yaw_offset_deg: float = 0.0 
@export var flee_speed: float = 1.8
@export var reward: int = 1
@export var attack_interval: float = 5.0
@export var attack_warning_time: float = 0.4
@export var fly_clip: String = ""   # normal flap clip; empty = auto-detect
@export var charge_trans_clip: StringName = &"ChargeTrans"
@export var charge_fly_clip: StringName = &"ChargeFly"

var _fly_clip: StringName = &""

var _attack_prepared: bool = false
var _attack_warning_left: float = 0.0
var _normal_buzz_pitch: float = 1.0
var _attack_material: StandardMaterial3D
#var _warning_meshes: Array[MeshInstance3D] = []
var is_fast: bool = false
var _next_attack: float = 0.0
var habitat: Node
var is_dead: bool = false
var state: State = State.APPROACH
var hp: int = 1
var _time: float = 0.0
var _phase: float = 0.0
var _timer: float = 4.0
var _light_timer: float = 0.0

var _threat: Node3D
var _perch: Marker3D
var _landing_target: Vector3

var _avoid_target: Vector3
var _avoid_timer: float = 0.0

var _flight_shape: SphereShape3D = SphereShape3D.new()

@onready var buzz: AudioStreamPlayer3D = $Buzz
#@onready var wings: Node3D = $Wings


func _ready() -> void:
	buzz.bus = &"Buzz"
	add_to_group("mosquito")
	_start_flapping(anim)
	# Uodas nebemirsta vien paspaudus ant jo.
	input_ray_pickable = false

	_flight_shape.radius = 0.05
	_phase = randf_range(0.0, TAU)
	_timer = randf_range(4.0, 8.0)

	var visual_size: float = 0.65 if is_fast else 0.80

	model.scale *= visual_size

	if damaged_model != null:
		damaged_model.scale *= visual_size
		damaged_model.visible = false
		_damaged_anim = damaged_model.find_child("AnimationPlayer", true, false)
		_start_flapping(_damaged_anim)
		if _damaged_anim != null:
			_damaged_anim.pause()   # idle until it's swapped in
	#$Wings.scale *= visual_size

	if is_fast:
		buzz.pitch_scale = randf_range(1.18, 1.30)
	else:
		buzz.pitch_scale = randf_range(0.94, 1.06)
	_next_attack = attack_interval * randf_range(0.7, 1.3)
	_normal_buzz_pitch = buzz.pitch_scale
	_setup_attack_warning()

func _face_direction(movement: Vector3, delta: float) -> void:
	if movement.length_squared() < 0.0000001:
		return

	var dir := movement.normalized()
	if absf(dir.y) > 0.98:   # looking_at breaks when parallel to UP
		return

	var target := Basis.looking_at(dir, Vector3.UP) \
		* Basis(Vector3.UP, deg_to_rad(model_yaw_offset_deg))

	var t := 1.0 - exp(-turn_speed * delta)
	var q := global_basis.get_rotation_quaternion().slerp(target.get_rotation_quaternion(), t)
	global_basis = Basis(q)

func take_damage(weapon: String = "") -> void:
	if is_dead or not GameManager.run_active:
		return
	hp -= GameManager.WEAPON_DAMAGE.get(weapon, 1)
	if hp > 0:
		GameManager.play_hit_sound(weapon, global_position)
		_show_damaged_model()
		flinch()
		return

	is_dead = true
	_release_perch()
	buzz.stop()
	GameManager.play_kill_sound(weapon, global_position)
	GameManager.mosquito_killed(reward)
	queue_free()

func flinch() -> void:
	if is_dead:
		return
		
	_reset_attack_warning()
	_release_perch()
	_avoid_timer = 0.0
	state = State.FLEE
	_timer = 1.0

func _play_clip(clip: StringName) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	if anim.current_animation == clip and anim.is_playing():
		return
	anim.play(clip)

func _start_flapping(player: AnimationPlayer) -> void:
	if player == null:
		return

	# Normal flap clip: the exported name, or the first clip that isn't a charge/RESET clip
	_fly_clip = StringName(fly_clip)
	if _fly_clip == &"" or not player.has_animation(_fly_clip):
		_fly_clip = &""
		for c in player.get_animation_list():
			if c != &"RESET" and c != charge_trans_clip and c != charge_fly_clip:
				_fly_clip = c
				break

	if _fly_clip == &"":
		return

	player.get_animation(_fly_clip).loop_mode = Animation.LOOP_LINEAR
	if player.has_animation(charge_fly_clip):
		player.get_animation(charge_fly_clip).loop_mode = Animation.LOOP_LINEAR
	if player.has_animation(charge_trans_clip):
		player.get_animation(charge_trans_clip).loop_mode = Animation.LOOP_NONE

	player.speed_scale = randf_range(0.9, 1.1) * (1.3 if is_fast else 1.0)
	player.play(_fly_clip)
	player.seek(randf() * player.current_animation_length)

func _show_damaged_model() -> void:
	if _is_damaged or damaged_model == null:
		return

	_is_damaged = true
	_reset_attack_warning()   # clear the red overlay from the old meshes

	# Continue the flap from the same point, so the swap isn't visible
	var pos: float = 0.0
	var spd: float = 1.0
	if anim != null:
		pos = anim.current_animation_position
		spd = anim.speed_scale
		anim.pause()

	model.visible = false
	damaged_model.visible = true

	if _damaged_anim != null:
		_damaged_anim.speed_scale = spd
		_damaged_anim.play()
		_damaged_anim.seek(pos, true)
		anim = _damaged_anim   # the rest of the script now controls this one

	# The attack warning overlay must target the visible model's meshes
	#_warning_meshes.clear()
	#for node in damaged_model.find_children("*", "MeshInstance3D", true, false):
		#_warning_meshes.append(node as MeshInstance3D)



func _physics_process(delta: float) -> void:
	if is_dead or habitat == null or not GameManager.run_active:
		return

	_time += delta
	_timer -= delta
	_avoid_timer -= delta
	_light_timer -= delta

	# sviesa tikriname kas 0,12 sekundes
	if _light_timer <= 0.0:
		_light_timer = 0.12
		_threat = null

		for source in get_tree().get_nodes_in_group(
			"mosquito_lights"
		):
			if source.illuminates(global_position):
				_threat = source as Node3D
				break

		if is_instance_valid(_threat):
			_reset_attack_warning()
			_release_perch()

			if state != State.FLEE:
				_avoid_timer = 0.0

			state = State.FLEE
			_timer = 1.5

	if state == State.RESTING:
		buzz.stop()
		#wings.rotation.z = 0.0
		if anim != null:
			anim.pause()

		if _timer <= 0.0:
			_release_perch()
			_start_approach()

		return

	if not buzz.playing:
		buzz.play()

	if anim != null and not anim.is_playing() and not _attack_prepared:
		if anim.current_animation == _fly_clip:
			anim.play()   # continues the paused flap
		else:
			_play_clip(_fly_clip)

	#wings.rotation.z = sin(_time * 95.0 + _phase) * 0.35

	var camera: Camera3D = habitat.get_player_camera()

	if camera == null:
		return

	var target: Vector3
	var speed: float = approach_speed

	match state:
		State.FLEE:
			if _timer <= 0.0:
				_start_approach()
				return

			var origin: Vector3 = camera.global_position

			if is_instance_valid(_threat):
				origin = _threat.global_position

			var away: Vector3 = global_position - origin
			away.y = 0.0
			if away.length_squared() < 0.001:
				away = Vector3(
					sin(_phase),
					0.0,
					cos(_phase)
				)

			away = away.normalized()

			# kiekvienas uodas renkasi kiek kitoki pabegimo sona
			var side: Vector3 = Vector3.UP.cross(away)
			var side_amount: float = sin(_phase) * 0.7

			var escape_direction: Vector3 = (
				away + side * side_amount
			).normalized()

			target = global_position + escape_direction * 2.0
			speed = flee_speed

		State.LANDING:
			target = _landing_target

			if global_position.distance_to(target) < 0.04:
				state = State.RESTING
				_timer = randf_range(2.0, 5.0)
				buzz.stop()
				return

			if _timer <= 0.0:
				_release_perch()
				_start_approach()
				return

		State.APPROACH:
			var head := camera.global_position
			var distance := global_position.distance_to(head)

			var attacking: bool = (
				_time >= _next_attack
				and distance < 1.3
				and habitat.is_route_clear(global_position, head)
			)

			if attacking:
				# pirmiausia perspejame apie puolima
				if not _attack_prepared:
					_attack_prepared = true
					_attack_warning_left = attack_warning_time
					if anim != null and anim.has_animation(charge_trans_clip):
						_attack_warning_left = anim.get_animation(charge_trans_clip).length / maxf(anim.speed_scale, 0.1)
					_set_attack_warning(true)

				# trumpam sustojame ir atsisukame i zaideja
				if _attack_warning_left > 0.0:
					_attack_warning_left -= delta
					_face_direction(head - global_position, delta)
					return

				# po perspejimo puolame
				_play_clip(charge_fly_clip)
				target = head
				speed = attack_speed * (1.0 + 0.15 * (GameManager.room_number - 1))

				if (
					distance <= 0.23
					and habitat.is_route_clear(
						global_position, head
					)
				):
					if GameManager.try_bite_player():
						_reset_attack_warning()

						_next_attack = (
							_time
							+ attack_interval
							* randf_range(0.85, 1.15)
						)

						_avoid_timer = 0.0
						state = State.FLEE
						_timer = 1.0
						return
			else:
				_reset_attack_warning()

				target = head + Vector3(
					sin(_time * 0.8 + _phase) * 0.65,
					sin(_time * 1.3 + _phase) * 0.12,
					cos(_time * 0.8 + _phase) * 0.65
				)

			if _timer <= 0.0 and not attacking:
				_perch = habitat.reserve_perch(self)

				if is_instance_valid(_perch):
					state = State.LANDING
					_landing_target = (
						_perch.global_position
						+ Vector3.UP * 0.08
					)

					_timer = (
						global_position.distance_to(
							_landing_target
						)
						/ maxf(approach_speed, 0.1)
						+ 3.0
					)
				else:
					_timer = randf_range(3.0, 6.0)

	if _avoid_timer > 0.0:
		target = _avoid_target

	var before := global_position
	_move_toward(target, speed, delta)
	_face_direction(global_position - before, delta)


func _move_toward(
	target: Vector3,
	speed: float,
	delta: float
) -> void:
	var space: PhysicsDirectSpaceState3D = (
		get_world_3d().direct_space_state
	)

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _flight_shape
	query.transform = Transform3D(
		Basis.IDENTITY, global_position
	)
	query.collision_mask = 1
	query.collide_with_areas = false
	query.margin = 0.005

	# jei jau istriges pavirsiuj, bandome is jo istrukt
	var contact: Dictionary = space.get_rest_info(query)

	if not contact.is_empty():
		var escape_direction: Vector3 = contact["normal"]

		if escape_direction.length_squared() < 0.001:
			escape_direction = (
				target - global_position
			).normalized()

		for step in range(1, 9):
			var candidate: Vector3 = (
				global_position
				+ escape_direction * float(step) * 0.04
			)

			query.transform = Transform3D(
				Basis.IDENTITY, candidate
			)

			if space.intersect_shape(query, 1).is_empty():
				global_position = candidate
				_avoid_target = (
					candidate + escape_direction * 0.4
				)
				_avoid_timer = 0.8
				return

		return

	var motion: Vector3 = (
		target - global_position
	).limit_length(speed * delta)

	if motion.length_squared() < 0.000001:
		return

	var start: Vector3 = global_position
	query.motion = motion

	var fractions: PackedFloat32Array = space.cast_motion(query)
	global_position += motion * fractions[0]

	if fractions[0] < 0.99:
		# randam pav krypti ir traukiames nuo jo
		query.motion = Vector3.ZERO
		query.transform = Transform3D(
			Basis.IDENTITY,
			start + motion * fractions[1]
		)

		contact = space.get_rest_info(query)

		var normal: Vector3 = -motion.normalized()

		if not contact.is_empty():
			var surface_normal: Vector3 = contact["normal"]

			if surface_normal.length_squared() > 0.001:
				normal = surface_normal.normalized()

		_avoid_target = global_position + normal * 0.5
		_avoid_timer = 0.8


func _start_approach() -> void:
	_reset_attack_warning()
	state = State.APPROACH
	_timer = randf_range(5.0, 9.0)
	_avoid_timer = 0.0


func _release_perch() -> void:
	if habitat != null and is_instance_valid(_perch):
		habitat.release_perch(_perch, self)

	_perch = null
func _setup_attack_warning() -> void:
	_attack_material = StandardMaterial3D.new()
	_attack_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_attack_material.albedo_color = Color(1.0, 0.15, 0.05)

	#for node in $MeshInstance3D.find_children(
		#"*", "MeshInstance3D", true, false
	#):
		#_warning_meshes.append(node as MeshInstance3D)


func _set_attack_warning(active: bool) -> void:

	buzz.pitch_scale = (
		_normal_buzz_pitch * (1.12 if active else 1.0)
	)

	if active:
		_play_clip(charge_trans_clip)
	else:
		_play_clip(_fly_clip)


func _reset_attack_warning() -> void:
	if not _attack_prepared:
		return

	_attack_prepared = false
	_attack_warning_left = 0.0
	_set_attack_warning(false)

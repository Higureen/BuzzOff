extends Node3D

const MOSQUITO_SCENE: PackedScene = preload("res://scenes/mosquito.tscn")
const FLY_SCENE: PackedScene = preload("res://scenes/fly.tscn")

@export_range(1, 20) var mosquito_count: int = 5
@export_range(0.0, 1.0) var fly_chance: float = 0.02  # ~1 in 50 mosquitoes
@export var wave_delay: float = 5.0
@export var min_per_wave: int = 5
@export var max_per_wave: int = 30

var _wave_wait: float = -1.0
var _restarting: bool = false
var _perch_owners: Dictionary = {}

var _active_room: int = 1
var spawn_points: Node3D
var perch_points: Node3D

@onready var mosquitoes: Node3D = $Mosquitoes

func _ready() -> void:
	restart_round()


func restart_round() -> void:
	if _restarting:
		return

	_restarting = true
	_wave_wait = -1.0

	await get_tree().physics_frame
	await get_tree().process_frame

	_perch_owners.clear()

	for enemy in mosquitoes.get_children():
		mosquitoes.remove_child(enemy)
		enemy.queue_free()

	if not _select_room(1):
		_restarting = false
		return

	GameManager.start_round(spawn_wave(mosquito_count, 1))
	_restarting = false


func spawn_wave(count: int, wave: int) -> int:
	var points: Array[Node] = spawn_points.get_children()

	if points.is_empty():
		push_warning("Pridėk Marker3D į SpawnPoints.")
		return 0

	var spawned: int = 0
	@warning_ignore("integer_division")
	var fast_count := mini(count / 2, wave - 1)
	var offset: int = randi() % points.size()

	for index in range(count):
		var marker := points[(index + offset) % points.size()] as Node3D
		if marker == null:
			continue

		var enemy: Area3D = MOSQUITO_SCENE.instantiate()
		enemy.habitat = self
		#enemy.hp = GameManager.room_number
		enemy.hp = 2

		if index < fast_count:
			enemy.is_fast = true
			enemy.approach_speed *= 1.65
			enemy.flee_speed *= 1.25
			enemy.attack_interval *= 0.7

		enemy.position = mosquitoes.to_local(marker.global_position)
		mosquitoes.add_child(enemy)
		spawned += 1
		if randf() < fly_chance:
			_spawn_fly(marker)

	return spawned


func _process(delta: float) -> void:
	if _restarting or not GameManager.run_active:
		return

	# Sustojame ties aktyvaus kambario riba: 5 arba 10.
	if GameManager.waves_survived >= (
		_active_room * GameManager.WAVES_PER_ROOM
	):
		_wave_wait = -1.0
		return

	if GameManager.mosquitoes_left > 0:
		return

	if _wave_wait < 0.0:
		_wave_wait = wave_delay

	_wave_wait -= delta

	if _wave_wait <= 0.0:
		_wave_wait = -1.0

		var next_wave: int = GameManager.wave_number + 1
		var count := mini(
			max_per_wave,
			min_per_wave + next_wave - 1
		)
		var spawned := spawn_wave(count, next_wave)

		if spawned > 0:
			GameManager.add_wave(spawned)
		else:
			push_error(
				"Wave could not spawn. Check the room spawn points."
			)
			GameManager.run_active = false

func _exit_tree() -> void:
	GameManager.run_active = false


func _unhandled_key_input(event: InputEvent) -> void:
	if get_tree().root.use_xr:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			restart_round()


func get_player_camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func is_route_clear(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func reserve_perch(enemy: Area3D) -> Marker3D:
	var candidates: Array[Node] = perch_points.get_children()
	candidates.shuffle()

	for candidate in candidates:
		var marker := candidate as Marker3D
		if marker == null:
			continue

		var marker_id := marker.get_instance_id()
		var owner_id: int = _perch_owners.get(marker_id, 0)
		if owner_id != 0 and is_instance_valid(instance_from_id(owner_id)):
			continue

		var landing_position := marker.global_position + Vector3.UP * 0.08
		if not is_route_clear(enemy.global_position, landing_position):
			continue

		_perch_owners[marker_id] = enemy.get_instance_id()
		return marker

	return null


func release_perch(marker: Marker3D, enemy: Area3D) -> void:
	if not is_instance_valid(marker):
		return

	var marker_id := marker.get_instance_id()
	if _perch_owners.get(marker_id, 0) == enemy.get_instance_id():
		_perch_owners.erase(marker_id)


func _spawn_fly(marker: Node3D) -> void:
	# Only one fly at a time
	if not get_tree().get_nodes_in_group("fly").is_empty():
		return

	var fly: Area3D = FLY_SCENE.instantiate()
	fly.habitat = self
	fly.position = mosquitoes.to_local(marker.global_position)
	mosquitoes.add_child(fly)

func _select_room(number: int) -> bool:
	var spawn_name := (
		"SpawnPoints"
		if number == 1
		else "Room%dSpawnPoints" % number
	)

	var perch_name := (
		"PerchPoints"
		if number == 1
		else "Room%dPerchPoints" % number
	)

	var next_spawn := get_node_or_null(spawn_name) as Node3D
	var next_perch := get_node_or_null(perch_name) as Node3D
	print("Sistema: ", get_path())
	print("Ieškau: ", spawn_name, " ir ", perch_name)

	for child in get_children():
		print("Vaikas: [", child.name, "]")
	if next_spawn == null or next_perch == null:
		push_error(
			"Missing room nodes: %s, %s"
			% [spawn_name, perch_name]
		)
		return false

	var markers := next_spawn.get_children().filter(
		func(node): return node is Marker3D
	)

	if markers.is_empty():
		push_error("Add Marker3D children to " + spawn_name)
		return false

	spawn_points = next_spawn
	perch_points = next_perch
	_active_room = number
	GameManager.room_number = number
	_perch_owners.clear()
	return true


func try_enter_room(number: int) -> void:
	if _restarting or not GameManager.run_active:
		return

	# Galima pradeti tik sekanti kambari
	if number != _active_room + 1:
		return

	if number > GameManager.TOTAL_ROOMS:
		return

	if GameManager.mosquitoes_left != 0:
		return

	# Ankstesnio kambario penkios bangos turi buti uzbaigtos.
	if GameManager.waves_survived != (
		_active_room * GameManager.WAVES_PER_ROOM
	):
		return

	if not _select_room(number):
		return

	# Pasaliname senajame kambaryje likusia bonusine muse
	for enemy in mosquitoes.get_children():
		enemy.queue_free()

	_wave_wait = wave_delay
	GameManager.game_data_changed.emit()

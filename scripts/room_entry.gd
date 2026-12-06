extends Area3D

@export_range(2, 3) var room_number: int = 2
@export var mosquito_system: Node

@onready var zone: CollisionShape3D = $CollisionShape3D


func _ready() -> void:
	# Tikriname kameros vieta, todel nereikia
	# PlayerBody grupiu ar specialiu collision sluoksniu 
	collision_layer = 0
	collision_mask = 0
	monitoring = false

	if mosquito_system == null or not zone.shape is BoxShape3D:
		push_error(
			"RoomEntry needs Mosquito System and a BoxShape3D."
		)
		set_physics_process(false)


func _physics_process(_delta: float) -> void:
	if not GameManager.run_active:
		return

	var camera: Camera3D = get_viewport().get_camera_3d()

	if camera == null:
		return

	var point: Vector3 = zone.to_local(camera.global_position)
	var half_size: Vector3 = (
		(zone.shape as BoxShape3D).size * 0.5
	)

	if (
		absf(point.x) <= half_size.x
		and absf(point.y) <= half_size.y
		and absf(point.z) <= half_size.z
	):
		mosquito_system.try_enter_room(room_number)

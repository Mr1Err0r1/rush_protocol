extends RigidBody3D
class_name Bullet

@export var life_time: float = 4.0
@export var speed: float = 40.0
@export var damage: int = 1

var shooter_id: int = -1
var _contact_handled := false

func _ready() -> void:
	# Selbstzerstörung nach life_time Sekunden
	get_tree().create_timer(life_time).timeout.connect(queue_free)

func set_velocity(dir: Vector3, initial_speed: float=-1.0) -> void:
	if initial_speed > 0.0:
		linear_velocity = dir.normalized() * initial_speed
	else:
		linear_velocity = dir.normalized() * speed

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	# Emit hit metadata only for player contacts; world collisions just consume the bullet.
	for i in range(state.get_contact_count()):
		var collider := state.get_contact_collider_object(i)
		if collider:
			_handle_contact(collider)
			return


func _handle_contact(collider: Object) -> void:
	if _contact_handled:
		return
	_contact_handled = true
	if collider is PlayerController:
		var target_id := (collider as Node).get_multiplayer_authority()
		if target_id != shooter_id:
			EventBus.player_hit.emit(target_id, damage, false, shooter_id)
	queue_free()

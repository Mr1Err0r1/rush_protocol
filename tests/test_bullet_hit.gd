extends Node
## Projectile collisions report one player_hit event but do not define damage rules.

var _checks := 0
var _fails: Array[String] = []


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_fails.append(message)


func _ready() -> void:
	var hits: Array = []
	var hit_callback := func(target_id: int, amount: int, headshot: bool, shooter_id: int) -> void:
		hits.append([target_id, amount, headshot, shooter_id])
	EventBus.player_hit.connect(hit_callback)

	var bullet := Bullet.new()
	bullet.shooter_id = 1
	bullet.damage = 2
	add_child(bullet)
	var target := PlayerController.new()
	target.set_multiplayer_authority(7)
	bullet._handle_contact(target)
	bullet._handle_contact(target)
	check(hits.size() == 1, "player collision reports only one hit even with duplicate contacts")
	check(hits.size() == 1 and hits[0] == [7, 2, false, 1], "event contains target, damage metadata, headshot flag, and shooter")

	var wall_bullet := Bullet.new()
	wall_bullet.shooter_id = 1
	add_child(wall_bullet)
	wall_bullet._handle_contact(Node3D.new())
	check(hits.size() == 1, "world collision consumes bullet without player_hit")

	var self_bullet := Bullet.new()
	self_bullet.shooter_id = 1
	add_child(self_bullet)
	var shooter := PlayerController.new()
	shooter.set_multiplayer_authority(1)
	self_bullet._handle_contact(shooter)
	check(hits.size() == 1, "self collision is ignored as a player hit")

	EventBus.player_hit.disconnect(hit_callback)
	if _fails.is_empty():
		print("PASS %d checks" % _checks)
		get_tree().quit(0)
	else:
		for failure in _fails:
			push_error("FAIL: " + failure)
		print("FAIL %d of %d checks" % [_fails.size(), _checks])
		get_tree().quit(1)

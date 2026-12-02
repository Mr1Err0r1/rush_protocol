extends Node
## Regression: Solo must not wait for the AI to choose a character/loadout.

var _checks := 0
var _fails: Array[String] = []


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails.append(msg)


func _ready() -> void:
	var mc := MatchController.new()
	var rc := RiskController.new()
	rc.name = "RiskController"
	var ec := EntryPhaseController.new()
	ec.name = "EntryPhaseController"
	mc.add_child(rc)
	mc.add_child(ec)
	add_child(mc)

	var players: Array[Dictionary] = [
		{"player_id": 1, "player_name": "Player", "is_ai": false},
		{"player_id": 2, "player_name": "AI", "is_ai": true, "ai_difficulty": 1},
	]
	mc.initialize(players, {"ai_character_class_id": "mafia_capo"})
	var ai_state := mc.get_state(2) as PlayerState
	check(ai_state != null and ai_state.char_class_id == &"mafia_capo", "AI gets its configured default role immediately")
	check(mc.current_phase == MatchController.Phase.CHARACTER_SELECT, "human can still make their character selection")
	check(mc.select_character(1, &"citizen", "m"), "human character selection succeeds")
	var no_items: Array[StringName] = []
	check(mc.confirm_loadout(1, no_items), "human loadout confirmation succeeds")
	check(mc.get_state(1).loadout_confirmed, "empty human loadout is still explicitly confirmed")
	check(mc.current_phase == MatchController.Phase.ENTRY_CHECK, "both loadouts advance the match to entry checks")
	check(not ai_state.smuggled_items.is_empty(), "AI loadout is generated when entry checks begin")
	mc.confirm_entry_check(1)
	check(mc.current_phase == MatchController.Phase.CASINO_FLOOR, "human entry confirmation starts the casino round")

	mc.queue_free()
	if _fails.is_empty():
		print("PASS %d checks" % _checks)
		get_tree().quit(0)
	else:
		for failure in _fails:
			print("FAIL: ", failure)
		print("FAIL %d von %d checks" % [_fails.size(), _checks])
		get_tree().quit(1)

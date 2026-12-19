extends SceneTree

func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	var manager := root.get_node("GameManager")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	manager.game_mode = manager.GameMode.SOLO
	manager.app_state = manager.AppState.MATCH
	escape.pressed = false
	manager._input(escape)
	assert(manager.app_state == manager.AppState.MATCH, "ESC release must not change match state")
	escape.pressed = true

	manager.app_state = manager.AppState.MATCH
	manager._input(escape)
	assert(manager.app_state == manager.AppState.PAUSED, "ESC must pause an active match")
	assert(paused, "Pausing a match must pause the local SceneTree")

	escape.echo = true
	manager._input(escape)
	assert(manager.app_state == manager.AppState.PAUSED, "Key repeat must not toggle the pause state")
	escape.echo = false
	manager.toggle_pause()
	assert(manager.app_state == manager.AppState.MATCH, "Resume must restore the previous match state")
	assert(not paused, "Resume must unpause the local SceneTree")

	manager.game_mode = manager.GameMode.ONLINE_MULTIPLAYER
	manager.app_state = manager.AppState.MATCH
	manager._input(escape)
	assert(manager.app_state == manager.AppState.PAUSED, "ESC must open a local pause menu in an online match")
	assert(manager.is_online(), "Opening the local pause menu must not change online game mode")
	assert(paused, "Online pause must pause this client's SceneTree")
	manager.toggle_pause()
	assert(manager.app_state == manager.AppState.MATCH and not paused, "Online resume must restore local match state")
	manager.game_mode = manager.GameMode.SOLO

	manager.app_state = manager.AppState.GAME_OVER
	manager._input(escape)
	assert(manager.app_state == manager.AppState.PAUSED, "ESC must open the menu after game over")
	manager.toggle_pause()
	assert(manager.app_state == manager.AppState.GAME_OVER, "Resume must restore the game-over state")
	assert(not paused, "Game-over resume must unpause the SceneTree")

	manager.app_state = manager.AppState.LOBBY
	manager._input(escape)
	assert(manager.app_state == manager.AppState.MENU, "ESC from the lobby must return to the main menu")
	assert(not paused, "Lobby navigation must leave the SceneTree unpaused")
	manager.app_state = manager.AppState.MENU
	print("PASS pause-transition tests")
	quit(0)

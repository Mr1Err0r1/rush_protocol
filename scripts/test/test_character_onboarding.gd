extends Node

func _ready() -> void:
	_run_tests.call_deferred()


func _run_tests() -> void:
	var packed_scene: PackedScene = load("res://scenes/world/match_world.tscn")
	var match_scene: Node = packed_scene.instantiate()
	add_child(match_scene)
	await get_tree().process_frame
	var selector: CharacterSelectUI = match_scene.get_node("CharacterSelectLayer/CharacterSelectUI") as CharacterSelectUI
	_check(selector._selection_step == 0, "The onboarding flow must begin with faction selection")
	_check(selector.class_list.item_count >= 5, "At least five factions must be selectable")
	_check(selector._available_classes.size() >= 5, "At least five playable roles must be available")
	selector.class_list.select(0)
	selector._on_class_selected(0)
	selector._on_confirm_pressed()
	_check(selector._selection_step == 1, "Confirming a faction must advance to role selection")
	_check(selector.class_list.item_count >= 1, "A selected faction must expose its playable roles")
	_check(selector._selected_class_id != &"", "The first role must be selected for preview")
	_check(selector._gender_buttons.has("nb"), "The gender selector must include a non-binary option")
	var faction_labels := {"en": "Intelligence", "de": "Geheimdienst", "ru": "Спецслужбы"}
	var previous_locale := LocaleManager.current_locale
	var selected_role: StringName = selector._selected_class_id
	selector._selected_items[0] = &"coin"
	for locale in ["en", "de", "ru"]:
		LocaleManager.current_locale = locale
		LocaleManager.locale_changed.emit(locale)
		_check(LocaleManager.translate("character.step_faction") != "character.step_faction",
			"Faction step label must be translated for " + locale)
		_check(LocaleManager.translate("character.gender_nb") != "character.gender_nb",
			"Non-binary label must be translated for " + locale)
		_check(LocaleManager.translate("character.faction_government") == faction_labels[locale],
			"Government/intelligence faction label must be localized for " + locale)
		_check(selector._step_label.text == LocaleManager.translate("character.step_role"),
			"Visible step label must refresh for " + locale)
		_check(selector.confirm_btn.text == LocaleManager.translate("character.confirm_start"),
			"Visible confirmation button must refresh for " + locale)
		_check(selector.gender_m_btn.text == LocaleManager.translate("character.gender_m"),
			"Visible gender label must refresh for " + locale)
		_check(selector.class_lore_lbl.text.begins_with(LocaleManager.translate("character.faction_label")),
			"Selected-character faction prefix must refresh for " + locale)
		_check(selector._selected_class_id == selected_role and selector._selected_items[0] == &"coin",
			"Changing locale must preserve role and selected loadout")
		_check((selector.loadout_container.get_child(0) as Button).text == LocaleManager.translate("item.coin"),
			"Selected loadout item name must update for " + locale)
	LocaleManager.current_locale = previous_locale
	LocaleManager.locale_changed.emit(previous_locale)
	print("PASS faction-first onboarding tests")
	get_tree().quit(0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		get_tree().quit(1)

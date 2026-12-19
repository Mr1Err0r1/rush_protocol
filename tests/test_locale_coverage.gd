extends Node
## Keeps the custom translation table complete across every supported locale.

var _checks := 0
var _fails: Array[String] = []


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_fails.append(message)


func _ready() -> void:
	var table: Dictionary = LocaleManager._T
	for key_variant in table.keys():
		var key := str(key_variant)
		var entry: Dictionary = table[key_variant]
		var reference_signature: Array[String] = []
		var has_reference := false
		for locale in LocaleManager.SUPPORTED_LOCALES:
			check(entry.has(locale), "%s must define locale %s" % [key, locale])
			if not entry.has(locale):
				continue
			var text: String = str(entry[locale])
			check(not text.is_empty(), "%s/%s translation must not be empty" % [key, locale])
			var signature := _placeholder_signature(text)
			if not has_reference:
				reference_signature = signature
				has_reference = true
			else:
				check(signature == reference_signature,
					"%s/%s format placeholders %s differ from %s" % [key, locale, str(signature), str(reference_signature)])

	var previous_locale := LocaleManager.current_locale
	for locale in LocaleManager.SUPPORTED_LOCALES:
		LocaleManager.current_locale = locale
		check(LocaleManager.translate("pause.title") == str(table["pause.title"][locale]),
			"pause.title must resolve in %s" % locale)
		check(LocaleManager.translate("hud.round", [3]).contains("3"),
			"hud.round placeholder must format in %s" % locale)
	LocaleManager.current_locale = previous_locale

	var pause_menu := load("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	get_tree().root.call_deferred("add_child", pause_menu)
	await get_tree().process_frame
	for locale in LocaleManager.SUPPORTED_LOCALES:
		LocaleManager.current_locale = locale
		LocaleManager.locale_changed.emit(locale)
		check(pause_menu._title_label.text == str(table["pause.title"][locale]),
			"pause menu title updates immediately in %s" % locale)
		check(pause_menu._resume_button.text == str(table["pause.resume"][locale]),
			"pause menu resume label updates immediately in %s" % locale)
	LocaleManager.current_locale = previous_locale
	LocaleManager.locale_changed.emit(previous_locale)
	pause_menu.queue_free()
	_finish()


func _placeholder_signature(text: String) -> Array[String]:
	var signature: Array[String] = []
	var index := 0
	while index < text.length() - 1:
		if text.substr(index, 1) == "%":
			var token := text.substr(index + 1, 1)
			if token in ["s", "d"]:
				signature.append(token)
				index += 2
				continue
		index += 1
	return signature


func _finish() -> void:
	if _fails.is_empty():
		print("PASS %d checks" % _checks)
		get_tree().quit(0)
		return
	for message in _fails:
		print("FAIL: ", message)
	print("FAIL %d of %d checks" % [_fails.size(), _checks])
	get_tree().quit(1)

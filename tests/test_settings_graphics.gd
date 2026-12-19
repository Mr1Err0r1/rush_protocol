extends Node
## Verifies the graphics settings exposed by the real settings panel.

var _checks := 0
var _fails: Array[String] = []


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_fails.append(message)


func _ready() -> void:
	var previous_locale := LocaleManager.current_locale
	var previous_viewport := {
		"msaa": int(get_viewport().msaa_3d),
		"screen_aa": int(get_viewport().screen_space_aa),
		"scaling_mode": int(get_viewport().scaling_3d_mode),
		"render_scale": float(get_viewport().scaling_3d_scale),
	}

	var menu_scene: PackedScene = load("res://scenes/world/main_menu.tscn")
	var main_menu: Control = menu_scene.instantiate()
	get_tree().root.add_child.call_deferred(main_menu)
	await get_tree().process_frame
	await get_tree().process_frame
	var settings := main_menu.get_node_or_null("SettingsUI") as SettingsUI
	check(settings != null, "main menu must contain the SettingsUI")
	if settings == null:
		main_menu.queue_free()
		await get_tree().process_frame
		_finish()
		return

	check(settings.msaa_opt.item_count == 4, "MSAA options must include disabled, 2x, 4x, and 8x")
	check(settings.screen_aa_opt.item_count == 3, "screen AA options must include disabled, FXAA, and SMAA")
	check(settings.scaling_mode_opt.item_count == 4, "spatial scaling must include Nearest, Bilinear, FSR, and FSR 2.2")
	check(settings.msaa_opt.get_item_id(2) == Viewport.MSAA_4X, "4x MSAA choice must map to Godot's 4x enum")
	check(settings.screen_aa_opt.get_item_id(2) == Viewport.SCREEN_SPACE_AA_SMAA, "SMAA choice must map to Godot's SMAA enum")
	check(settings.scaling_mode_opt.get_item_id(0) == Viewport.SCALING_3D_MODE_NEAREST, "Nearest choice must map to Godot's Nearest enum")
	check(settings.scaling_mode_opt.get_item_id(3) == Viewport.SCALING_3D_MODE_FSR2, "FSR 2.2 choice must map to Godot's FSR2 enum")
	check(settings.render_scale_slider.min_value == 0.1 and settings.render_scale_slider.max_value == 2.0,
		"render-scale control must stay within its configured supported range")

	for locale in LocaleManager.SUPPORTED_LOCALES:
		LocaleManager.current_locale = locale
		LocaleManager.locale_changed.emit(locale)
		check(settings.msaa_opt.get_item_text(0) == LocaleManager.translate("settings.graphics.off"),
			"disabled MSAA label must update in %s" % locale)
		check(settings.scaling_mode_opt.get_item_text(3) == LocaleManager.translate("settings.graphics.fsr2"),
			"FSR 2.2 label must update in %s" % locale)

	settings._select_option_id(settings.msaa_opt, Viewport.MSAA_4X)
	settings._select_option_id(settings.screen_aa_opt, Viewport.SCREEN_SPACE_AA_SMAA)
	settings._select_option_id(settings.scaling_mode_opt, Viewport.SCALING_3D_MODE_FSR2)
	settings.render_scale_slider.value = 0.75
	var graphics_snapshot := settings._snapshot_settings()
	settings._select_option_id(settings.msaa_opt, Viewport.MSAA_DISABLED)
	settings._select_option_id(settings.screen_aa_opt, Viewport.SCREEN_SPACE_AA_DISABLED)
	settings._select_option_id(settings.scaling_mode_opt, Viewport.SCALING_3D_MODE_BILINEAR)
	settings.render_scale_slider.value = 1.0
	settings._apply_snapshot(graphics_snapshot)
	check(settings.msaa_opt.get_selected_id() == Viewport.MSAA_4X, "snapshot restore must preserve MSAA selection")
	check(settings.screen_aa_opt.get_selected_id() == Viewport.SCREEN_SPACE_AA_SMAA, "snapshot restore must preserve screen AA selection")
	check(settings.scaling_mode_opt.get_selected_id() == Viewport.SCALING_3D_MODE_FSR2, "snapshot restore must preserve scaling mode")
	check(is_equal_approx(settings.render_scale_slider.value, 0.75), "snapshot restore must preserve render scale")

	settings._apply_graphics_settings()
	check(int(get_viewport().msaa_3d) == Viewport.MSAA_4X, "apply must set viewport MSAA")
	check(int(get_viewport().screen_space_aa) == Viewport.SCREEN_SPACE_AA_SMAA, "apply must set viewport screen AA")
	check(int(get_viewport().scaling_3d_mode) == Viewport.SCALING_3D_MODE_FSR2, "apply must set viewport upscaling mode")
	check(is_equal_approx(get_viewport().scaling_3d_scale, 0.75), "apply must set viewport render scale")

	LocaleManager.current_locale = previous_locale
	LocaleManager.locale_changed.emit(previous_locale)
	get_viewport().msaa_3d = previous_viewport["msaa"]
	get_viewport().screen_space_aa = previous_viewport["screen_aa"]
	get_viewport().scaling_3d_mode = previous_viewport["scaling_mode"]
	get_viewport().scaling_3d_scale = previous_viewport["render_scale"]
	main_menu.queue_free()
	await get_tree().process_frame
	_finish()


func _finish() -> void:
	if _fails.is_empty():
		print("PASS %d checks" % _checks)
		get_tree().quit(0)
		return
	for message in _fails:
		print("FAIL: ", message)
	print("FAIL %d of %d checks" % [_fails.size(), _checks])
	get_tree().quit(1)

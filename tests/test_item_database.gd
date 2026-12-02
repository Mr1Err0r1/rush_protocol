extends Node
## Regression coverage for ItemDatabase resource paths in editor and exported PCK layouts.

var _checks := 0
var _fails: Array[String] = []


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_fails.append(message)


func _ready() -> void:
	var base_path := "res://resources/items"
	var editor_path := ItemDatabase._canonical_item_resource_path(base_path, "coin.tres")
	var exported_path := ItemDatabase._canonical_item_resource_path(base_path, "coin.tres.remap")
	check(editor_path == "res://resources/items/coin.tres", "editor .tres path stays canonical")
	check(exported_path == editor_path, "exported .tres.remap resolves to its canonical resource path")
	check(ItemDatabase._canonical_item_resource_path(base_path, "coin.gd.remap") == "", "non-item remaps are rejected")
	check(ResourceLoader.exists(exported_path), "canonical resource path exists through Godot remapping")

	var coin: Resource = load(exported_path)
	check(coin != null and coin.get("item_id") == &"coin", "canonical path loads the coin resource")
	check(ItemDatabase.get_all_ids().size() >= 16, "autoload discovers the current item catalog")
	for item_id: StringName in [&"coin", &"revolver", &"ai_lens", &"handcuffs"]:
		check(ItemDatabase.has_item(item_id), "autoload includes %s" % item_id)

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

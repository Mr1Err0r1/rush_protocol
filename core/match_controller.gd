extends Node
class_name MatchController
## MatchController — Null Protocol
## Orchestriert eine komplette Partie:
##   ENTRY (Einlass) → CASINO_FLOOR (Runden) → VAULT / BOSS → GAME_OVER
## Alle Entscheidungen laufen hier durch. UI und Netzwerk reagieren NUR
## auf EventBus-Signale die dieser Controller aussendet.

enum Phase {
	CHARACTER_SELECT,
	SMUGGLE_LOADOUT,
	ENTRY_CHECK,
	CASINO_FLOOR,
	VAULT_RUN,
	BOSS_ENCOUNTER,
	GAME_OVER,
}

enum TurnPhase { ITEM, ACTION, RESOLVE }

# ── Konfiguration ─────────────────────────────────────────────────────────────
var match_config: Dictionary = {}

# ── Zustände ──────────────────────────────────────────────────────────────────
var current_phase:      Phase     = Phase.CHARACTER_SELECT
var current_turn_phase: TurnPhase = TurnPhase.ITEM

var _states:      Dictionary = {}   # player_id → PlayerState
var _turn_order:  Array[int]  = []
var _turn_index:  int         = 0
var _round_index: int         = 0
var _actions_this_turn: int   = 0
var _boss_health:        int   = 8

# ── Item-Wahl pro Runde (item_mode "draft") ───────────────────────────────────
var _draft_active: bool = false
var _draft_offers: Dictionary = {}   # player_id → Array[StringName]
var _draft_picks: Dictionary = {}    # player_id → verbleibende Auswahl
var _draft_rng: RandomNumberGenerator = null

# ── Sub-Controller ────────────────────────────────────────────────────────────
@onready var risk_controller:  RiskController       = $RiskController
@onready var entry_controller: EntryPhaseController = $EntryPhaseController
#@onready var rpc_relay:        Node                 = $RpcRelay   # NetworkRpcRelay
@onready var rpc_relay = get_node_or_null("RpcRelay")

# ── Roulette-Modus (risk_mode "shells") ───────────────────────────────────────
## null = klassischer Chips-Pool. Siehe core/roulette/ und start_roulette().
var roulette: RouletteTable = null
const ZONE_LEVELS := {"lobby": 1, "vip_lounge": 2, "backroom": 3, "vault_corridor": 4, "boss_office": 5}

# ── Charakter-Klassen-Cache ───────────────────────────────────────────────────
var _char_classes: Dictionary = {}   # StringName → CharacterClass


func _ready() -> void:
	GameManager.register_match(self)
	_load_character_classes()
	entry_controller.entry_phase_complete.connect(_on_entry_phase_complete)


# ── Initialisierung ───────────────────────────────────────────────────────────

func initialize(configs: Array[Dictionary], cfg: Dictionary) -> void:
	match_config = cfg
	_states.clear()
	_turn_order.clear()
	current_phase = Phase.CHARACTER_SELECT

	for c in configs:
		var state := PlayerState.new()
		state.player_id    = c["player_id"]
		state.player_name  = c["player_name"]
		state.is_ai        = c.get("is_ai", false)
		state.ai_difficulty = c.get("ai_difficulty", 1)
		state.health       = c.get("vitality", 3)
		state.max_health   = c.get("max_vitality", 3)
		state.influence    = 2
		state.chips        = 50
		_states[state.player_id] = state
		_turn_order.append(state.player_id)
		EventBus.player_registered.emit(state.player_id, state.to_dict())
		if state.is_ai:
			_select_ai_character(state, c, cfg)
			_ai_auto_loadout(state)

	risk_controller.setup_from_config(match_config)
	EventBus.phase_changed.emit("CHARACTER_SELECT")


func _select_ai_character(state: PlayerState, player_config: Dictionary, cfg: Dictionary) -> void:
	var requested_id := StringName(player_config.get(
		"character_class_id", cfg.get("ai_character_class_id", "mafia_capo")
	))
	if not _char_classes.has(requested_id):
		var available_ids: Array[StringName] = []
		for class_id in _char_classes.keys():
			available_ids.append(StringName(class_id))
		available_ids.sort()
		if available_ids.is_empty():
			push_warning("Solo AI could not select a character: no character classes are available.")
			return
		requested_id = available_ids[0]
	if not select_character(state.player_id, requested_id, "m"):
		push_warning("Solo AI could not select character class '%s'." % requested_id)


# ── Charakter-Auswahl ─────────────────────────────────────────────────────────

func select_character(player_id: int, class_id: StringName, gender: String) -> bool:
	var state := get_state(player_id)
	if state == null or current_phase != Phase.CHARACTER_SELECT:
		return false

	var char_class := get_character_class(class_id)
	if char_class == null:
		return false

	state.char_class_id = class_id
	state.gender        = gender

	# Startwerte der Klasse anwenden
	state.health         = char_class.start_health
	state.max_health     = char_class.start_health
	state.suspicion      = char_class.start_suspicion
	state.heat           = char_class.start_heat
	state.influence      = char_class.start_influence
	state.chips          = char_class.start_chips

	EventBus.character_selected.emit(player_id, class_id)
	return true


## Bestätigt das Loadout — Items werden fürs Schmuggeln ausgewählt.
func confirm_loadout(player_id: int, item_ids: Array[StringName]) -> bool:
	var state := get_state(player_id)
	if state == null:
		return false

	var char_class := get_character_class(state.char_class_id)
	var max_slots  := char_class.smuggle_slots if char_class else 2

	# Garantierte Items hinzufügen
	var all_items: Array[StringName] = []
	if char_class:
		for gid in char_class.guaranteed_items:
			all_items.append(gid)

	# Gewählte Items (bis max_slots)
	var count := 0
	for iid in item_ids:
		if count >= max_slots:
			break
		var item_def := ItemDatabase.get_item(iid) as ItemDefinition
		if item_def == null:
			continue
		if char_class != null and not char_class.allowed_item_categories.is_empty():
			if not char_class.allowed_item_categories.has(item_def.category):
				continue
		all_items.append(iid)
		count += 1

	state.smuggled_items = all_items
	state.loadout_confirmed = true
	for iid in all_items:
		state.add_item(iid)

	EventBus.loadout_confirmed.emit(player_id, all_items)
	_check_all_loadouts_confirmed()
	return true


func _check_all_loadouts_confirmed() -> void:
	# Wenn alle Spieler ihr Loadout bestätigt haben → Entry-Phase
	for state in _states.values():
		if state.char_class_id == &"":
			return   # Noch nicht alle ausgewählt
		if not state.loadout_confirmed:
			return
	_start_entry_phase()


# ── Einlass-Phase ─────────────────────────────────────────────────────────────

func _start_entry_phase() -> void:
	current_phase = Phase.ENTRY_CHECK
	EventBus.phase_changed.emit("ENTRY_CHECK")

	var ids: Array[int] = []
	for pid in _states.keys():
		ids.append(pid)
	entry_controller.start_entry_checks(ids)

	# KI-Spieler direkt durchführen
	for state in _states.values():
		if state.is_ai:
			_ai_auto_loadout(state)
			entry_controller.run_check(state.player_id, self)

	# Menschliche Spieler: Entry-Check auf Anfrage (UI triggert confirm_entry_check)


func confirm_entry_check(player_id: int) -> Dictionary:
	if current_phase != Phase.ENTRY_CHECK:
		return {}
	return entry_controller.run_check(player_id, self)


func _on_entry_phase_complete() -> void:
	# Rauswürfe verarbeiten
	for state in _states.values():
		if state.is_eliminated:
			EventBus.player_eliminated.emit(state.player_id, -1, state.elimination_cause)

	current_phase = Phase.CASINO_FLOOR
	EventBus.phase_changed.emit("CASINO_FLOOR")
	if match_config.get("risk_mode", "pool") == "shells":
		start_roulette()
	_start_round()


# ── Runden-Ablauf ─────────────────────────────────────────────────────────────

func _start_round() -> void:
	_round_index   += 1
	_turn_index     = 0
	_actions_this_turn = 0

	# Items verteilen: zufällig (klassisch) oder per Auswahl (item_mode "draft")
	if match_config.get("item_mode", "random") == "draft":
		_begin_item_draft()
		return
	_distribute_round_items()

	EventBus.round_started.emit(_round_index, get_active_player_id())
	_start_turn()


func _start_turn() -> void:
	_actions_this_turn = 0
	current_turn_phase = TurnPhase.ITEM
	var active_id := get_active_player_id()

	# Roulette: Handschellen → dieser Zug entfällt
	if roulette != null and roulette.consume_cuff(active_id):
		EventBus.ui_toast.emit(LocaleManager.translate("roulette.cuffed_turn"), "warn", 2.0)
		_end_turn()
		return

	EventBus.turn_phase_changed.emit("ITEM")
	EventBus.audio_play_sfx.emit("turn_start")

	# KI-Zug sofort ausführen
	var state := get_state(active_id)
	if state != null and state.is_ai:
		_run_ai_turn(active_id)


func advance_turn_phase() -> void:
	if _draft_active:
		return
	match current_turn_phase:
		TurnPhase.ITEM:
			current_turn_phase = TurnPhase.ACTION
			EventBus.turn_phase_changed.emit("ACTION")
		TurnPhase.ACTION:
			current_turn_phase = TurnPhase.RESOLVE
			EventBus.turn_phase_changed.emit("RESOLVE")
			_end_turn()


func _end_turn() -> void:
	var pid := get_active_player_id()
	var state := get_state(pid)
	if state != null:
		# Status-Ticks
		var expired := state.tick_statuses()
		for sid in expired:
			EventBus.player_status_removed.emit(pid, sid)

		# Gift-Schaden
		if state.has_status(&"poisoned"):
			state.modify_resource("health", -1)
			EventBus.player_health_changed.emit(pid, state.health + 1, state.health)
			if state.is_eliminated:
				EventBus.player_eliminated.emit(pid, -1, "poisoned")

		state.stat_rounds_survived += 1

	EventBus.turn_ended.emit(pid, "action")
	_check_win_conditions()

	if current_phase == Phase.CASINO_FLOOR:
		_advance_to_next_player()


func _advance_to_next_player() -> void:
	var attempts := 0
	while attempts < _turn_order.size():
		_turn_index = (_turn_index + 1) % _turn_order.size()
		var candidate_state := get_state(_turn_order[_turn_index])
		if candidate_state != null and not candidate_state.is_eliminated:
			break
		attempts += 1

	if _turn_index == 0:
		_start_round()
	else:
		_start_turn()


# ── Aktionen ──────────────────────────────────────────────────────────────────

func request_use_item(user_id: int, item_id: StringName, target_id: int) -> Dictionary:
	if not _is_authority():
		return {}
	if _draft_active:
		return {"success": false, "reason": "draft_active"}
	if get_active_player_id() != user_id:
		EventBus.item_use_failed.emit(user_id, item_id, "not_your_turn")
		return {"success": false, "reason": "not_your_turn"}
	if current_turn_phase != TurnPhase.ITEM:
		EventBus.item_use_failed.emit(user_id, item_id, "wrong_phase")
		return {"success": false, "reason": "wrong_phase"}

	var user_state   := get_state(user_id)
	var target_state := get_state(target_id) if target_id != user_id else user_state
	var idef         := ItemDatabase.get_item(item_id) as ItemDefinition

	if idef == null:
		EventBus.item_use_failed.emit(user_id, item_id, "unknown_item")
		return {"success": false, "reason": "unknown_item"}
	if not user_state.has_item(item_id):
		EventBus.item_use_failed.emit(user_id, item_id, "not_in_inventory")
		return {"success": false, "reason": "not_in_inventory"}

	var can := idef.can_use(user_state, target_state, self)
	if not can["allowed"]:
		EventBus.item_use_failed.emit(user_id, item_id, can["reason"])
		return {"success": false, "reason": can["reason"]}

	# Suspicion-Kosten
	if idef.suspicion_on_use > 0:
		user_state.modify_resource("suspicion", idef.suspicion_on_use)

	var health_before := target_state.health
	var result := idef.execute_effect(user_state, target_state, self)
	user_state.record_item_use(item_id)

	if result.get("success", false):
		if not result.get("passive", false):
			user_state.remove_item(item_id)

	# Item-Effekt kann das Ziel verletzt/eliminiert haben (z.B. Revolver) — HUD informieren
	if target_state.health != health_before:
		EventBus.player_health_changed.emit(target_id, health_before, target_state.health)
		if target_state.is_eliminated:
			EventBus.player_eliminated.emit(target_id, user_id, target_state.elimination_cause)

	# Private Infos (ai_lens etc.) NUR an user_id schicken
	if result.get("is_private", false):
		EventBus.item_used.emit(user_id, item_id, target_id, result)
		# rpc_relay sendet nur an user_id
	else:
		EventBus.item_used.emit(user_id, item_id, target_id, result)

	# Lärm-Reaktion für Revolver
	if result.has("noise_zone") and result.has("noise_suspicion"):
		_apply_zone_noise(result["noise_zone"], result["noise_suspicion"], user_id)

	_check_win_conditions()

	# Hat sich der Benutzer durch den Einsatz selbst aus dem Spiel genommen (z. B. Misstrauen am
	# Maximum → Rauswurf), darf der Zug nicht bei ihm hängen bleiben.
	if user_state.is_eliminated and current_phase == Phase.CASINO_FLOOR \
			and get_active_player_id() == user_id:
		if not (target_id == user_id and user_state.health != health_before):   # sonst oben schon gemeldet
			EventBus.player_eliminated.emit(user_id, -1, user_state.elimination_cause)
		_end_turn()
	return result


func request_risk_action(actor_id: int, target_id: int) -> Dictionary:
	if not _is_authority():
		return {}
	if _draft_active:
		return {"success": false, "reason": "draft_active"}
	if get_active_player_id() != actor_id:
		return {"success": false, "reason": "not_your_turn"}
	if current_turn_phase != TurnPhase.ACTION:
		return {"success": false, "reason": "wrong_phase"}

	var actor_state  := get_state(actor_id)
	var target_state := get_state(target_id)
	if actor_state == null or target_state == null:
		return {"success": false, "reason": "invalid_state"}

	if roulette != null:
		return _request_roulette_shot(actor_id, target_id)

	var outcome := risk_controller.draw()
	if outcome == null:
		return {"success": false, "reason": "pool_empty"}

	# Outcome anwenden
	var actual_delta := target_state.modify_resource(outcome.resource, outcome.delta)
	EventBus.risk_triggered.emit(actor_id, target_id, outcome.outcome_id, actual_delta)
	EventBus.audio_play_sfx.emit("risk_win" if outcome.delta > 0 else "risk_lose")

	# Weste zerstören wenn Treffer
	if outcome.delta < -1 and target_state.has_status(&"protected"):
		target_state.remove_status(&"protected")
		EventBus.item_destroyed.emit(target_id, &"bulletproof_band")

	if target_state.is_eliminated:
		EventBus.player_eliminated.emit(target_id, actor_id, target_state.elimination_cause)
		actor_state.stat_targets_hit += 1

	_actions_this_turn += 1
	_check_win_conditions()

	var max_actions: int = match_config.get("actions_per_turn", 1)
	if _actions_this_turn >= max_actions:
		_end_turn()

	return {"success": true, "outcome_id": outcome.outcome_id, "delta": actual_delta}


func request_move_zone(player_id: int, target_zone: String) -> bool:
	if _draft_active:
		return false
	var state := get_state(player_id)
	if state == null or state.is_eliminated:
		return false
	if state.has_status(&"stuck"):
		EventBus.ui_toast.emit("Du kannst dich nicht bewegen!", "warn", 2.0)
		return false

	# Vault nur mit Key oder nach Boss
	if target_zone == "vault" and not state.has_vault_key:
		EventBus.ui_toast.emit("Du brauchst den Vault-Schlüssel!", "warn", 2.0)
		return false

	# Etagenkontrolle beim ersten Betreten (Chancen je Etage/Rolle: CheckpointRules)
	if match_config.get("checkpoints", true) and CheckpointRules.is_checkpoint(target_zone) \
			and not state.visited_zones.has(target_zone):
		var cp: Dictionary = entry_controller.run_checkpoint(player_id, target_zone, self)
		_announce_checkpoint(cp)
		if cp.get("outcome", "") == "bounced" or cp.get("ejected", false) or state.is_eliminated:
			return false

	var _old_zone := state.current_zone
	state.current_zone = target_zone
	if not state.visited_zones.has(target_zone):
		state.visited_zones.append(target_zone)

	EventBus.player_location_changed.emit(player_id, target_zone)

	if target_zone == "vault":
		_trigger_vault_event(player_id)
	elif target_zone == "boss_office":
		_trigger_boss_encounter(player_id)

	return true


func _announce_checkpoint(cp: Dictionary) -> void:
	match cp.get("outcome", ""):
		"searched":
			EventBus.ui_toast.emit("Kontrolle: nichts gefunden.", "info", 2.0)
		"confiscated":
			EventBus.ui_toast.emit("Kontrolle: %d Item(s) beschlagnahmt." % cp["confiscated"].size(), "warn", 2.5)
		"bounced":
			EventBus.ui_toast.emit("Kontrolle: Du wirst zurückgeschickt!", "warn", 3.0)
		"ejected":
			EventBus.ui_toast.emit(LocaleManager.translate("checkpoint.ejected"), "lose", 3.0)


# ── Vault & Boss ──────────────────────────────────────────────────────────────

func _trigger_vault_event(player_id: int) -> void:
	current_phase = Phase.VAULT_RUN
	EventBus.phase_changed.emit("VAULT_RUN")
	EventBus.vault_door_state_changed.emit(true, player_id)
	# Vault enthüllt: Win-Condition "reach_vault" erfüllt
	var state := get_state(player_id)
	if state != null:
		state.objective_progress["reach_vault"] = true
	_check_win_conditions()


func _trigger_boss_encounter(player_id: int) -> void:
	current_phase = Phase.BOSS_ENCOUNTER
	EventBus.phase_changed.emit("BOSS_ENCOUNTER")
	EventBus.boss_encounter_started.emit(player_id)


func request_attack_boss(player_id: int, item_id: StringName = &"") -> Dictionary:
	if current_phase != Phase.BOSS_ENCOUNTER:
		return {"success": false, "reason": "not_in_boss_encounter"}

	var state := get_state(player_id)
	var damage := 1

	if item_id != &"" and state.has_item(item_id):
		var idef := ItemDatabase.get_item(item_id) as ItemDefinition
		if idef != null and idef.category == "weapon":
			damage = 2
			state.remove_item(item_id)

	_boss_health -= damage
	if _boss_health <= 0:
		_boss_health = 0
		EventBus.boss_eliminated.emit(player_id)
		EventBus.casino_won.emit(player_id)
		_end_match(player_id, "casino_takeover")
		return {"success": true, "boss_killed": true}

	return {"success": true, "boss_health_remaining": _boss_health, "damage": damage}


# ── Hilfsfunktionen ───────────────────────────────────────────────────────────

func _apply_zone_noise(zone: String, suspicion_amount: int, shooter_id: int) -> void:
	for state in _states.values():
		if state.current_zone == zone and not state.is_eliminated:
			if state.player_id != shooter_id:
				state.modify_resource("suspicion", suspicion_amount)
				EventBus.player_suspicion_changed.emit(state.player_id,
						state.suspicion - suspicion_amount, state.suspicion)
				if state.is_eliminated:
					EventBus.player_ejected.emit(state.player_id, "caught_in_shooting")
					EventBus.player_eliminated.emit(state.player_id, shooter_id, "ejected")


func _distribute_round_items() -> void:
	var items_per_round: int = match_config.get("items_per_round", 2)
	var available_ids: Array = ItemDatabase.get_all_ids().filter(_is_dealable)
	if available_ids.is_empty():
		return

	for state in _states.values():
		if state.is_eliminated:
			continue
		for i in items_per_round:
			var random_id: StringName = available_ids[randi() % available_ids.size()]
			state.add_item(random_id)
			EventBus.item_given.emit(state.player_id, random_id, "round_distribution")


func is_draft_active() -> bool:
	return _draft_active


func get_draft_offers(player_id: int) -> Array:
	return _draft_offers.get(player_id, [])


func get_draft_picks_left(player_id: int) -> int:
	return _draft_picks.get(player_id, 0)


func _begin_item_draft() -> void:
	if _draft_rng == null:
		_draft_rng = RandomNumberGenerator.new()
		if match_config.has("draft_seed"):
			_draft_rng.seed = int(match_config["draft_seed"])
		else:
			_draft_rng.randomize()
	_draft_active = true
	_draft_offers.clear()
	_draft_picks.clear()
	var capacity: int = match_config.get("inventory_capacity", ItemDraft.INVENTORY_CAPACITY)
	var offer_count: int = match_config.get("draft_offers", ItemDraft.DEFAULT_OFFERS)
	var pick_count: int = match_config.get("draft_picks", ItemDraft.DEFAULT_PICKS)

	for pid in _turn_order:
		var state := get_state(pid)
		if state == null or state.is_eliminated:
			continue
		var cc: CharacterClass = get_character_class(state.char_class_id)
		var picks := ItemDraft.picks_for(state, pick_count, capacity)
		if picks <= 0:
			continue   # Inventar voll: nichts zu wählen
		# Roulette-Items nur anbieten, wenn ein Roulette-Tisch läuft (get() ist null, wenn es ihn nicht gibt)
		var offers := ItemDraft.build_offers(cc, offer_count, _draft_rng, get("roulette") != null)
		if offers.is_empty():
			continue
		if state.is_ai:
			for item_id in ItemDraft.auto_pick(cc, offers, picks, _draft_rng):
				state.add_item(item_id)
				EventBus.item_given.emit(pid, item_id, "draft")
			continue
		_draft_offers[pid] = offers
		_draft_picks[pid] = picks
	for pid in _draft_offers.keys():
		EventBus.item_draft_offered.emit(pid, _draft_offers[pid], _draft_picks[pid])
	_maybe_finish_draft()


## Wahl eines Angebots. Ergebnis: {"success": bool, "reason": String, "picks_left": int}
func request_draft_pick(player_id: int, item_id: StringName) -> Dictionary:
	if not _is_authority():
		return {}
	if not _draft_active or not _draft_offers.has(player_id):
		return {"success": false, "reason": "no_draft"}
	var state := get_state(player_id)
	var capacity: int = match_config.get("inventory_capacity", ItemDraft.INVENTORY_CAPACITY)
	var v := ItemDraft.validate_pick(state, _draft_offers[player_id], item_id, _draft_picks[player_id], capacity)
	if not v["ok"]:
		return {"success": false, "reason": v["reason"], "picks_left": _draft_picks[player_id]}
	state.add_item(item_id)
	_draft_offers[player_id].erase(item_id)
	_draft_picks[player_id] -= 1
	EventBus.item_given.emit(player_id, item_id, "draft")
	EventBus.item_draft_picked.emit(player_id, item_id)
	var left: int = _draft_picks[player_id]
	if left <= 0 or ItemDraft.free_slots(state, capacity) <= 0 or _draft_offers[player_id].is_empty():
		_draft_offers.erase(player_id)
		_draft_picks.erase(player_id)
	_maybe_finish_draft()
	return {"success": true, "reason": "", "picks_left": left}


## Restliche Auswahl verfallen lassen.
func request_draft_done(player_id: int) -> void:
	if not _is_authority() or not _draft_active:
		return
	_draft_offers.erase(player_id)
	_draft_picks.erase(player_id)
	_maybe_finish_draft()


func _maybe_finish_draft() -> void:
	if not _draft_active or not _draft_offers.is_empty():
		return
	_draft_active = false
	EventBus.item_draft_finished.emit(_round_index)
	EventBus.round_started.emit(_round_index, get_active_player_id())
	_start_turn()


func _check_win_conditions() -> void:
	var alive: Array[PlayerState] = []
	for state in _states.values():
		if not state.is_eliminated:
			alive.append(state)

	# Letzter Überlebender
	if alive.size() <= 1:
		var winner_id := alive[0].player_id if alive.size() == 1 else -1
		_end_match(winner_id, "last_standing")
		return

	# Vault-Ziel erreicht
	for state in alive:
		if state.objective_progress.get("reach_vault", false):
			_end_match(state.player_id, "vault_reached")
			return


func _end_match(winner_id: int, condition: String) -> void:
	if current_phase == Phase.GAME_OVER:
		return
	current_phase = Phase.GAME_OVER

	var stats: Dictionary = {}
	for state in _states.values():
		stats[state.player_id] = {
			"name":           state.player_name,
			"rounds":         state.stat_rounds_survived,
			"items_used":     state.stat_items_used,
			"hits":           state.stat_targets_hit,
			"chips_won":      state.stat_chips_won,
			"final_chips":    state.chips,
			"eliminated":     state.is_eliminated,
		}

	EventBus.match_over.emit(winner_id, condition, stats)
	EventBus.audio_play_sfx.emit("match_over")
	GameManager.record_match_over(winner_id, stats)


func _load_character_classes() -> void:
	var path := "res://resources/characters/"
	var dir  := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".tres"):
			var res := load(path + fname)
			if res is CharacterClass:
				_char_classes[res.class_id] = res
		fname = dir.get_next()
	dir.list_dir_end()


func _ai_auto_loadout(state: PlayerState) -> void:
	var char_class := get_character_class(state.char_class_id)
	if char_class == null:
		return
	# KI wählt zufällige Schmuggelitems basierend auf Klasse
	var smuggleable := ItemDatabase.get_smuggleable_items()
	smuggleable.shuffle()
	var slots := char_class.smuggle_slots
	state.smuggled_items.clear()
	state.loadout_confirmed = true
	for gid in char_class.guaranteed_items:
		state.smuggled_items.append(gid)
		state.add_item(gid)
	var count := 0
	for idef in smuggleable:
		if count >= slots:
			break
		if not state.smuggled_items.has(idef.item_id):
			state.smuggled_items.append(idef.item_id)
			state.add_item(idef.item_id)
			count += 1


# ── Öffentliche Getter ────────────────────────────────────────────────────────

func get_state(player_id: int) -> PlayerState:
	return _states.get(player_id)


func get_all_states() -> Array:
	return _states.values()


func get_active_player_id() -> int:
	if _turn_order.is_empty():
		return -1
	return _turn_order[_turn_index]


func get_character_class(class_id: StringName) -> CharacterClass:
	return _char_classes.get(class_id)


func get_boss_health() -> int:
	return _boss_health


func _is_authority() -> bool:
	if not multiplayer.has_multiplayer_peer():
		return true
	return multiplayer.is_server()


# ── Roulette ──────────────────────────────────────────────────────────────────

## Roulette-Items werden nur im Roulette-Modus ausgeteilt.
func _is_dealable(item_id: StringName) -> bool:
	var idef := ItemDatabase.get_item(item_id) as ItemDefinition
	return idef == null or not idef.roulette_only or roulette != null


## Startet den Roulette-Tisch für alle lebenden Spieler. level < 1 = aus den Etagen der Spieler ableiten.
func start_roulette(level: int = -1) -> void:
	# Optional: match_config["roulette_seed"] macht den Tisch reproduzierbar (Tests, Replays).
	var rng: RandomNumberGenerator = null
	if match_config.has("roulette_seed"):
		rng = RandomNumberGenerator.new()
		rng.seed = int(match_config["roulette_seed"])
	roulette = RouletteTable.new(rng)
	roulette.strict_turns = false   # Zugreihenfolge verwaltet der MatchController
	roulette.reloaded.connect(func(l: int, b: int, t: int) -> void: EventBus.roulette_reloaded.emit(l, b, t))
	var hp: Dictionary = {}
	for pid in _turn_order:
		var s := get_state(pid)
		if s != null and not s.is_eliminated:
			hp[pid] = s.health
	roulette.setup(hp, level if level >= 1 else _roulette_level())
	for pid in hp:
		roulette.sync_player(pid, get_state(pid).health, get_state(pid).max_health)
	var info := roulette.chamber.announce()
	EventBus.roulette_started.emit(roulette.level, info["live"], info["blank"], info["total"])


func _roulette_level() -> int:
	var lvl := 1
	for s in _states.values():
		if not s.is_eliminated:
			lvl = maxi(lvl, int(ZONE_LEVELS.get(s.current_zone, 1)))
	return lvl


## Gleicht den Tisch mit den PlayerStates ab (Leben, Westen, Ausgeschiedene, Etagenstufe).
func _roulette_pull() -> void:
	for pid in roulette.alive_ids():
		var s := get_state(pid)
		if s == null or s.is_eliminated:
			roulette.drop(pid)
			continue
		roulette.sync_player(pid, s.health, s.max_health)
		roulette.set_shield(pid, s.has_status(&"protected"))
	roulette.level = clampi(_roulette_level(), RouletteTable.MIN_LEVEL, RouletteTable.MAX_LEVEL)


## Lupe: aktuelle Patrone (ShellChamber.Shell) oder ShellChamber.NONE.
func roulette_peek(player_id: int) -> int:
	if roulette == null:
		return ShellChamber.NONE
	_roulette_pull()
	return roulette.use_peek(player_id)


func _request_roulette_shot(actor_id: int, target_id: int) -> Dictionary:
	_roulette_pull()
	var res := roulette.shoot(actor_id, target_id)
	if not res["ok"]:
		return {"success": false, "reason": res["reason"]}

	var actor_state  := get_state(actor_id)
	var target_state := get_state(target_id)
	var live: bool   = res["live"]
	var damage: int  = res["damage"]

	if res["absorbed"]:
		target_state.remove_status(&"protected")
		EventBus.item_destroyed.emit(target_id, &"bulletproof_band")
	if damage > 0:
		var before := target_state.health
		target_state.modify_resource("health", -damage)
		EventBus.player_health_changed.emit(target_id, before, target_state.health)
		if target_id != actor_id:
			actor_state.stat_targets_hit += 1

	EventBus.roulette_shot.emit(actor_id, target_id, live, damage)
	EventBus.audio_play_sfx.emit("item_force" if live else "ui_click")

	if target_state.is_eliminated:
		EventBus.player_eliminated.emit(target_id, actor_id, target_state.elimination_cause)

	_check_win_conditions()
	var result := {"success": true, "outcome_id": &"live_shell" if live else &"blank_shell",
			"delta": -damage, "live": live, "damage": damage, "absorbed": res["absorbed"],
			"keeps_turn": res["keeps_turn"]}
	if res["keeps_turn"] or current_phase == Phase.GAME_OVER:
		return result   # Platzpatrone auf sich selbst: Extra-Aktion, Zug läuft weiter

	_actions_this_turn += 1
	var max_actions: int = match_config.get("actions_per_turn", 1)
	if _actions_this_turn >= max_actions:
		_end_turn()
	return result


# ── KI-Zug ───────────────────────────────────────────────────────────────────

func _run_ai_turn(ai_id: int) -> void:
	await get_tree().create_timer(1.2).timeout   # "Denkpause" für Atmosphäre
	EventBus.ai_decision_made.emit(ai_id, {})
	# Wird von AiOpponentController detaillierter ausgeführt (siehe ai/)
	# Hier nur Fallback: Risiko-Aktion gegen zufälligen Gegner
	var targets: Array[int] = []
	for pid in _turn_order:
		if pid != ai_id:
			var s := get_state(pid)
			if s != null and not s.is_eliminated:
				targets.append(pid)
	if targets.is_empty():
		_end_turn()
		return
	var target_id: int = targets[randi() % targets.size()]
	advance_turn_phase()   # ITEM → ACTION
	request_risk_action(ai_id, target_id)

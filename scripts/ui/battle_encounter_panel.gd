class_name BattleEncounterPanel
extends Control

signal decision_selected(token: String, choice: String)
signal deployment_requested

@onready var _title: Label = %Title
@onready var _summary: Label = %Summary
@onready var _continue: Button = %Continue
var _token := ""
var _map_rect := Rect2()
## What `open` was last asked for, to word it again.
var _repo: DataRepository
var _state: GameState
var _decision: DecisionView = null

func _ready() -> void:
	_continue.pressed.connect(func() -> void: decision_selected.emit(_token, "continue"))
	%Deploy.pressed.connect(func() -> void: deployment_requested.emit())
	%Center.minimum_size_changed.connect(_fit_center)

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The open encounter in the current language.
func reword() -> void:
	if visible and _state != null:
		open(_repo, _state, _decision)

func open(repo: DataRepository, state: GameState, decision: DecisionView) -> void:
	_repo = repo
	_state = state
	_decision = decision
	var battle := BattleSystem.battle_by_id(state, decision.battle_id)
	if battle == null:
		hide()
		return
	var own: Array[String] = []
	var enemy: Array[String] = []
	var own_realms: Array[String] = []
	var enemy_realms: Array[String] = []
	for side: String in BattleSystem.SIDES:
		for code: String in battle.side(side).units:
			var brief: Dictionary = Words.worded(repo, state, WarFolio.brief(repo, state, code))
			var rows: Array = brief.get("rows", [])
			var strength := Words.text(repo, state, rows[0]["text"]) if not rows.is_empty() else Words.say(repo, state, "ui.battle.strength_unknown")
			var line := "%s — %s" % [String(brief.get("title", Words.say(repo, state, "ui.battle.troops"))), strength]
			var ours := state.regiments.has(code)
			(own if ours else enemy).append(line)
			var realm := MarketSystem.label_of(repo, ArmySystem.realm_of(repo, code, state))
			var realms := own_realms if ours else enemy_realms
			if not realm in realms:
				realms.append(realm)
	%OwnHeading.text = Words.say(repo, state, "ui.battle.contact_ours", {"items": own_realms})
	%EnemyHeading.text = Words.say(repo, state, "ui.battle.contact_theirs", {"items": enemy_realms})
	%Notice.text = Words.say(repo, state, "ui.battle.contact_we_attack" if state.regiments.has(battle.att.units[0]) \
		else "ui.battle.contact_they_attack", {"items": enemy_realms})
	%OwnForces.text = "\n".join(own)
	%EnemyForces.text = "\n".join(enemy)
	var field := BattlePresentation.snapshot(repo, state, repo.resolve_realm("player_realm")).field_of(battle.id)
	show_decision(decision, Words.text(repo, state, BattleSystem.place_label(repo, state, battle.town, battle.at())),
		field.agreements if field != null else "")

func center_on(map_rect: Rect2) -> void:
	_map_rect = map_rect
	_fit_center()

func _fit_center() -> void:
	if _map_rect.size == Vector2.ZERO:
		return
	%Center.position = _map_rect.position - global_position
	%Center.size = _map_rect.size

func show_decision(decision: DecisionView, place: String, agreements: Variant = "") -> void:
	_token = decision.token
	_title.text = Words.say(null, null, "ui.battle.contact_at", {"place": place})
	_summary.text = ""
	if not Msg.is_blank(agreements):
		_summary.text = Words.say(null, null, "ui.battle.agreements", {"agreements": agreements})
	show()

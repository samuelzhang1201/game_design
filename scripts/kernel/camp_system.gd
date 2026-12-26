class_name CampSystem
extends RefCounted

const NONE := "none"
const BUILDING := "building"
const CAMPED := "camped"
const PACKING := "packing"

static func _table(state: GameState, code: String) -> Dictionary:
	return state.regiments if state.regiments.has(code) else state.foes

## The regiment's camp to write, made when it has none; null for no such regiment.
static func _camp(state: GameState, code: String) -> Regiment.Camp:
	var entry := Regiment.edit_of(state, code)
	return entry.camp_part() if entry != null else null

static func request_departure(state: GameState, code: String, effective_day: int, march_already_done: bool) -> void:
	_request_departure(_camp(state, code), effective_day, march_already_done)

static func forecast_departure(camp: Regiment.Camp, effective_day: int, march_already_done: bool) -> Regiment.Camp:
	if camp == null:
		return null
	var forecast := camp.clone() as Regiment.Camp
	_request_departure(forecast, effective_day, march_already_done)
	return forecast

static func _request_departure(camp: Regiment.Camp, effective_day: int, march_already_done: bool) -> void:
	if camp == null or camp.phase in [NONE, PACKING]:
		return
	var start := effective_day + (1 if march_already_done else 0)
	camp.phase = PACKING
	camp.pack_start_day = start
	camp.move_not_before_day = start + 1

static func ensure_legacy(repo: DataRepository, state: GameState, code: String) -> void:
	if not state.regiments.has(code):
		return
	var entry: Regiment = state.regiments[code]
	if entry.camp_state != null:
		return
	var cap := int(repo.bal("camp_after_days"))
	if cap <= 0 or entry.hold_days < cap \
			or entry.order == ArmySystem.ORDER_MARCH \
			or BattleSystem.battle_of(state, code) != null \
			or ArmyGround.garrison_town(repo, state, code) != "":
		return
	var camp := _camp(state, code)   # made with its site where the regiment stands
	camp.phase = CAMPED
	camp.idle_days = int(repo.bal("camp_after_days"))
	camp.build_progress = 1000

static func can_march(state: GameState, code: String, day: int) -> bool:
	var table := _table(state, code)
	if not table.has(code):
		return true
	return can_march_entry(table[code], day)

static func can_march_entry(entry: Regiment, day: int) -> bool:
	if day < entry.event_march_after:
		return false
	var camp := entry.camp_state
	if camp == null:
		return true
	if camp.phase == PACKING:
		return day >= camp.move_not_before_day
	return camp.phase not in [BUILDING, CAMPED]

static func departure_started(entry: Regiment) -> void:
	var camp := entry.camp_state
	if camp == null:
		return
	camp.phase = NONE
	camp.idle_days = 0
	camp.build_progress = 0
	camp.pack_start_day = -1
	camp.move_not_before_day = -1
	camp.site = Regiment.Site.new(entry.at())

static func defence_factor(repo: DataRepository, state: GameState, code: String) -> int:
	var entry: Regiment = _table(state, code).get(code)
	if entry == null or entry.camp_state == null:
		return 1000
	var camp := entry.camp_state
	if not camp.stands_at(entry.at()):
		return 1000
	var bonus := 0
	match camp.phase:
		BUILDING:
			@warning_ignore("integer_division")
			bonus = int(repo.bal("army_camp_defence_permille")) * camp.build_progress / 1000
		CAMPED:
			bonus = int(repo.bal("army_camp_defence_permille"))
		PACKING:
			bonus = int(repo.bal("army_camp_pack_defence_permille"))
	return 1000 + bonus

static func reduced_supply_loss(repo: DataRepository, state: GameState, code: String, loss: int) -> int:
	var entry: Regiment = state.regiments.get(code)
	if entry == null or entry.camp_state == null or entry.camp_state.phase != CAMPED:
		return loss
	if not entry.camp_state.stands_at(entry.at()):
		return loss
	return maxi(0, loss - int(repo.bal("army_camp_supply_loss_reduction_permille")))

static func finish_day(repo: DataRepository, state: GameState, day: int) -> void:
	for table: Dictionary in [state.regiments, state.foes]:
		for key: Variant in table.keys():
			var code := String(key)
			ensure_legacy(repo, state, code)
			var seen: Regiment = table[code]
			if seen.camp_state != null and seen.camp_state.last_updated_day == day:
				continue
			var entry := Regiment.edit_of(state, code)
			var camp := entry.camp_part()
			if camp.last_updated_day == day:
				continue
			camp.last_updated_day = day
			var phase := camp.phase
			if phase == PACKING:
				continue
			if phase == NONE:
				camp.site = Regiment.Site.new(entry.at())
			if entry.march.moved_day == day:
				if phase == NONE:
					camp.idle_days = 0
				continue
			if Units.is_naval(repo, code, state):
				continue
			var in_battle := BattleSystem.battle_of(state, code) != null
			var marching := entry.order == ArmySystem.ORDER_MARCH
			if in_battle or marching:
				if phase == NONE:
					camp.idle_days = 0
				continue
			if state.regiments.has(code) and ArmyGround.garrison_town(repo, state, code) != "":
				if phase == NONE:
					camp.idle_days = 0
				continue
			if state.foes.has(code):
				if SiegeSystem.at_any_town(repo, state, code):
					if phase == NONE:
						camp.idle_days = 0
					continue
			if phase == BUILDING:
				var build_days := maxi(1, int(repo.bal("army_camp_build_days")))
				@warning_ignore("integer_division")
				var progress_step := 1000 / build_days
				camp.build_progress = mini(1000, camp.build_progress + progress_step)
				if camp.build_progress >= 1000:
					camp.phase = CAMPED
			elif phase == CAMPED:
				continue
			else:
				camp.idle_days += 1
				if camp.idle_days >= maxi(1, int(repo.bal("army_camp_idle_days"))):
					camp.phase = BUILDING
					camp.build_progress = 0


## A column that nobody has to tell (a host's commander is in it) breaks camp and is aimed at `to`.
static func aim_with_camp_gate(repo: DataRepository, state: GameState, code: String, to: Vector2i) -> void:
	ensure_legacy(repo, state, code)
	request_departure(state, code, state.absolute_day(), true)
	ArmyRoute.aim_entry(repo, Regiment.edit_of(state, code), to, ArmyRoute.is_naval(repo, state, code))

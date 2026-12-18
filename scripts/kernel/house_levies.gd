class_name HouseLevies
extends RefCounted
## Whose a regiment of the player's realm is (docs/design/ECONOMY_SYSTEM.md
## §5.1, §5.4), stored on its record in GameState.regiments: `house` (a
## family; the crown's is MapManors.crown), `free_days` (its free days left
## this year), `service: {from_day}` while summoned, `going_home` while it
## marches home, and `crown_raised` on a regiment the crown recruited.
##
## Pinned to the crown for good (__pinned): a militia, the royal household,
## the royal train, a fleet and a regiment the crown recruited. Every other
## regiment follows the province it was raised from: it is its controller's.

## The house a regiment belongs to: the one stored on its record, else the one
## it would be given (__house_for).
static func house_of(repo: DataRepository, state: GameState, code: String) -> String:
	var entry: Dictionary = state.regiments.get(code, {})
	if entry.has("house"):
		return String(entry["house"])
	return __house_for(repo, state, code)

## Whether the regiment takes the king's orders: the crown's own, or serving
## from its service's first day and not marching home.
static func is_kings(repo: DataRepository, state: GameState, code: String) -> bool:
	if house_of(repo, state, code) == MapManors.crown(state):
		return true
	var entry: Dictionary = state.regiments.get(code, {})
	if not entry.has("service") or bool(entry.get("going_home", false)):
		return false
	return state.absolute_day() >= int(entry["service"]["from_day"])

## Why the king may not give `req` (§5.2, §5.4): the refusal for the first
## regiment it names (`regiment`, or each of `unit_codes`) that is his realm's
## but not his: at home, summoned but not yet come, or marching home. A foe's
## or another realm's regiment passes here and meets the order's own refusal.
## KING_FOLLOW passes: the king rides with the regiment, it takes no order.
static func order_refusal(repo: DataRepository, state: GameState, req: ActionRequest) -> Dictionary:
	if req.action_code == "KING_FOLLOW":
		return Msg.ok()
	var codes: Array = [req.params.get("regiment", "")]
	var units: Variant = req.params.get("unit_codes", [])
	if units is Array:
		codes.append_array(units)
	for c: Variant in codes:
		var code := String(c)
		if not state.regiments.has(code) or ArmySystem.is_foe(state, code) \
				or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm") \
				or is_kings(repo, state, code):
			continue
		var entry: Dictionary = state.regiments[code]
		var family := house_of(repo, state, code)
		if bool(entry.get("going_home", false)):
			return Msg.make("order.refused.going_home", {"regiment": code, "house": family})
		if entry.has("service"):
			return Msg.make("order.refused.house_regiment_late", {"regiment": code, "house": family,
				"day": Calendar.date_of_day(int(entry["service"]["from_day"]))})
		return Msg.make("order.refused.house_regiment", {"regiment": code, "house": family})
	return Msg.ok()

## The living, uncaptured land regiments of `family`, in ArmySystem.ordered order.
static func regiments_of(repo: DataRepository, state: GameState, family: String) -> Array:
	var out: Array = []
	for code: String in state.regiments:
		var entry: Dictionary = state.regiments[code]
		if house_of(repo, state, code) == family and not bool(entry.get("captured", false)) \
				and String(Units.row(repo, code, state).get("is_naval", "0")) != "1" \
				and ArmySystem.living_count(repo, state, code) > 0:
			out.append(code)
	return ArmySystem.ordered(repo, state, out)

## Gives every regiment without a house its house and its free days. A house's
## regiment that stands outside its house's provinces or has a march order
## starts serving today: an old save's regiments already in the field count as
## summoned that day.
static func ensure(repo: DataRepository, state: GameState) -> void:
	var codes: Array = state.regiments.keys()
	codes.sort()
	var crown := MapManors.crown(state)
	var at: Dictionary = {}
	for code: String in codes:
		var entry: Dictionary = state.regiments[code]
		if not entry.has("free_days"):
			entry["free_days"] = int(repo.bal("house_free_days"))
		if entry.has("house"):
			continue
		var family := __house_for(repo, state, code)
		entry["house"] = family
		if family == crown:
			continue
		if at.is_empty():
			at = LedgerLinks.regiment_provinces(repo, state)
		# a captured regiment, or one standing in no province, counts as at home
		var here := String((at.get(code, {}) as Dictionary).get("province", ""))
		var away := here != "" and not bool(entry.get("captured", false)) \
			and not here in HouseContract.provinces_of(repo, state, family)
		if String(entry.get("order", "")) == ArmySystem.ORDER_MARCH or away:
			entry["service"] = {"from_day": state.absolute_day()}

## The month's end: each regiment not pinned to the crown passes to whoever
## now controls the province it was raised from, when that is the crown or a
## house of the realm: the crown's to a house, a house's to the crown or to
## another house. Its service and free days stay.
static func settle_owners(repo: DataRepository, state: GameState) -> void:
	ensure(repo, state)
	var crown := MapManors.crown(state)
	var houses := HouseContract.houses(repo, state)
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var entry: Dictionary = state.regiments[code]
		if __pinned(repo, state, code):
			continue
		var holder := MapManors.controller_of(repo, state,
			String(Units.row(repo, code, state).get("province_code", "")))
		if holder == crown or holder in houses:
			entry["house"] = holder

## The house a regiment is given (ECONOMY_SYSTEM.md §5.1): the crown's for a
## militia, a fleet, the royal household, the royal train and a regiment the
## crown recruited; else the controller of the province it was raised from,
## and when that is no house of the realm, the province's own house.
static func __house_for(repo: DataRepository, state: GameState, code: String) -> String:
	var crown := MapManors.crown(state)
	if __pinned(repo, state, code):
		return crown
	var province := String(Units.row(repo, code, state).get("province_code", ""))
	var holder := MapManors.controller_of(repo, state, province)
	if holder == crown or holder in HouseContract.houses(repo, state):
		return holder
	return MapManors.province_house(repo, state, province)

## Whether the regiment is the crown's for good: a militia, the royal
## household, the royal train (no parent, not a fleet), a fleet, or one the
## crown recruited.
static func __pinned(repo: DataRepository, state: GameState, code: String) -> bool:
	var r := Units.row(repo, code, state)
	return TownMilitia.town_of(state, code) != "" \
		or bool((state.regiments.get(code, {}) as Dictionary).get("crown_raised", false)) \
		or String(r.get("is_royal", "0")) == "1" or String(r.get("is_naval", "0")) == "1" \
		or String(r.get("parent_code", "")) == ""

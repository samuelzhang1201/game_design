class_name FactionCards
extends RefCounted
## A faction's page in the LEFT column (docs/design/COUNCIL_SYSTEM.md, "Factions"), the same
## shape as MapCards.house_card with kind "faction". It says what the king knows and nothing
## else: the stage he was last told of, the members he sees, a strength counted without the
## others, and a log with neither them nor a secret stage in it. Read only.

const __HEADLINES := {"join": "card.faction.log.join", "leave": "card.faction.log.leave",
	"commit": "card.faction.log.commit", "over": "card.faction.log.over"}


## The page; {} for a faction the king was never told of. One that is over keeps its log.
static func card(repo: DataRepository, state: GameState, faction: String) -> Dictionary:
	if not state.factions.has(faction) or state.factions[faction].told == "" or not repo.factions.has(faction):
		return {}
	var row: Dictionary = repo.factions[faction]
	var stands := FactionSystem.stands(state, faction)
	var fields: Array = __standing(repo, state, faction) if stands \
		else [["faction_stage", Msg.make("card.faction.over")]]
	fields.append_array(__told(repo, state, faction))
	var actions: Array = FactionOrders.offers(repo, state, faction) if stands else []
	var system := ActionSystem.new(repo)
	for a: Dictionary in actions:
		a["error"] = system.validate(ActionRequest.make(String(a["action_code"]), a["params"]), state)
	var title := Msg.make("card.faction", {"faction": DataRepository.authored(row, "label")})
	return {"kind": "faction", "code": faction, "title": title, "subtitle": "",
		"kingdom_code": repo.resolve_realm("player_realm"), "initial": String(row["label"]).substr(0, 1),
		"house": (state.characters[String(row["leader"])] as Character).family_name,
		"fields": fields, "actions": actions, "known": "full",
		"ask": Msg.make("card.ask.what_known", {"name": title})}


## Its stage and what comes next, what it asks, how strong it is and what the king's own
## answers gave it or took from it, and who stands in it.
static func __standing(repo: DataRepository, state: GameState, faction: String) -> Array:
	var f := state.factions[faction]
	var fields: Array = [["faction_stage", DataRepository.authored(repo.faction_stages[f.told], "label")]]
	var next := FactionSystem.next_known(repo, state, faction)
	if not next.is_empty():
		fields.append(["faction_next", next])
	fields.append(["faction_asks", __asks(repo, state, faction)])
	fields.append(["faction_strength", __strength(repo, state, faction)])
	for given: Dictionary in FactionSystem.leverage_of(repo, state, faction):
		fields.append(["faction_helped" if int(given["power"]) > 0 else "faction_hurt", DataRepository.authored(given, "label")])
	for who: String in __by_weight(repo, state, faction):
		fields.append(["faction_member", __member(repo, state, faction, who)])
	return fields


static func __asks(repo: DataRepository, state: GameState, faction: String) -> Dictionary:
	if not FactionOrders.is_open(repo, state, faction):
		return Msg.make("card.faction.asks_unheard")
	var asked := FactionOrders.demand(repo, state, faction)
	return Msg.make("card.faction.asks_nothing") if asked == null \
		else Msg.make("card.faction.asks", {"law_label": asked.law, "value_word": asked.value})


## What the strength he can see is enough for, by the stage he was told of.
static func __strength(repo: DataRepository, state: GameState, faction: String) -> Dictionary:
	var row: Dictionary = repo.faction_stages[state.factions[faction].told]
	var power := FactionSystem.known_power(repo, state, faction)
	if power < int(row["min_faction_power"]) * 100:
		return Msg.make("card.faction.too_weak")
	var next := FactionSystem.stage_after(repo, faction, state.factions[faction].told)
	return Msg.make("card.faction.may_go_further") if not next.is_empty() and power >= int(next["min_faction_power"]) * 100 \
		else Msg.make("card.faction.holds")


## The members the king sees: the leader, then those who bring most as far as they will go.
static func __by_weight(repo: DataRepository, state: GameState, faction: String) -> Array:
	var f := state.factions[faction]
	var leader := String(repo.factions[faction]["leader"])
	var ids: Array = f.member_ids().filter(func(who: String) -> bool: return not f.members[who].hidden)
	var brings := {}
	for who: String in ids:
		brings[who] = 1 << 30 if who == leader else f.members[who].commitment * (FactionSystem.weight_of(repo, state, who)
			+ FactionSystem.men_of(repo, state, (state.characters[who] as Character).family_name))
	ids.sort_custom(func(a: String, b: String) -> bool:
		return int(brings[a]) > int(brings[b]) if brings[a] != brings[b] else a < b)
	return ids


## How far he will go, where that is heading, and the two feelings that move it.
static func __member(repo: DataRepository, state: GameState, faction: String, who: String) -> Dictionary:
	var leader := String(repo.factions[faction]["leader"])
	var goes := state.factions[faction].members[who].commitment
	var resolve := FactionSystem.resolve_of(state, who, leader)
	var said := {"character": who, "goes": Msg.make(__band(repo, goes)),
		"heading": Msg.make("card.faction.rising" if resolve > goes else "card.faction.cooling" if resolve < goes else "card.faction.steady"),
		"opinion_signed": int((state.characters[who] as Character).opinion)}
	if who == leader:
		return Msg.make("card.faction.leader", said)
	said["character_to"] = leader
	said["tie_signed"] = int(float(RelationshipGraph.edge(state, who, leader).get("sentiment", 0.0)))
	return Msg.make("card.faction.member", said)


static func __band(repo: DataRepository, commitment: int) -> String:
	if commitment < int(repo.bal("faction_band_wavering")):
		return "card.faction.wavering"
	if commitment < int(repo.bal("faction_moderate_commitment")):
		return "card.faction.moderate"
	return "card.faction.determined" if commitment < int(repo.bal("faction_band_sworn")) else "card.faction.sworn"


## The newest faction_card_max_log lines of its log that the king knows of, newest first,
## each a row named by what happened.
static func __told(repo: DataRepository, state: GameState, faction: String) -> Array:
	var known := FactionSystem.known_log(repo, state, faction)
	known.reverse()
	return known.slice(0, int(repo.bal("faction_card_max_log"))).map(func(e: Dictionary) -> Array:
		var kind := String(e["kind"])
		var headline: String = __HEADLINES.get(kind, "")
		if kind == "stage":
			headline = "card.faction.log.further" if int(e["delta"]) > 0 else "card.faction.log.back"
		return [Msg.make(headline, {"character": String(e["who"]), "change_signed": int(e["delta"]), "reason": e["reason"]}),
			Calendar.month(int(e["tick"]))])

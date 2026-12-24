class_name FactionOrders
extends RefCounted
## The king's orders against a faction (COUNCIL_SYSTEM.md, "Factions"): FACTION_NEGOTIATE gives
## it what it demands, all or half of the way, and FACTION_SPLIT buys one of its members.
## Validated and executed through ActionSystem. No random number: the price or the refusal says
## why. Rows: data/council/faction_demands.csv; figures: the `faction_concede_*`,
## `faction_split_*` and `faction_moderate_commitment` rows of data/council/balance.csv.

const NEGOTIATE := "FACTION_NEGOTIATE"
const SPLIT := "FACTION_SPLIT"
const ALL := "all"
const PART := "part"
const __PRICE_STEP := 10   # a price is a round sum


## What a faction asks for now: a law, the value it wants it at, and the value half of the way
## there, "" where there is no half.
class Demand extends RefCounted:
	var law := ""
	var value := ""
	var half := ""


## The faction `named` by its id or its label; "" for none that stands and the king knows of.
static func find(repo: DataRepository, state: GameState, named: String) -> String:
	var want := named.strip_edges().to_lower()
	for faction: String in state.factions:
		if FactionSystem.stands(state, faction) and repo.factions.has(faction) and __known(state.factions[faction]) \
				and want in [faction, String(repo.factions[faction]["label"]).to_lower()]:
			return faction
	return ""


## Whether the king has heard what the faction wants, so that he can deal with it and with
## its members (`bargain_after` in factions.csv, the stage whose beat says so).
static func is_open(repo: DataRepository, state: GameState, faction: String) -> bool:
	return FactionSystem.stands(state, faction) \
		and state.factions[faction].heard.has(String(repo.factions[faction]["bargain_after"]))


## What the faction asks for: its first demand that is not met; null when it has them all.
static func demand(repo: DataRepository, state: GameState, faction: String) -> Demand:
	for row: Dictionary in repo.faction_demands:
		if String(row["faction_id"]) == faction and TriggerDsl.evaluate(String(row["unmet"]), state, repo):
			var asked := Demand.new()
			asked.law = String(row["law"])
			asked.value = String(row["value"])
			asked.half = __half(repo, state, asked)
			return asked
	return null


## Why FACTION_NEGOTIATE is refused, Msg.ok() when it may be given.
static func negotiate_refusal(repo: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var faction := find(repo, state, str(params.get("faction", "")))
	var shut := __shut(repo, state, faction, params)
	if not Msg.is_ok(shut):
		return shut
	var terms := str(params.get("terms", ""))
	if not terms in [ALL, PART]:
		return Msg.make("order.refused.faction_bad_terms")
	var asked := demand(repo, state, faction)
	if asked == null:
		return Msg.make("order.refused.faction_asks_nothing", {"faction": __label(repo, faction)})
	if terms == PART and asked.half == "":
		return Msg.make("order.refused.faction_no_half", {"faction": __label(repo, faction)})
	return LawSystem.refusal(repo, state, asked.law, __conceded(asked, terms))


## The decree that `params` of a valid FACTION_NEGOTIATE sends: {law, value}, LAW_SET's params.
static func decree_of(repo: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var asked := demand(repo, state, find(repo, state, str(params["faction"])))
	return {"law": asked.law, "value": __conceded(asked, String(params["terms"]))}


## What a concession does to the faction, beside its decree; the ledger lines. All of it cools
## every member; half of it cools the moderate ones and hardens the others. The king reads
## nothing of a member he does not see.
static func concede(repo: DataRepository, state: GameState, params: Dictionary) -> Array:
	var faction := find(repo, state, str(params["faction"]))
	var f := state.factions[faction]
	var all := String(params["terms"]) == ALL
	var out: Array = []
	for who: String in f.member_ids():
		var moderate := __is_moderate(repo, f.members[who])
		var by := int(repo.bal("faction_concede_all_commitment"))
		var why := Msg.make("faction.reason.conceded")
		if not all:
			by = int(repo.bal("faction_concede_part_commitment" if moderate else "faction_concede_part_hardens"))
			why = Msg.make("faction.reason.conceded_half" if moderate else "faction.reason.half_is_nothing")
		var moved := FactionSystem.commit(state, faction, who, by, why)
		if f.members[who].hidden:
			continue
		if moved.has(who):
			out.append({"kind": "commitment", "character_id": who, "delta": moved[who], "reason": why})
		if who != __leader(repo, faction) and (all or moderate):
			out.append(__opinion(state, who, int(repo.bal("faction_concede_all_opinion" if all else "faction_concede_part_opinion")),
				Msg.make("opinion.reason.faction_conceded" if all else "opinion.reason.faction_conceded_half")))
	return out


## Why FACTION_SPLIT is refused, Msg.ok() when it may be given. A member the king does not see
## is refused in the words for one who is none.
static func split_refusal(repo: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var faction := find(repo, state, str(params.get("faction", "")))
	var shut := __shut(repo, state, faction, params)
	if not Msg.is_ok(shut):
		return shut
	var who := str(params.get("character", ""))
	var f := state.factions[faction]
	if not f.members.has(who) or f.members[who].hidden:
		return Msg.make("order.refused.faction_not_member", {"character": who, "faction": __label(repo, faction)})
	if who == __leader(repo, faction):
		return Msg.make("order.refused.faction_leader", {"character": who, "faction": __label(repo, faction)})
	if not __is_moderate(repo, f.members[who]):
		return Msg.make("order.refused.faction_not_for_sale", {"character": who})
	return Msg.ok()


## What it costs to buy the member: a sum for asking him at all, and gold for each point he
## brings the faction, as far as he will go for it. His house's men count where nobody else of
## the house stands in it: else they stay.
static func price_of(repo: DataRepository, state: GameState, faction: String, who: String) -> int:
	var f := state.factions[faction]
	var family := (state.characters[who] as Character).family_name
	var points := FactionSystem.weight_of(repo, state, who)
	if not f.member_ids().any(func(id: String) -> bool:
			return id != who and (state.characters[id] as Character).family_name == family):
		points += FactionSystem.men_of(repo, state, family)
	var gold := repo.bal("faction_split_base_gold") \
		+ points * f.members[who].commitment * repo.bal("faction_split_gold_per_point") / 100.0
	return ceili(gold / __PRICE_STEP) * __PRICE_STEP


## The bought member leaves and his house has the gold; his leader takes it ill, of the king
## and of him. The treasury is charged by the caller. The ledger lines.
static func buy(repo: DataRepository, state: GameState, params: Dictionary, gold: int) -> Array:
	var faction := find(repo, state, str(params["faction"]))
	var who := String(params["character"])
	var leader := __leader(repo, faction)
	var family := (state.characters[who] as Character).family_name
	if family != MapManors.crown(state):   # the crown's own purse does not pay itself
		HouseContract.pay_in(repo, state, family, gold)
	FactionSystem.leave(repo, state, faction, who, Msg.make("faction.reason.bought", {"gold": gold}))
	var tie := int(repo.bal("faction_split_leader_tie"))
	var why := Msg.make("opinion.reason.left_for_gold", {"character": who})
	RelationshipGraph.adjust(state, leader, who, tie, why, state.tick)
	return [{"kind": "departure", "character_id": who,
			"reason": Msg.make("outcome.faction.bought", {"character": who, "faction": __label(repo, faction)})},
		__opinion(state, who, int(repo.bal("faction_split_opinion")), Msg.make("opinion.reason.bought")),
		__opinion(state, leader, int(repo.bal("faction_split_leader_opinion")), Msg.make("opinion.reason.friend_bought", {"character": who})),
		{"kind": "relationship", "from": leader, "to": who, "delta": tie, "reason": why}]


## The orders the king has against the faction now, refused ones too: [{action_code, params,
## label}]. Half of the demand only where there is a half; a member only where he sees him.
static func offers(repo: DataRepository, state: GameState, faction: String) -> Array:
	var out: Array = []
	if not is_open(repo, state, faction):
		return out
	var asked := demand(repo, state, faction)
	if asked != null:
		out.append(__concession(faction, asked, ALL))
		if asked.half != "":
			out.append(__concession(faction, asked, PART))
	for who: String in state.factions[faction].member_ids():
		if who != __leader(repo, faction) and not state.factions[faction].members[who].hidden:
			out.append(split_offer(repo, state, faction, who))
	return out


## The order to buy one member, with its price.
static func split_offer(repo: DataRepository, state: GameState, faction: String, who: String) -> Dictionary:
	return {"action_code": SPLIT, "params": {"faction": faction, "character": who},
		"label": Msg.make("card.order.faction_split", {"character_upper": who,
			"gold": MapRegiments.grouped(price_of(repo, state, faction, who))})}


## The members of a house whom the king sees in a faction he can deal with, but its leader:
## [[faction, id]], by faction and id.
static func of_house(repo: DataRepository, state: GameState, family: String) -> Array:
	var out: Array = []
	var ids: Array = state.factions.keys()
	ids.sort()
	for faction: String in ids:
		if not is_open(repo, state, faction):
			continue
		for who: String in state.factions[faction].member_ids():
			if (state.characters[who] as Character).family_name == family and who != __leader(repo, faction) \
					and not state.factions[faction].members[who].hidden:
				out.append([faction, who])
	return out


static func __concession(faction: String, asked: Demand, terms: String) -> Dictionary:
	return {"action_code": NEGOTIATE, "params": {"faction": faction, "terms": terms},
		"label": Msg.make("card.order.faction_all" if terms == ALL else "card.order.faction_part",
			{"law_label_upper": asked.law, "value_word_upper": __conceded(asked, terms)})}


static func __conceded(asked: Demand, terms: String) -> String:
	return asked.value if terms == ALL else asked.half


## Half of the way to a range law's value, never more than half; a choice and a last step have none.
static func __half(repo: DataRepository, state: GameState, asked: Demand) -> String:
	if String(LawSystem.def(repo, asked.law)["kind"]) != "range":
		return ""
	var now := int(LawSystem.decreed(repo, state, asked.law))
	@warning_ignore("integer_division")  # whole steps
	var step := (int(asked.value) - now) / 2
	return str(now + step) if step != 0 else ""


## Why the king cannot deal with the faction at all, Msg.ok() when he can.
static func __shut(repo: DataRepository, state: GameState, faction: String, params: Dictionary) -> Dictionary:
	if faction == "":
		return Msg.make("order.refused.no_such_faction", {"named": str(params.get("faction", ""))})
	if not is_open(repo, state, faction):
		return Msg.make("order.refused.faction_unheard", {"faction": __label(repo, faction)})
	return Msg.ok()


static func __known(f: Faction) -> bool:
	return f.told != "" or not f.heard.is_empty()


static func __is_moderate(repo: DataRepository, member: Faction.Member) -> bool:
	return member.commitment < int(repo.bal("faction_moderate_commitment"))


static func __leader(repo: DataRepository, faction: String) -> String:
	return String(repo.factions[faction]["leader"])


static func __label(repo: DataRepository, faction: String) -> Variant:
	return DataRepository.authored(repo.factions[faction], "label")


static func __opinion(state: GameState, who: String, delta: int, reason: Dictionary) -> Dictionary:
	(state.characters[who] as Character).change_opinion(delta, reason, state.tick)
	return {"kind": "opinion", "character_id": who, "delta": delta, "reason": reason}

class_name CourtTies
extends RefCounted
## Rivals and friends at court: the ties that form by themselves (COUNCIL_SYSTEM.md,
## "Relationships"). Once a month at most one pair without a tie, or merely acquainted, becomes
## one or the other; both get the tie, with what brought it about as its reason, and the king a
## letter. No random number, and nothing saved but the tie: what two ministers went through
## together is read from the reasons in their opinion logs (OpinionDrift.apply). The numbers are
## the `tie_*` rows of data/council/balance.csv.


## Two people who may become rivals or friends this month.
class Pair:
	extends RefCounted
	var kind := ""             ## Tie.RIVAL or Tie.FRIEND
	var one := ""
	var other := ""
	var apart := 0.0           ## how far apart their views lie
	var ones_reason: Variant = ""
	var others_reason: Variant = ""


	func _init(p_kind: String, p_one: String, p_other: String, p_apart: float, why: Variant, others_why: Variant) -> void:
		kind = p_kind
		one = p_one
		other = p_other
		apart = p_apart
		ones_reason = why
		others_reason = others_why


	## A rivalry before a friendship; the widest gap first, or the narrowest between friends;
	## at last by name.
	func is_before(than: Pair) -> bool:
		if kind != than.kind:
			return kind == Tie.RIVAL
		if apart != than.apart:
			return (apart > than.apart) == (kind == Tie.RIVAL)
		return one + other < than.one + than.other


## How two ministers stood on the king's decisions that mattered to both (each moved both by
## tie_sides_least at the least): `since` the first of all, and in the year behind them how often
## on one side and on opposite ones, with the last each time.
class Sides:
	extends RefCounted
	var since := -1
	var alike := 0
	var opposed := 0
	var last_alike: Variant = ""
	var last_opposed: Variant = ""


	func _init(data: DataRepository, state: GameState, one: String, other: String) -> void:
		var from := state.tick - int(data.bal("tie_sides_months"))
		var least := int(data.bal("tie_sides_least"))
		var others := __stances(state.characters[other])
		var ones := __stances(state.characters[one])
		for decision: String in ones:
			var facing: Array = others.get(decision, [])
			for i in mini(facing.size(), (ones[decision] as Array).size()):
				var mine: Dictionary = ones[decision][i]
				if mini(absi(int(mine["delta"])), absi(int(facing[i]["delta"]))) < least:
					continue
				var tick := int(mine["tick"])
				if since < 0 or tick < since:
					since = tick
				if tick <= from:
					continue
				if signi(int(mine["delta"])) == signi(int(facing[i]["delta"])):
					alike += 1
					last_alike = mine["reason"]["params"]["label"]
				else:
					opposed += 1
					last_opposed = mine["reason"]["params"]["label"]


	## The decisions a minister took a side on: month and name -> the entries of his log, in order.
	static func __stances(who: Character) -> Dictionary:
		var out := {}
		for entry: Dictionary in who.opinion_log:
			if Msg.is_message(entry["reason"]) and entry["reason"]["key"] == OpinionDrift.REASON:
				(out.get_or_add("%d %s" % [entry["tick"], entry["reason"]["params"]["label"]], []) as Array).append(entry)
		return out


## The month's new tie, if one forms: what moved, for the month's report.
static func settle_month(data: DataRepository, state: GameState) -> Array[Change.OfRelationship]:
	var out: Array[Change.OfRelationship] = []
	var pairs := may_form(data, state)
	if pairs.is_empty():
		return out
	var pair := pairs[0]
	var felt := data.bal("tie_rival_sentiment" if pair.kind == Tie.RIVAL else "tie_friend_sentiment")
	for way: Array in [[pair.one, pair.other, pair.ones_reason], [pair.other, pair.one, pair.others_reason]]:
		var tie := RelationshipGraph.edit_of(state, way[0], way[1])
		tie.become(pair.kind, felt)
		tie.move(felt, way[2], state.tick)
		out.append(Change.OfRelationship.new(way[0], way[1], felt, way[2]))
	MissiveLog.add(data, state, MissiveWriter.court_tie(state, pair))
	return out


## The pairs a tie may form between now, the first to form first.
static func may_form(data: DataRepository, state: GameState) -> Array[Pair]:
	var out: Array[Pair] = []
	var seats: Array = state.council.keys()
	seats.sort()
	seats = seats.filter(func(seat: String) -> bool: return FactionSystem.at_court(state, state.council[seat]))
	for i in seats.size():
		var sits: String = state.council[seats[i]]
		for seat: String in seats.slice(i + 1):
			var pair := __ministers(data, state, sits, state.council[seat])
			if pair != null:
				out.append(pair)
		for who: String in __without_a_seat(data, state):
			if __after_the_seat(data, state, who, sits, seats[i]):
				out.append(Pair.new(Tie.RIVAL, who, sits, __apart(state, who, sits),
					Msg.make("opinion.reason.wants_seat", {"seat": seats[i]}),
					Msg.make("opinion.reason.seat_wanted", {"seat": seats[i]})))
	out.sort_custom(func(a: Pair, b: Pair) -> bool: return a.is_before(b))
	return out


## Two ministers: rivals where both are ambitious, their views lie far apart and the king's
## decisions set them against each other; friends where their views and their tempers are close
## and they have long been of one mind on them. Null for neither.
static func __ministers(data: DataRepository, state: GameState, one: String, other: String) -> Pair:
	if not __free(state, one, other):
		return null
	var a: Character = state.characters[one]
	var b: Character = state.characters[other]
	var apart := __apart(state, one, other)
	var sides := Sides.new(data, state, one, other)
	if __far(data, apart) and __ambitious(data, a) and __ambitious(data, b) \
			and not __has(state, one, Tie.RIVAL) and not __has(state, other, Tie.RIVAL) \
			and sides.opposed - sides.alike >= int(data.bal("tie_rival_sides")):
		var why := Msg.make("opinion.reason.fell_out", {"count": sides.opposed, "label": sides.last_opposed})
		return Pair.new(Tie.RIVAL, one, other, apart, why, why)
	if apart < data.bal("tie_friend_distance") \
			and not __has(state, one, Tie.FRIEND) and not __has(state, other, Tie.FRIEND) \
			and absi(int(a.attributes["temper"]) - int(b.attributes["temper"])) <= int(data.bal("tie_friend_temper")) \
			and state.tick - sides.since > int(data.bal("tie_months")) \
			and sides.alike - sides.opposed >= int(data.bal("tie_friend_sides")):
		var why := Msg.make("opinion.reason.of_one_mind", {"count": sides.alike, "label": sides.last_alike})
		return Pair.new(Tie.FRIEND, one, other, apart, why, why)
	return null


## Whether `who`, without a seat, is a rival for the one `sits` has held for a while: both
## ambitious, far apart in their views, and `who` not much below them in the seat's own skill.
static func __after_the_seat(data: DataRepository, state: GameState, who: String, sits: String, seat: String) -> bool:
	var claimant: Character = state.characters[who]
	var minister: Character = state.characters[sits]
	var skill := String(data.seats[seat]["primary_skill"])
	return __ambitious(data, claimant) and __ambitious(data, minister) \
		and int(claimant.skills[skill]) >= int(minister.skills[skill]) - int(data.bal("tie_rival_skill_below")) \
		and state.tick > int(data.bal("tie_months")) and not __has(state, sits, Tie.RIVAL) \
		and __far(data, __apart(state, who, sits)) and __free(state, who, sits)


## The people of the realm who are at court and have no seat, sorted: those the court has a
## tie with. The king is none of them, and an officer nobody at court knows is not either.
static func __without_a_seat(data: DataRepository, state: GameState) -> Array[String]:
	var realm := data.resolve_realm("player_realm")
	var known: Dictionary[String, bool] = {}
	for tie in state.relationships:
		known[tie.from] = true
		known[tie.to] = true
	var out: Array[String] = []
	for who: String in known:
		if FactionSystem.at_court(state, who):
			var c: Character = state.characters[who]
			if c.seat == "" and c.kingdom == realm and c.category != "player":
				out.append(who)
	out.sort()
	return out


## Two who have no tie yet, or are acquainted and no more.
static func __free(state: GameState, one: String, other: String) -> bool:
	for tie: Tie in [RelationshipGraph.edge(state, one, other), RelationshipGraph.edge(state, other, one)]:
		if tie != null and tie.type != Tie.MET:
			return false
	return true


## Whether `who` has a rival, or a friend, who feels the same: a minister finds no second one.
static func __has(state: GameState, who: String, kind: String) -> bool:
	return state.relationships.any(func(tie: Tie) -> bool:
		if tie.from != who or tie.type != kind:
			return false
		var back := RelationshipGraph.edge(state, tie.to, who)
		return back != null and back.type == kind)


static func __ambitious(data: DataRepository, who: Character) -> bool:
	return int(who.attributes["ambition"]) > int(data.bal("tie_rival_ambition"))


static func __far(data: DataRepository, apart: float) -> bool:
	return apart > data.bal("tie_rival_distance")


static func __apart(state: GameState, one: String, other: String) -> float:
	return OpinionDrift.distance((state.characters[one] as Character).ideology, (state.characters[other] as Character).ideology)

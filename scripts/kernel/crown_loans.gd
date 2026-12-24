class_name CrownLoans
extends RefCounted
## The crown's loans (docs/design/ECONOMY_SYSTEM.md §6.1): GameState.loans, the
## only writer of it. A lender is named by one string: a house of the realm by
## its family, "guilds", or a foreign kingdom's code. A loan is answered at
## once. Its record is {id, lender, sum, repay, from_tick, due_tick, security,
## warned, defaulted, left}; a security is {kind: "manor", cell} or
## {kind: "tariff", burg}, and an order names it {manor: cell} or {tariff: burg}:
## the code "tariff" names the town's revenue, its whole month of tax.

const GUILDS := "guilds"

## The lender a player or the model named: a house of the realm by its family
## (HouseContract.find), "guilds", or a foreign kingdom with a record, each
## ignoring case; "" for none.
static func find_lender(repo: DataRepository, state: GameState, text: String) -> String:
	var family := HouseContract.find(repo, state, text)
	if family != "":
		return family
	var want := text.strip_edges().to_lower()
	if want == GUILDS:
		return GUILDS
	for kingdom: String in state.realms:
		if kingdom.to_lower() == want:
			return kingdom
	return ""

## "house", "guilds", "realm", or "" for a lender that is none of them. A
## house is one of the realm now or one with a record, so a house that lent
## and has since lost its land is still repaid and remembers; only a house of
## the realm now lends anew (refusal, can_lend).
static func lender_kind(repo: DataRepository, state: GameState, lender: String) -> String:
	if lender == GUILDS:
		return "guilds"
	if state.houses.has(lender) or lender in HouseContract.houses(repo, state):
		return "house"
	if state.realms.has(lender):
		return "realm"
	return ""

## The lender as the screens name it, a message.
static func lender_word(repo: DataRepository, state: GameState, lender: String) -> Dictionary:
	match lender_kind(repo, state, lender):
		"guilds":
			return Msg.make("loan.lender.guilds")
		"realm":
			return Msg.make("loan.lender.realm", {"kingdom": lender})
	return Msg.make("loan.lender.house", {"house": lender})

## How the lender feels about the crown, -100..100: a house's regard, the
## guildmaster's opinion (0 without one), a realm's standing.
static func lender_regard(repo: DataRepository, state: GameState, lender: String) -> int:
	match lender_kind(repo, state, lender):
		"house":
			return HouseContract.regard(repo, state, lender)
		"guilds":
			var c: Character = state.characters.get(ActionSystem.GUILDMASTER, null)
			return c.opinion if c != null else 0
		"realm":
			return ForeignCourts.standing(state, lender)
	return 0

## The lender's gift per mille of the sum at a regard: -1 below
## loan_min_regard (he does not lend); else linear from
## loan_gift_permille_at_100 at regard 100 to loan_gift_permille_at_min at
## loan_min_regard, floored once.
@warning_ignore("integer_division")  # whole per mille, floored once
static func gift_permille(repo: DataRepository, regard: int) -> int:
	var lowest := int(repo.bal("loan_min_regard"))
	if regard < lowest:
		return -1
	var at_100 := int(repo.bal("loan_gift_permille_at_100"))
	var at_min := int(repo.bal("loan_gift_permille_at_min"))
	return at_100 + (100 - regard) * (at_min - at_100) / (100 - lowest)

## What the lender can lend now, whole gold, never below 0: a house of the
## realm what its purse holds above house_lend_months of its month's tax;
## the guilds guild_loan_stock less the sum of every loan of theirs not yet
## repaid (what is left of one in default); a realm its treasury.
static func can_lend(repo: DataRepository, state: GameState, lender: String) -> int:
	match lender_kind(repo, state, lender):
		"house":
			if not lender in HouseContract.houses(repo, state):
				return 0
			var tax := int((RealmEconomy.realm(repo, state)["by_house"] as Dictionary).get(lender, 0))
			return maxi(HouseContract.purse_of(state, lender) - int(repo.bal("house_lend_months")) * tax, 0)
		"guilds":
			var lent := 0
			for loan: Dictionary in state.loans:
				if String(loan["lender"]) == GUILDS:
					lent += int(loan["left"]) if bool(loan["defaulted"]) else int(loan["sum"])
			return maxi(int(repo.bal("guild_loan_stock")) - lent, 0)
		"realm":
			return maxi(int(WorldLedger.value_of(repo, state, __treasury_path(lender))), 0)
	return 0

## The security an order names ({manor: cell} or {tariff: burg}) as a loan
## holds it; {} for anything else.
static func security_of(named: Variant) -> Dictionary:
	if not named is Dictionary or (named as Dictionary).size() != 1:
		return {}
	var d: Dictionary = named
	if d.has("manor") and ArmySplit.is_whole_count(d["manor"]):
		return {"kind": "manor", "cell": int(d["manor"])}
	if d.has("tariff") and d["tariff"] is String:
		return {"kind": "tariff", "burg": String(d["tariff"])}
	return {}

## What a security is worth now, whole gold: a manor its base value while the
## crown holds it; a town's revenue loan_tariff_worth_months of its month of
## revenue (revenue_of) while the crown controls its province; else 0.
static func security_worth(repo: DataRepository, state: GameState, security: Dictionary) -> int:
	if not __crowns(repo, state, security):
		return 0
	if String(security["kind"]) == "manor":
		return int(floorf(MapManors.base_value_of(repo, state, int(security["cell"]))))
	return int(repo.bal("loan_tariff_worth_months")) * revenue_of(repo, state, String(security["burg"]))

## A town's month of revenue, whole gold: ManorEconomy's tax of the manor it
## stands in, its tariff included; 0 for a burg that stands in no manor.
static func revenue_of(repo: DataRepository, state: GameState, burg: String) -> int:
	var cell := int(MapEconomy.burg_cells(repo).get(burg, -1))
	if cell < 0:
		return 0
	return int(ManorEconomy.line_of(repo, state, cell, state.tick)["tax"])

## The securities the lender would take that no loan holds, as an order names
## them, each {security: {manor: cell} or {tariff: burg}, worth}: for a house
## the crown's manors outside a town, then the tariffs of its towns; for the
## guilds and a foreign realm the tariffs only (refusal). Each group by worth,
## ties to the lower cell or burg code; a security worth nothing is left out.
static func securities(repo: DataRepository, state: GameState, lender: String) -> Array:
	var manors: Array = []
	if lender_kind(repo, state, lender) == "house":
		var cells: Array = MapManors.manors_of_house(repo, state, MapManors.crown(state)).filter(
			func(c: int) -> bool: return MapManors.burg_of(repo, c) == "")
		cells.sort()
		var lines := RealmEconomy.lines_table(repo, state, cells)
		for c: int in cells:
			manors.append({"security": {"manor": c},
				"worth": int(floorf(MapManors.value_of_line(repo, state, c, lines.get(c, {}))))})
	# only the towns of the provinces the crown controls: any other is worth nothing
	var towns := MapEconomy.burg_cells(repo)
	var held := MapManors.controlled_provinces(repo, state)
	var burgs: Array = towns.keys().filter(
		func(b: String) -> bool: return MapManors.province_of(repo, int(towns[b]), state) in held)
	burgs.sort()
	var tariffs: Array = []
	for b: String in burgs:
		tariffs.append({"security": {"tariff": b}, "worth": security_worth(repo, state, {"kind": "tariff", "burg": b})})
	var out: Array = []
	for group: Array in [manors, tariffs]:
		var free := group.filter(func(e: Dictionary) -> bool:
			return int(e["worth"]) > 0 and not pledged(state, security_of(e["security"])))
		free.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["worth"]) != int(b["worth"]):
				return int(a["worth"]) < int(b["worth"])
			return (a["security"] as Dictionary).values()[0] < (b["security"] as Dictionary).values()[0])
		out.append_array(free)
	return out

## The security a page offers for borrowing `gold` from the lender: the first
## of securities() worth at least `gold` (a house's least valuable manor
## outside a town before any tariff), as an order names it; {} for none.
static func default_security(repo: DataRepository, state: GameState, lender: String, gold: int) -> Dictionary:
	for e: Dictionary in securities(repo, state, lender):
		if int(e["worth"]) >= gold:
			return e["security"]
	return {}

## Whether a loan not yet repaid holds the security.
static func pledged(state: GameState, security: Dictionary) -> bool:
	for loan: Dictionary in state.loans:
		if loan["security"] == security:
			return true
	return false

## Why the crown cannot borrow `gold` from the lender against the security an
## order names, Msg.ok() when it can. A house lends only while it holds land
## in the realm. Only a house takes a manor: the guilds and a foreign lender
## take a tariff only, so a loan never moves a border.
static func refusal(repo: DataRepository, state: GameState, lender: String, gold: Variant,
		named: Variant) -> Dictionary:
	var kind := lender_kind(repo, state, lender)
	if kind == "" or (kind == "house" and not lender in HouseContract.houses(repo, state)):
		return Msg.make("order.refused.no_such_lender", {"lender": lender})
	var word := lender_word(repo, state, lender)
	if gift_permille(repo, lender_regard(repo, state, lender)) < 0:
		return Msg.make("order.refused.will_not_lend", {"lender": word})
	var have := can_lend(repo, state, lender)
	if have <= 0:
		return Msg.make("order.refused.lender_empty", {"lender": word})
	if not ArmySplit.is_whole_count(gold) or int(gold) <= 0:
		return Msg.make("order.refused.bad_gold_amount")
	if int(gold) > have:
		return Msg.make("order.refused.lender_short", {"lender": word, "gold": have})
	var security := security_of(named)
	if security.is_empty() or not __crowns(repo, state, security) \
			or (kind != "house" and String(security["kind"]) != "tariff"):
		return Msg.make("order.refused.bad_security")
	if pledged(state, security):
		return Msg.make("order.refused.security_pledged")
	var worth := security_worth(repo, state, security)
	if worth < int(gold):
		return Msg.make("order.refused.security_short", {"gold": worth})
	return Msg.ok()

## The crown borrows: the gold leaves the lender (a house's purse, the guilds'
## stock, a realm's treasury) and the loan is made, repay = gold x (1000 +
## gift_permille) / 1000 floored, due loan_term_months from now. The crown's
## treasury line is the order's own. Returns the record.
@warning_ignore("integer_division")  # whole gold, floored once
static func borrow(repo: DataRepository, state: GameState, lender: String, gold: int,
		named: Variant) -> Dictionary:
	var gift := gift_permille(repo, lender_regard(repo, state, lender))
	var why := Msg.make("loan.reason.lent", {"lender": lender_word(repo, state, lender), "gold": gold})
	match lender_kind(repo, state, lender):
		"house":
			HouseContract.pay_out(repo, state, lender, gold)
			HouseContract.log_line(repo, state, lender, "loan", -gold, why)
		"realm":
			WorldLedger.apply(repo, state, __treasury_path(lender), -float(gold), why, "loan:" + lender)
	var loan := {"id": state.loan_next_id, "lender": lender, "sum": gold, "repay": gold * (1000 + gift) / 1000,
		"from_tick": state.tick, "due_tick": state.tick + int(repo.bal("loan_term_months")),
		"security": security_of(named), "warned": 0, "defaulted": false, "left": 0}
	state.loan_next_id += 1
	state.loans.append(loan)
	return loan

## The open loan with the id, {} for none.
static func loan_of(state: GameState, id: int) -> Dictionary:
	for loan: Dictionary in state.loans:
		if int(loan["id"]) == id:
			return loan
	return {}

## What the crown still owes on the loan, whole gold: its repay, or what is
## left of it in default.
static func owed(loan: Dictionary) -> int:
	return int(loan["left"]) if bool(loan["defaulted"]) else int(loan["repay"])

## Why the loan cannot be repaid now, Msg.ok() when it can: it must be open
## (a loan in default is open while its tariff pays it down) and the treasury
## must hold all the crown owes on it.
static func repay_refusal(_repo: DataRepository, state: GameState, id: Variant) -> Dictionary:
	var loan := loan_of(state, int(id)) if ArmySplit.is_whole_count(id) else {}
	if loan.is_empty():
		return Msg.make("order.refused.no_such_loan", {"loan": str(id)})
	if BattleOrders.available_gold(state) < owed(loan):
		return Msg.make("order.refused.loan_short", {"gold": owed(loan)})
	return Msg.ok()

## The crown repays the loan in full: all it owes on it goes to the lender
## (__pay_lender), and the record goes. A loan repaid on its terms is
## remembered (settle_good); a loan in default was remembered at its default.
## The crown's treasury line is the order's own. Returns the record.
static func repay(repo: DataRepository, state: GameState, id: int) -> Dictionary:
	var loan := loan_of(state, id)
	__pay_lender(repo, state, String(loan["lender"]), owed(loan),
		Msg.make("loan.reason.repaid", {"lender": lender_word(repo, state, String(loan["lender"]))}))
	state.loans.erase(loan)
	if not bool(loan["defaulted"]):
		settle_good(repo, state, loan)
	return loan

## The lender remembers a loan repaid on its terms: a house's memory by
## loan_memory_repaid, a realm's standing by loan_standing_repaid, the
## guildmaster's opinion by loan_memory_repaid.
static func settle_good(repo: DataRepository, state: GameState, loan: Dictionary) -> void:
	var lender := String(loan["lender"])
	__remember(repo, state, lender, int(repo.bal("loan_memory_repaid")), int(repo.bal("loan_standing_repaid")),
		Msg.make("loan.reason.repaid", {"lender": lender_word(repo, state, lender)}))

## The lender remembers a default: a house's memory by loan_memory_default, a
## realm's standing by loan_standing_default, the guildmaster's opinion by
## loan_memory_default; and the crown's legitimacy moves by
## loan_default_legitimacy.
static func settle_bad(repo: DataRepository, state: GameState, loan: Dictionary) -> void:
	var lender := String(loan["lender"])
	var why := Msg.make("loan.reason.defaulted", {"lender": lender_word(repo, state, lender)})
	__remember(repo, state, lender, int(repo.bal("loan_memory_default")), int(repo.bal("loan_standing_default")), why)
	WorldLedger.apply(repo, state, "metrics.legitimacy", repo.bal("loan_default_legitimacy"), why, "loan:" + lender)

## What the crown owes the lender, whole gold: the repay of each of its open
## loans, or what is left of one after a default.
static func owed_to(state: GameState, lender: String) -> int:
	var sum := 0
	for loan: Dictionary in state.loans:
		if String(loan["lender"]) == lender:
			sum += owed(loan)
	return sum

## The loan a lender calls in before its term: the one the crown owes most on
## that is not in default (a loan in default is already taken from its
## security), the earliest made on a tie; {} for none.
static func to_call(state: GameState) -> Dictionary:
	var most := {}
	for loan: Dictionary in state.loans:
		if not bool(loan["defaulted"]) and (most.is_empty() or owed(loan) > owed(most)):
			most = loan
	return most

## A loan called in falls due today, by the rules of its term (__fall_due):
## `pays` false is a king who refuses, so nothing is paid and all of it is in
## default. Returns the treasury's lines.
static func call_in(repo: DataRepository, state: GameState, loan: Dictionary, pays: bool) -> Array[Change.OfMetric]:
	var lines: Array[Change.OfMetric] = []
	__fall_due(repo, state, loan, lines, pays)
	return lines

## Whether the lender would give the loan new terms: whoever would lend today
## (gift_permille).
static func renewable(repo: DataRepository, state: GameState, loan: Dictionary) -> bool:
	return not loan.is_empty() and gift_permille(repo, lender_regard(repo, state, String(loan["lender"]))) >= 0

## New terms for a loan, on the same security: a whole term from now, and the
## lender's gift at his regard today once more, on all the crown owes. No gold
## passes.
@warning_ignore("integer_division")  # whole gold, floored once
static func renew(repo: DataRepository, state: GameState, loan: Dictionary) -> void:
	var gift := gift_permille(repo, lender_regard(repo, state, String(loan["lender"])))
	loan["repay"] = owed(loan) * (1000 + gift) / 1000
	loan["due_tick"] = state.tick + int(repo.bal("loan_term_months"))
	loan["warned"] = 0

## What the crown owes on every open loan, whole gold.
static func owed_total(state: GameState) -> int:
	var sum := 0
	for loan: Dictionary in state.loans:
		sum += owed(loan)
	return sum

## The month's loans (§6.1, §8 step 5), settled after the crown's dues are in
## and before the ministers are paid, in id order:
## - two months and one month before its term, the lender writes
##   (MissiveWriter.loan_due), once each;
## - at its term the treasury pays what it holds of the repay, never below
##   zero, to the lender. Paid whole, the loan closes (settle_good). Short, it
##   defaults (settle_bad, MissiveWriter.loan_defaulted): a manor the crown
##   still holds passes to the house that lent on it (only a house takes a
##   manor) and the rest is struck out; a town's revenue stays pledged for
##   what is left;
## - a town's revenue in default pays the lender its month of revenue each
##   month, as far as the treasury holds and while the crown controls the
##   town, until nothing is left.
## Then the church: while the crown owes more than loan_church_months of
## `income`, the chaplain's opinion moves by loan_church_opinion. Returns the
## treasury's lines, for the month's report.
static func settle_month(repo: DataRepository, state: GameState, income: int) -> Array[Change.OfMetric]:
	var lines: Array[Change.OfMetric] = []
	for loan: Dictionary in state.loans.duplicate():
		var months := int(loan["due_tick"]) - state.tick
		if bool(loan["defaulted"]):
			__collect(repo, state, loan, lines)
		elif months <= 0:
			__fall_due(repo, state, loan, lines)
		elif months <= 2 and int(loan["warned"]) != months:
			loan["warned"] = months
			MissiveLog.add(repo, state, MissiveWriter.loan_due(repo, state, loan, months))
	var debt := owed_total(state)
	var chaplain := String(state.council.get("chaplain", ""))
	if debt > 0 and debt > int(repo.bal("loan_church_months")) * income and state.characters.has(chaplain):
		(state.characters[chaplain] as Character).change_opinion(int(repo.bal("loan_church_opinion")),
			Msg.make("opinion.reason.crown_in_debt", {"gold": debt}), state.tick)
	return lines

## The loan at its term: paid whole and closed, or defaulted on; `pays` false
## pays nothing.
static func __fall_due(repo: DataRepository, state: GameState, loan: Dictionary, lines: Array[Change.OfMetric],
		pays := true) -> void:
	var lender := String(loan["lender"])
	var word := lender_word(repo, state, lender)
	var due := int(loan["repay"])
	var paid := mini(due, __treasury(state)) if pays else 0
	var why := Msg.make("loan.reason.repaid", {"lender": word}) if paid == due \
		else Msg.make("loan.reason.paid_short", {"lender": word, "gold": paid})
	__take(repo, state, lender, paid, why, lines)
	if paid == due:
		state.loans.erase(loan)
		settle_good(repo, state, loan)
		return
	loan["defaulted"] = true
	loan["left"] = due - paid
	settle_bad(repo, state, loan)
	var security: Dictionary = loan["security"]
	var taken := {}
	if String(security["kind"]) == "manor":
		var cell := int(security["cell"])
		if lender_kind(repo, state, lender) == "house" and __crowns(repo, state, security) \
				and MapManors.set_owner(repo, state, cell, lender, Msg.make("manor.reason.loan_default", {"house": lender})):
			taken = {"manor": cell}
		state.loans.erase(loan)
	else:
		taken = {"tariff": String(security["burg"])}
	MissiveLog.add(repo, state, MissiveWriter.loan_defaulted(repo, state, loan, paid, taken))

## A month of a town's revenue in default: its month of revenue, as far as the treasury
## holds, to the lender; the loan closes when nothing is left.
static func __collect(repo: DataRepository, state: GameState, loan: Dictionary, lines: Array[Change.OfMetric]) -> void:
	var security: Dictionary = loan["security"]
	var revenue := revenue_of(repo, state, String(security["burg"])) if __crowns(repo, state, security) else 0
	var gold := mini(mini(int(loan["left"]), revenue), __treasury(state))
	var lender := String(loan["lender"])
	__take(repo, state, lender, gold, Msg.make("loan.reason.tariff_paid",
		{"lender": lender_word(repo, state, lender), "town": String(security["burg"]), "gold": gold}), lines)
	loan["left"] = int(loan["left"]) - gold
	if int(loan["left"]) <= 0:
		state.loans.erase(loan)

## Takes `gold` from the treasury for the lender, its line kept for the
## month's report.
static func __take(repo: DataRepository, state: GameState, lender: String, gold: int, why: Dictionary,
		lines: Array[Change.OfMetric]) -> void:
	if gold <= 0:
		return
	var line := WorldLedger.apply(repo, state, "metrics.treasury", -float(gold), why, "loan:" + lender)
	lines.append(Change.OfMetric.new("treasury", line.delta, why))
	__pay_lender(repo, state, lender, gold, why)

## The lender is paid `gold`: a house into its purse, with a "loan" line of its
## log; a realm into its treasury; the guilds' stock refills by the record
## shrinking or going.
static func __pay_lender(repo: DataRepository, state: GameState, lender: String, gold: int,
		why: Dictionary) -> void:
	if gold <= 0:
		return
	match lender_kind(repo, state, lender):
		"house":
			HouseContract.pay_in(repo, state, lender, gold)
			HouseContract.log_line(repo, state, lender, "loan", gold, why)
		"realm":
			WorldLedger.apply(repo, state, __treasury_path(lender), float(gold), why, "loan:" + lender)

static func __treasury(state: GameState) -> int:
	return maxi(int(state.metrics.get("treasury", 0.0)), 0)

static func __remember(repo: DataRepository, state: GameState, lender: String, memory: int, standing: int,
		why: Dictionary) -> void:
	match lender_kind(repo, state, lender):
		"house":
			HouseContract.ensure(repo, state)
			HouseContract.remember(repo, state, lender, memory, why)
		"guilds":
			if state.characters.has(ActionSystem.GUILDMASTER):
				(state.characters[ActionSystem.GUILDMASTER] as Character).change_opinion(memory, why, state.tick)
		"realm":
			ForeignCourts.move(repo, state, lender, standing, why)

## Whether the crown holds the security: a manor of the crown's; a town that
## stands in a manor, in a province the crown controls.
static func __crowns(repo: DataRepository, state: GameState, security: Dictionary) -> bool:
	match String(security.get("kind", "")):
		"manor":
			var cell := int(security["cell"])
			return MapManors.is_manor(repo, cell) and MapManors.is_crowns(repo, state, cell)
		"tariff":
			var cell := int(MapEconomy.burg_cells(repo).get(String(security["burg"]), -1))
			return cell >= 0 and MapManors.province_of(repo, cell, state) in MapManors.controlled_provinces(repo, state)
	return false

static func __treasury_path(kingdom: String) -> String:
	return "economy.kingdoms.%s.treasury" % kingdom

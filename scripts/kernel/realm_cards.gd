class_name RealmCards
extends RefCounted
## A realm's page in the LEFT column (docs/design/ECONOMY_SYSTEM.md §7, §9),
## the same shape as MapCards.house_card with kind "realm": fields of codes and
## messages, its orders each validated. A foreign realm's page says how it
## stands with the crown and offers a gift, a tribute and a loan from it; the
## player's own realm's page is the crown's credit: its open loans, the guilds'
## stock, the aids. Read only.

## A card's `realm_links` for its stance: {stance: kingdom} when the kingdom
## has a page (the player's own, or a foreign realm with a record), else {}.
static func links(repo: DataRepository, state: GameState, kingdom: String) -> Dictionary:
	return {"stance": kingdom} if has_page(repo, state, kingdom) else {}

static func has_page(repo: DataRepository, state: GameState, kingdom: String) -> bool:
	return state != null and (kingdom == repo.resolve_realm("player_realm") or state.realms.has(kingdom))

## The realm's page; {} for a kingdom without one.
static func card(repo: DataRepository, state: GameState, kingdom: String) -> Dictionary:
	if not has_page(repo, state, kingdom):
		return {}
	var own := kingdom == repo.resolve_realm("player_realm")
	var page := __own_page(repo, state) if own else __foreign_page(repo, state, kingdom)
	var system := ActionSystem.new(repo)
	for a: Dictionary in page["actions"]:
		a["error"] = system.validate(ActionRequest.make(String(a["action_code"]), a["params"]), state)
	var k: Dictionary = repo.kingdoms.get(kingdom, {})
	var title := String(k.get("full_name", k.get("label", kingdom)))
	return {"kind": "realm", "code": kingdom, "title": title, "subtitle": "",
		"kingdom_code": kingdom, "initial": title.substr(0, 1),
		"fields": page["fields"], "actions": page["actions"], "known": "full",
		"ask": Msg.make("card.ask.what_known", {"name": title})}

## A foreign realm: its standing and band, this month's toll on the crown's
## trade with it (MarketSystem.routes), its treasury as a word (the figure is
## the engine's), what the crown owes it, the tribute set and what a tribute
## buys (ForeignCourts.tribute_buys, when it says anything); its orders a gift
## of one month of its income, a tribute of tribute_default_permille of that
## for tribute_default_months (or the end of the one set), and a loan.
@warning_ignore("integer_division")  # whole gold, floored once
static func __foreign_page(repo: DataRepository, state: GameState, kingdom: String) -> Dictionary:
	var toll: Variant = Msg.make("card.none")
	for r: Dictionary in MarketSystem.routes(repo, state):
		if String(r["kingdom"]) == kingdom:
			toll = Msg.make("card.gold", {"gold": MapRegiments.grouped(int(r["toll"]))})
	var t: Dictionary = state.realms[kingdom]["tribute"]
	var fields: Array = [
		["standing", MapCards.signed(ForeignCourts.standing(state, kingdom))],
		["band", Intel.stance_word(Intel.stance_of(repo, state, kingdom))],
		["toll", toll],
		["treasury", Intel.wealth_word(repo, Intel.kingdom_wealth_tier(repo, state, kingdom))],
		["you_owe", __gold(CrownLoans.owed_to(state, kingdom))],
		["tribute", Msg.make("card.realm.tribute", {"gold": MapRegiments.grouped(int(t["gold"])),
			"n": int(t["months_left"])}) if not t.is_empty() else Msg.make("card.none")]]
	var buys := ForeignCourts.tribute_buys(repo, state, kingdom)
	if not Msg.is_ok(buys):
		fields.append(["tribute_buys", buys])
	var income := ForeignCourts.month_income(repo, state, kingdom)
	var each := income * int(repo.bal("tribute_default_permille")) / 1000
	var months := int(repo.bal("tribute_default_months"))
	var tribute := {"action_code": "TRIBUTE_SET", "params": {"kingdom": kingdom, "gold": each, "months": months},
		"label": Msg.make("card.order.tribute_set", {"gold": MapRegiments.grouped(each), "n": months})}
	if not t.is_empty():
		tribute = {"action_code": "TRIBUTE_SET", "params": {"kingdom": kingdom, "gold": 0, "months": 0},
			"label": Msg.make("card.order.tribute_end")}
	var actions: Array = [
		{"action_code": "REALM_GIFT", "params": {"kingdom": kingdom, "gold": income},
			"label": Msg.make("card.order.realm_gift", {"gold": MapRegiments.grouped(income)})},
		tribute, borrow_action(repo, state, kingdom)]
	return {"fields": fields, "actions": actions}

## The crown's own realm: what it owes in all, each open loan a row (its
## lender, what is owed, its term, its security), what the guilds can still
## lend; its orders a loan from the guilds, the aids of the knighting and of
## no custom, and the repayment of each open loan.
static func __own_page(repo: DataRepository, state: GameState) -> Dictionary:
	var fields: Array = [["owed", __gold(CrownLoans.owed_total(state))]]
	var actions: Array = [borrow_action(repo, state, CrownLoans.GUILDS)]
	for occasion: String in ["knight", "other"]:
		actions.append({"action_code": "AID_ASK", "params": {"occasion": occasion},
			"label": Msg.make("card.order.aid_ask", {"occasion": HouseContract.aid_occasion_word(occasion)})})
	for loan: Dictionary in state.loans:
		fields.append(["loan", Msg.make("card.realm.loan", {
			"lender": CrownLoans.lender_word(repo, state, String(loan["lender"])),
			"gold": MapRegiments.grouped(CrownLoans.owed(loan)), "date": Calendar.date(int(loan["due_tick"])),
			"security": MissiveWriter.security_said(loan["security"])})])
		actions.append(repay_action(loan))
	fields.append(["guild_stock", __gold(CrownLoans.can_lend(repo, state, CrownLoans.GUILDS))])
	return {"fields": fields, "actions": actions}

## The order to borrow from the lender: all it can lend, capped to the worth
## of the security offered: CrownLoans.default_security for that sum, else the
## most valuable one it would take. With no security at all the order names
## none, and its validation says why.
static func borrow_action(repo: DataRepository, state: GameState, lender: String) -> Dictionary:
	var gold := CrownLoans.can_lend(repo, state, lender)
	var security := CrownLoans.default_security(repo, state, lender, gold)
	if security.is_empty():
		var best := {}
		for e: Dictionary in CrownLoans.securities(repo, state, lender):
			if best.is_empty() or int(e["worth"]) > int(best["worth"]):
				best = e
		if not best.is_empty():
			security = best["security"]
			gold = mini(gold, int(best["worth"]))
	return {"action_code": "LOAN_BORROW", "params": {"lender": lender, "gold": gold, "security": security},
		"label": Msg.make("card.order.loan_borrow", {"gold": MapRegiments.grouped(gold)}) if gold > 0 else Msg.make("card.order.loan_borrow_none")}

## The order to repay the loan, all the crown owes on it.
static func repay_action(loan: Dictionary) -> Dictionary:
	return {"action_code": "LOAN_REPAY", "params": {"loan": int(loan["id"])},
		"label": Msg.make("card.order.loan_repay", {"gold": MapRegiments.grouped(CrownLoans.owed(loan))})}

## The lender's open loan of least id, {} for none.
static func oldest_loan(state: GameState, lender: String) -> Dictionary:
	var oldest := {}
	for loan: Dictionary in state.loans:
		if String(loan["lender"]) == lender and (oldest.is_empty() or int(loan["id"]) < int(oldest["id"])):
			oldest = loan
	return oldest

static func __gold(gold: int) -> Dictionary:
	return Msg.make("card.gold", {"gold": MapRegiments.grouped(gold)})

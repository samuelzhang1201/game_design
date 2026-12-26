class_name RealmCards
extends RefCounted
## A realm's page in the LEFT column (docs/design/ECONOMY_SYSTEM.md §7, §9),
## a FactCard of kind "realm", its orders each validated. A foreign realm's page says how it
## stands with the crown and offers a gift, a tribute and a loan from it; the
## player's own realm's page is the crown's credit: its open loans, the guilds'
## stock, the aids; and whom the king holds. Read only.

## The page of a kingdom, for the value that names it (a card's stance): the
## player's own, or a foreign realm with a record; null for one without a page.
static func page_of(repo: DataRepository, state: GameState, kingdom: String) -> MapTarget:
	return MapTarget.realm(kingdom) if has_page(repo, state, kingdom) else null

static func has_page(repo: DataRepository, state: GameState, kingdom: String) -> bool:
	return state != null and (kingdom == repo.resolve_realm("player_realm") or state.realms.has(kingdom))

## The realm's page; null for a kingdom without one.
static func card(repo: DataRepository, state: GameState, kingdom: String) -> FactCard:
	if not has_page(repo, state, kingdom):
		return null
	var page := FactCard.new("realm", kingdom, MapObjects.realm_title(repo, kingdom), kingdom, repo.realm_label(kingdom))
	page.ask = Msg.make("card.ask.what_known", {"name": page.title})
	if kingdom == repo.resolve_realm("player_realm"):
		__fill_own(page, repo, state)
	else:
		__fill_foreign(page, repo, state)
	ActionSystem.check_offers(page.actions, repo, state)
	return page

## A foreign realm: its standing and band, this month's toll on the crown's
## trade with it (MarketSystem.routes), its treasury as a word (the figure is
## the engine's), what the crown owes it, the tribute set and what a tribute
## buys (ForeignCourts.tribute_buys, when it says anything); its orders a gift
## of one month of its income, a tribute of tribute_default_permille of that
## for tribute_default_months (or the end of the one set), and a loan.
@warning_ignore("integer_division")  # whole gold, floored once
static func __fill_foreign(page: FactCard, repo: DataRepository, state: GameState) -> void:
	var kingdom := page.code
	var toll: Variant = Msg.make("card.none")
	for r: Dictionary in MarketSystem.routes(repo, state):
		if String(r["kingdom"]) == kingdom:
			toll = Msg.make("card.gold", {"gold": Msg.grouped(int(r["toll"]))})
	var t := ForeignRealm.of(state, kingdom).tribute
	page.say("standing", MapCards.signed(ForeignCourts.standing(state, kingdom)))
	page.say("band", Intel.stance_word(ForeignCourts.stance_of(repo, state, kingdom)))
	page.say("toll", toll)
	page.say("treasury", Intel.wealth_word(repo, Intel.kingdom_wealth_tier(repo, state, kingdom)))
	page.say("you_owe", __gold(CrownLoans.owed_to(state, kingdom)))
	page.say("tribute", Msg.make("card.realm.tribute", {"gold": Msg.grouped(t.gold),
		"n": t.months_left}) if t != null else Msg.make("card.none"))
	var buys := ForeignCourts.tribute_buys(repo, state, kingdom)
	if not Msg.is_ok(buys):
		page.say("tribute_buys", buys)
	var income := ForeignCourts.month_income(repo, state, kingdom)
	var each := income * int(repo.bal("tribute_default_permille")) / 1000
	var months := int(repo.bal("tribute_default_months"))
	var tribute := OrderOffer.make("TRIBUTE_SET", {"kingdom": kingdom, "gold": each, "months": months},
		Msg.make("card.order.tribute_set", {"gold": Msg.grouped(each), "n": months}))
	if t != null:
		tribute = OrderOffer.make("TRIBUTE_SET", {"kingdom": kingdom, "gold": 0, "months": 0},
			Msg.make("card.order.tribute_end"))
	page.actions = [
		OrderOffer.make("REALM_GIFT", {"kingdom": kingdom, "gold": income},
			Msg.make("card.order.realm_gift", {"gold": Msg.grouped(income)})),
		tribute, borrow_action(repo, state, kingdom)]

## The crown's own realm: what it owes in all, each open loan a row (its
## lender, what is owed, its term, its security), what the guilds can still
## lend; its orders the gifts of the king's own gold (gift_actions), the relief for the people, a loan from the guilds, the aids of the knighting and of
## no custom, and the repayment of each open loan. Last, everybody in the king's cells, each leading
## to their own page: the one place to find a prisoner who has no house.
static func __fill_own(page: FactCard, repo: DataRepository, state: GameState) -> void:
	page.say("owed", __gold(CrownLoans.owed_total(state)))
	page.actions = gift_actions(repo, state)
	page.actions.append(OrderOffer.make("ROYAL_RELIEF", {}, Msg.make("card.order.relief", {
		"gold": Msg.grouped(int(repo.bal("relief_gold"))), "points_signed": int(repo.bal("relief_contentment")),
		"months": repo.actions["ROYAL_RELIEF"].cooldown_ticks})))
	page.actions.append(borrow_action(repo, state, CrownLoans.GUILDS))
	for occasion: String in ["knight", "other"]:
		var asks := {"occasion": HouseContract.aid_occasion_word(occasion)}
		var words := Msg.make("card.order.aid_ask", asks) if occasion != "other" \
			else Msg.make("card.order.aid_ask_outside", asks.merged({"points_signed": HouseContract.aid_price(repo, state)}))
		page.actions.append(OrderOffer.make("AID_ASK", {"occasion": occasion}, words))
	for loan in state.loans:
		page.say("loan", Msg.make("card.realm.loan", {
			"lender": CrownLoans.lender_word(repo, state, loan.to),
			"gold": Msg.grouped(loan.owed()), "date": Calendar.date(loan.due_tick),
			"security": RealmLetters.security_said(loan.security)}))
		page.actions.append(repay_action(loan))
	page.say("guild_stock", __gold(CrownLoans.can_lend(repo, state, CrownLoans.GUILDS)))
	for who in Punishments.in_cells(state):
		page.say("in_cells", Msg.person(who), MapTarget.person(who))

## The gifts of the king's own gold to the treasury: a step of own_gold_gift_step, and all he has. An
## empty purse still shows the step, and its validation says why.
static func gift_actions(repo: DataRepository, state: GameState) -> Array[OrderOffer]:
	var have := int(state.metrics["lord_gold"])
	var step := int(repo.bal("own_gold_gift_step"))
	var gifts: Array[int] = [step]
	if have > 0 and have < step:
		gifts = [have]
	elif have > step:
		gifts.append(have)
	var out: Array[OrderOffer] = []
	for gold in gifts:
		out.append(OrderOffer.make("TREASURY_GIFT", {"gold": gold},
			Msg.make("card.order.own_gold", {"gold": Msg.grouped(gold), "house": MapManors.crown(state)})))
	return out

## The order to borrow from the lender: all it can lend, capped to the worth
## of the security offered: CrownLoans.default_security for that sum, else the
## most valuable one it would take. With no security at all the order names
## none, and its validation says why.
static func borrow_action(repo: DataRepository, state: GameState, lender: String) -> OrderOffer:
	var gold := CrownLoans.can_lend(repo, state, lender)
	var security := CrownLoans.default_security(repo, state, lender, gold)
	if security.is_empty():
		var best: CrownLoans.Pledge = null
		for e in CrownLoans.securities(repo, state, lender):
			if best == null or e.worth > best.worth:
				best = e
		if best != null:
			security = best.security.words()
			gold = mini(gold, best.worth)
	return OrderOffer.make("LOAN_BORROW", {"lender": lender, "gold": gold, "security": security},
		Msg.make("card.order.loan_borrow", {"gold": Msg.grouped(gold)}) if gold > 0 else Msg.make("card.order.loan_borrow_none"))

## The order to repay the loan, all the crown owes on it.
static func repay_action(loan: CrownLoan) -> OrderOffer:
	return OrderOffer.make("LOAN_REPAY", {"loan": loan.id},
		Msg.make("card.order.loan_repay", {"gold": Msg.grouped(loan.owed())}))

## The lender's open loan of least id, null for none.
static func oldest_loan(state: GameState, lender: String) -> CrownLoan:
	var oldest: CrownLoan = null
	for loan in state.loans:
		if loan.to == lender and (oldest == null or loan.id < oldest.id):
			oldest = loan
	return oldest

static func __gold(gold: int) -> Dictionary:
	return Msg.make("card.gold", {"gold": Msg.grouped(gold)})

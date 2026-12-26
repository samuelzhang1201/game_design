class_name RealmLetters
extends RefCounted
## The letters of the realm's own affairs: a decree sent and how far it reached, a faction's stage, a
## loan's term and its default, a plot found. LawDecrees, FactionSystem, CrownLoans and ForeignCourts file them.


## The chancery's letter as a decree is sealed: the law, its value and how
## many couriers carry it (`last_days`, when known: the longest ride).
static func law_decree(repo: DataRepository, state: GameState, law: String, couriers: int,
		last_days: int = -1) -> Missive:
	var value := LawSystem.decreed(repo, state, law)
	var facts: Array[Missive.Fact] = [Missive.Said.new("decree", Msg.make("letter.label.decree"), __law_said(repo, law, value)),
		Missive.Exact.new("couriers", Msg.make("letter.label.couriers"), couriers)]
	if last_days >= 0:
		facts.append(Missive.Exact.new("last_days", Msg.make("letter.label.last_days"), last_days))
	return Missive.new("law", "truth", state.absolute_day(), MapManors.home_target(repo, state),
		Msg.make("letter.title.decree_sent", {"law_label": law}), facts)


## The chancery's letter when the decree's last courier is home or lost:
## "reached X of Y places in N days", and the places it has not (`not_reached`, their labels).
static func law_reach(repo: DataRepository, state: GameState, law: String, reached: int, total: int,
		days: int, not_reached: Array[String]) -> Missive:
	var value := LawSystem.decreed(repo, state, law)
	var facts: Array[Missive.Fact] = [Missive.Said.new("decree", Msg.make("letter.label.decree"), __law_said(repo, law, value)),
		Missive.Exact.new("reached", Msg.make("letter.label.reached"), reached),
		Missive.Exact.new("total", Msg.make("letter.label.total"), total),
		Missive.Exact.new("days", Msg.make("letter.label.days"), days)]
	if not not_reached.is_empty():
		facts.append(Missive.Said.new("not_reached", Msg.make("letter.label.not_reached"), Msg.make("letter.places", {"items": not_reached})))
	var title := Msg.make("letter.title.decree_in_force", {"law_label": law})
	if reached < total:
		title = Msg.make("letter.title.decree_reached", {"reached": reached, "total": total, "law_label": law})
	return Missive.new("law", "truth", state.absolute_day(), MapManors.home_target(repo, state), title, facts)


## The master of works' letter on the day a wall the crown paid for stands (TownWalls).
static func wall_stands(state: GameState, town: String) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("wall", Msg.make("letter.label.wall_stands"), Msg.make("letter.text.wall_stands", {"town": town}))]
	return Missive.new("wall", "truth", state.absolute_day(), MapTarget.burg(town),
		Msg.make("letter.title.wall_stands", {"town": town}), facts)


## "<law>: <value>", as a message (the letter's screen words it).
static func __law_said(_repo: DataRepository, law: String, value: String) -> Dictionary:
	return Msg.make("law.said", {"law_label": law, "value_word": value})


## A faction's stage (FactionSystem): where it stands, those of its members the king
## can see, what each of their houses keeps from the crown, and, where it may go further, how it does and from when. About the faction.
static func faction_stage(repo: DataRepository, state: GameState, faction: String) -> Missive:
	var f := state.factions[faction]
	var seen: Array = f.member_ids().filter(func(who: String) -> bool: return not f.members[who].hidden)
	var facts: Array[Missive.Fact] = [Missive.Said.new("stage", Msg.make("letter.label.faction_stage"), repo.faction_stages[f.stage].named()),
		Missive.Said.new("members", Msg.make("letter.label.faction_members"), Msg.make("words.items",
			{"items": seen.map(func(who: String) -> Dictionary: return Msg.make("letter.text.faction_member", {"character": who}))}))]
	var obstructing := FactionSystem.obstructing(repo, state)
	for family in obstructing:
		var how := obstructing[family]
		@warning_ignore("integer_division")  # whole per cent
		var said := {"percent": how.dues_withheld_permille / 10}
		facts.append(Missive.Said.new("obstructs@" + family, Msg.make("letter.label.faction_obstructs", {"house": family}),
			Msg.make("letter.text.faction_lays_aside" if how.lays_decrees_aside else "letter.text.faction_slow", said)))
	var next := FactionSystem.next_known(repo, state, faction)
	if not next.is_empty():
		facts.append(Missive.Said.new("next", Msg.make("letter.label.faction_next"), next))
	return Missive.new("faction", "truth", state.absolute_day(), MapTarget.faction(faction),
		Msg.make("letter.title.faction", {"faction": repo.factions[faction].named()}), facts)


## How the revolt ended and why (Revolts.end). About the faction.
static func revolt_over(repo: DataRepository, state: GameState) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("verdict", Msg.make("letter.label.revolt_over"), Msg.make("letter.text.revolt_" + state.revolt.verdict)),
		Missive.Said.new("reason", Msg.make("letter.label.revolt_why"), state.revolt.reason)]
	return Missive.new("faction", "truth", state.absolute_day(), MapTarget.faction(state.revolt.faction),
		Msg.make("letter.title.revolt_over", {"faction": repo.factions[state.revolt.faction].named()}), facts)


## The realm waits `days` more for the king to have a success against the rebels, and what would be one
## (RevoltClock). About the faction.
static func revolt_drags_on(repo: DataRepository, state: GameState, days: int) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("until", Msg.make("letter.label.revolt_until"), Calendar.date_of_day(state.absolute_day() + days)),
		Missive.Said.new("needs", Msg.make("letter.label.revolt_needs"), Msg.make("letter.text.revolt_needs"))]
	return Missive.new("faction", "truth", state.absolute_day(), MapTarget.faction(state.revolt.faction),
		Msg.make("letter.title.revolt_drags_on", {"faction": repo.factions[state.revolt.faction].named()}), facts)


## The king lets `who` go, whom he held against a `faction` that is no more (RevoltHostage). About the faction.
static func kin_let_go(repo: DataRepository, state: GameState, faction: String, who: String) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("let_go", Msg.make("letter.label.kin_let_go"), Msg.make("letter.text.kin_let_go", {"character": who}))]
	return Missive.new("faction", "truth", state.absolute_day(), MapTarget.faction(faction),
		Msg.make("letter.title.kin_let_go", {"character": who}), facts)


## The king's regiments that stand `beside` rebels on the day they rise (Revolts): those that `parted`
## from them, and to which day those rebels let them go, and those that still stand there.
static func beside_rebels(repo: DataRepository, state: GameState, beside: Array, parted: Array[String], until: int) -> Array[Missive.Fact]:
	var said := func(codes: Array) -> Array:
		return codes.map(func(code: String) -> Dictionary: return Msg.make("letter.text.regiment_at", {"regiment": code,
			"place": MapManors.place_label(repo, state, MapCoords.metres_to_pack(repo, state.regiments[code].at()))}))
	var out: Array[Missive.Fact] = []
	if not parted.is_empty():
		out.append(Missive.Said.new("beside_parted", Msg.make("letter.label.beside_parted"),
			Msg.make("letter.text.beside_parted", {"items": said.call(parted), "date": Calendar.date_of_day(until)})))
	var still := beside.filter(func(code: String) -> bool: return not code in parted)
	if not still.is_empty():
		out.append(Missive.Said.new("beside_still", Msg.make("letter.label.beside_still"),
			Msg.make("letter.text.beside_still", {"items": said.call(still)})))
	return out


## The lender's letter `months` before a loan's term (CrownLoans.settle_month):
## what the crown owes, the day it is due, the months to it and the security. It offers the
## repayment. About a house's province, else the realm's home province.
static func loan_due(repo: DataRepository, state: GameState, loan: CrownLoan, months: int) -> Missive:
	var lender := loan.to
	var word := CrownLoans.lender_word(repo, state, lender)
	var gold := loan.owed()
	var facts: Array[Missive.Fact] = [Missive.Exact.new("owed", Msg.make("letter.label.loan_owed"), gold),
		Missive.Said.new("due", Msg.make("letter.label.loan_due_date"), Calendar.date(loan.due_tick)),
		Missive.Exact.new("months", Msg.make("letter.label.loan_months_left"), months),
		Missive.Said.new("security", Msg.make("letter.label.loan_security"), security_said(loan.security))]
	var actions: Array[OrderOffer] = [OrderOffer.make("LOAN_REPAY", {"loan": loan.id},
		Msg.make("letter.order.loan_repay", {"gold": gold}))]
	return Missive.new("loan", "truth", state.absolute_day(), __lender_subject(repo, state, lender),
		Msg.make("letter.title.loan_due", {"lender": word}), facts, actions)


## The lender's letter as a loan defaults (CrownLoans.settle_month): what the
## crown paid at the term, what it still owes on a tariff (a manor's default
## strikes the rest out) and what was `taken` for it, null for nothing.
static func loan_defaulted(repo: DataRepository, state: GameState, loan: CrownLoan, paid: int,
		taken: CrownLoan.Security) -> Missive:
	var lender := loan.to
	var said := Msg.make("letter.loan.taken_nothing")
	if taken != null:
		said = Msg.make("letter.loan.taken_manor", {"manor": taken.cell}) if taken.kind == CrownLoan.Security.MANOR \
			else Msg.make("letter.loan.taken_tariff", {"town": taken.burg})
	var facts: Array[Missive.Fact] = [Missive.Exact.new("paid", Msg.make("letter.label.loan_paid"), paid)]
	if loan.security.kind == CrownLoan.Security.TARIFF:
		facts.append(Missive.Exact.new("left", Msg.make("letter.label.loan_left"), loan.repay - paid))
	facts.append(Missive.Said.new("taken", Msg.make("letter.label.loan_taken"), said))
	return Missive.new("loan", "truth", state.absolute_day(), __lender_subject(repo, state, lender),
		Msg.make("letter.title.loan_defaulted", {"lender": CrownLoans.lender_word(repo, state, lender)}), facts)


## A loan's security as a letter names it.
static func security_said(security: CrownLoan.Security) -> Dictionary:
	if security.kind == CrownLoan.Security.MANOR:
		return Msg.make("letter.loan.security_manor", {"manor": security.cell})
	return Msg.make("letter.loan.security_tariff", {"town": security.burg})


## A house lender's province; any other lender's, the realm's home province.
static func __lender_subject(repo: DataRepository, state: GameState, lender: String) -> MapTarget:
	if CrownLoans.lender_kind(repo, state, lender) == "house":
		return house_subject(repo, state, lender)
	return MapManors.home_target(repo, state)


## The spymaster's letter as he learns a hostile realm paid a house
## (ForeignCourts.settle_month): who paid, who was paid and how much.
static func plot_found(repo: DataRepository, state: GameState, kingdom: String, family: String,
		gold: int) -> Missive:
	var facts: Array[Missive.Fact] = [Missive.Said.new("paid", Msg.make("letter.label.plot_paid"),
			Msg.make("letter.plot.paid_house", {"house": family})),
		Missive.Exact.new("gold", Msg.make("letter.label.plot_gold"), gold)]
	return Missive.new("plot", "truth", state.absolute_day(), house_subject(repo, state, family),
		Msg.make("letter.title.plot_found", {"kingdom": kingdom}), facts)


## What a house's letter is about: its province (house_province) at its centre.
static func house_subject(repo: DataRepository, state: GameState, family: String) -> MapTarget:
	return MapManors.province_target(repo, house_province(repo, state, family))


## The first (sorted) province of the realm the house controls, else the first
## (sorted) that carries its name.
static func house_province(repo: DataRepository, state: GameState, family: String) -> String:
	var held := HouseContract.provinces_of(repo, state, family)
	if not held.is_empty():
		return String(held[0])
	var codes: Array = repo.provinces.keys()
	codes.sort()
	for code: String in codes:
		if MapManors.house_name_of(repo, code) == family:
			return String(code)
	return ""

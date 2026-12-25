class_name MissiveWriter
extends RefCounted
## The kernel's letters: a courier's delivery receipt
## (ground truth — the crown's own orders received and the regiment's state
## that day, exact), the steward's
## monthly report on the provinces the crown controls (ground truth, exact)
## and the letters on dues, pay, loans, plots and the houses,
## the marshal's supply dispatch and month,
## a decree's two letters, the battle report, and the scouts', contact and
## host-news letters.
## Builds missives; MissiveLog files them.

## The day's event of a town's militia gone home (TownMilitia.stand_down).
const MILITIA_HOME := "militia_stood_down"

static func receipt(repo: DataRepository, state: GameState, code: String, said: Array) -> Missive:
	var reg := Units.row(repo, code, state)
	var label := reg.label if reg != null else code
	var at := ArmyRoute.position_of(repo, state, reg) if reg != null else Vector2.ZERO
	var st := Units.record_or_start(repo, state, code)
	# a line an order: the first keyed `orders`, the next `orders_2`, …
	var facts: Array[Missive.Fact] = []
	for t: Variant in said:   # a sentence, or a message the letter's screen words
		if not Msg.is_ok(t):
			facts.append(Missive.Said.new("orders" if facts.is_empty() else "orders_%d" % (facts.size() + 1),
				Msg.make("letter.label.orders"), t))
	if st != null:
		facts.append(Missive.Exact.new("morale", Msg.make("letter.label.morale"), st.morale))
		facts.append(Missive.Exact.new("supplies", Msg.make("letter.label.supplies"), st.supplies))
		facts.append(Missive.Exact.new("wounded", Msg.make("letter.label.wounded"), ArmySystem.wounded_count(repo, state, code)))
		facts.append(Missive.Said.new("ground", Msg.make("letter.label.ground"), ArmyTerrain.word(ArmyTerrain.terrain_of(repo, reg, state))))
		facts.append(Missive.Said.new("weather", Msg.make("letter.label.weather"),
			Weather.label_of(repo, Weather.at(repo, state, at, state.absolute_day()))))
	# the crown's own orders received: ground truth
	return Missive.new("receipt", "truth", state.absolute_day(),
		MapTarget.regiment(code).placed(at), Msg.make("letter.title.receipt", {"regiment": code}), facts)


## A regiment's letter that its march after a foe has ended, and why (`said`, ArmyAttack.follow_day).
static func attack_ended(repo: DataRepository, state: GameState, said: Dictionary) -> Missive:
	var code := String(said["params"]["regiment"])
	var letter := receipt(repo, state, code, [said])
	letter.title = Msg.make("letter.title.attack_ended", {"regiment": code})
	letter.facts[0].label = Msg.make("letter.label.report")
	return letter


## A receipt's line for one order carried out: what the column now does.
static func order_said(repo: DataRepository, state: GameState, order: CourierOrder) -> Dictionary:
	match order.action_code:
		"ARMY_MARCH":
			var march := order as CourierOrder.March
			if march.foe != "":
				return Msg.make("letter.order.attack", {"foe": ArmyAttack.name_of(repo, state, march.foe)})
			return Msg.make("letter.order.march")
		"ARMY_SEAT":
			return Msg.make("letter.order.seat")
		"ARMY_STANCE":
			var stance := order as CourierOrder.Stance
			var label: Variant = BattleSystem.stance_label(repo, stance.stance)
			if stance.facing >= 0:
				return Msg.make("letter.order.stance_facing_arrival" if stance.on_arrival else "letter.order.stance_facing",
					{"stance_label": label, "compass": WarFront.compass_words(stance.facing)})
			return Msg.make("letter.order.stance", {"stance_label": label})
		"SUPPLY_POINT_SET":
			var supply := order as CourierOrder.Supply
			return Msg.make("letter.order.supply_from", {"town": supply.town, "times": "%.1f" % (float(supply.rate) / 1000.0)})
		"SUPPLY_POINT_CLEAR":
			return Msg.make("letter.order.supply_withdrawn")
		"SUPPLY_CARRY_SET":
			return Msg.make("letter.order.carry", {"days": (order as CourierOrder.Carry).days})
	return Msg.make("letter.order.stand")


## The settled month's report: each controlled province's tax, goods and
## people, their totals, and the change in tax against the last report.
static func monthly(repo: DataRepository, state: GameState, tick: int) -> Missive:
	var facts: Array[Missive.Fact] = []
	var total := 0
	for code: String in MapManors.controlled_provinces(repo, state):
		var p := RealmEconomy.province(repo, state, code)
		var label := repo.province_label(code)
		var people := RealmEconomy.figure(repo, state, "economy.provinces.%s.rural_population" % code) \
			+ RealmEconomy.figure(repo, state, "economy.provinces.%s.urban_population" % code)
		total += p.tax
		facts.append(Missive.Exact.new("tax@" + code, Msg.make("letter.label.province_tax", {"province": code}), p.tax))
		facts.append(Missive.Exact.new("strategic@" + code, Msg.make("letter.label.province_strategic", {"province": code}), p.strategic))
		facts.append(Missive.Exact.new("civil@" + code, Msg.make("letter.label.province_civil", {"province": code}), p.civil))
		facts.append(Missive.Exact.new("people@" + code, Msg.make("letter.label.province_people", {"province": code}), people))
	facts.push_front(Missive.Exact.new("tax_total", Msg.make("letter.label.tax_total"), total))
	var last := _last_total(state)
	if last >= 0:
		facts.insert(1, Missive.Said.new("tax_change", Msg.make("letter.label.tax_change"), Msg.make("letter.gold_change", {"gold_signed": total - last})))
	var home := MapManors.home_province(repo, state)
	return Missive.new("monthly", "truth", state.absolute_day(),
		MapTarget.province(home).on_map(repo),
		# Titled by the MONTH, not just the season —
		# three months a season would share "Steward's report — Spring, Year 1".
		Msg.make("letter.title.monthly", {"season": Calendar.season_name(tick), "month": Calendar.MONTH_ORDINALS[Calendar.month_ordinal_in_season(tick) - 1], "year": Calendar.year_of(tick)}), facts)


## The houses that began to withhold their dues this month, one letter: for
## each, what it withheld, its regard of the crown and its purse, all exact.
static func dues_withheld(repo: DataRepository, state: GameState, families: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var province := ""
	for family: String in families:
		var withheld := 0
		for entry in HouseBook.of(state, family).log:
			if entry.kind == HouseBook.DUES:
				withheld = int(entry.delta)
		var house := {"house": family}
		facts.append(Missive.Exact.new("withheld@" + family, Msg.make("letter.label.house_withheld", house), withheld))
		facts.append(Missive.Exact.new("regard@" + family, Msg.make("letter.label.house_regard", house), HouseContract.regard(repo, state, family)))
		facts.append(Missive.Exact.new("purse@" + family, Msg.make("letter.label.house_purse", house), HouseContract.purse_of(state, family)))
		if province == "":
			province = house_province(repo, state, family)
	return Missive.new("dues", "truth", state.absolute_day(),
		MapTarget.province(province).on_map(repo),
		Msg.make("letter.title.dues"), facts)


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


## The page of the king's bond (Bond writes its lines), about the realm's home province.
static func bond(repo: DataRepository, state: GameState, facts: Array[Missive.Fact]) -> Missive:
	return Missive.new("bond", "truth", state.absolute_day(), _law_subject(repo, state), Msg.make("letter.title.bond"), facts)


## Two at court have become rivals or friends (CourtTies), with what brought it about, as each
## of them sees it where they see it differently. About the LEDGER's people.
static func court_tie(state: GameState, pair: CourtTies.Pair) -> Missive:
	var who := {"character": pair.one, "character_to": pair.other}
	var facts: Array[Missive.Fact] = []
	if pair.ones_reason == pair.others_reason:
		facts.append(Missive.Said.new("why", Msg.make("letter.label.tie_why"), pair.ones_reason))
	else:
		facts.append(Missive.Said.new("one", Msg.make("letter.label.tie_side", {"character": pair.one}), pair.ones_reason))
		facts.append(Missive.Said.new("other", Msg.make("letter.label.tie_side", {"character": pair.other}), pair.others_reason))
	return Missive.new("court", "truth", state.absolute_day(), MapTarget.ledger("character"),
		Msg.make("letter.title.rivals" if pair.kind == Tie.RIVAL else "letter.title.friends", who), facts)


## Two ministers have fallen out over what the king did (CouncilDebates): who speaks for it, who
## against, and what it is about to them. Its orders are the king's three answers, while the
## debate stands (MissiveLog.orders_of). About the LEDGER's people.
static func council_debate(debate: CouncilDebate) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("over", Msg.make("letter.label.debate_over"), debate.label),
		Missive.Said.new("favours", Msg.make("letter.label.debate_favours"), Msg.make("letter.text.person", {"character": debate.favours})),
		Missive.Said.new("opposes", Msg.make("letter.label.debate_opposes"), Msg.make("letter.text.person", {"character": debate.opposes})),
		Missive.Said.new("axis", Msg.make("letter.label.debate_axis"), Msg.make("letter.text.debate_axis", {"axis": debate.axis}))]
	return Missive.new("debate", "truth", debate.since_day, MapTarget.ledger("character"),
		Msg.make("letter.title.debate", {"character": debate.favours, "character_to": debate.opposes}), facts)


## The marshal's letter while the crown owes its men pay (ArmyPay.settle_arrears):
## the gold owed, the regiments owed it and, when given, the day the houses
## take theirs home (`home_day`, a date). About the realm's home province.
static func pay_missed(repo: DataRepository, state: GameState, owed: int, regiments: int,
		home_day: Dictionary) -> Missive:
	var facts: Array[Missive.Fact] = [Missive.Exact.new("owed", Msg.make("letter.label.pay_owed"), owed),
		Missive.Exact.new("regiments", Msg.make("letter.label.pay_regiments"), regiments)]
	if not home_day.is_empty():
		facts.append(Missive.Said.new("home_day", Msg.make("letter.label.pay_home_day"), home_day))
	return Missive.new("pay_missed", "truth", state.absolute_day(), _law_subject(repo, state),
		Msg.make("letter.title.pay_missed"), facts)

## The marshal's letter as a levy ends unfinished (RecruitmentSystem): the
## regiment and why, the men gone home (`home`), the price of the gear
## (`gear`) and whether the stores have it (`kept`), and the gold that is not
## coming back. About the muster town.
static func levy_ended(repo: DataRepository, state: GameState, project: RecruitmentProject, home: int, gear: int,
		kept: bool) -> Missive:
	var town := project.request.assembly_town
	var facts: Array[Missive.Fact] = []
	if state.army_roster.has(project.quote.unit_code):
		facts.append(Missive.Said.new("regiment", Msg.make("letter.label.levy_regiment"),
			Msg.make("letter.levy.regiment", {"regiment": project.quote.unit_code})))
	facts.append(Missive.Said.new("why", Msg.make("letter.label.levy_why"), project.pause_reason))
	facts.append(Missive.Exact.new("home", Msg.make("letter.label.levy_home", {"province": project.request.source_province}), home))
	if gear > 0:
		facts.append(Missive.Exact.new("gear", Msg.make("letter.label.levy_gear", {"town": town}), gear) if kept \
			else Missive.Said.new("gear", Msg.make("letter.label.levy_gear_lost"), Msg.make("letter.levy.gear_lost", {"town": town})))
	facts.append(Missive.Exact.new("gold", Msg.make("letter.label.levy_gold"), project.quote.gold))
	return Missive.new("levy", "truth", state.absolute_day(),
		MapTarget.burg(town).on_map(repo),
		Msg.make("letter.title.levy_ended", {"town": town}), facts)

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

## The spymaster's letter as he learns a hostile realm paid a house
## (ForeignCourts.settle_month): who paid, who was paid and how much.
static func plot_found(repo: DataRepository, state: GameState, kingdom: String, family: String,
		gold: int) -> Missive:
	var facts: Array[Missive.Fact] = [Missive.Said.new("paid", Msg.make("letter.label.plot_paid"),
			Msg.make("letter.plot.paid_house", {"house": family})),
		Missive.Exact.new("gold", Msg.make("letter.label.plot_gold"), gold)]
	return Missive.new("plot", "truth", state.absolute_day(), __house_subject(repo, state, family),
		Msg.make("letter.title.plot_found", {"kingdom": kingdom}), facts)

## A loan's security as a letter names it.
static func security_said(security: CrownLoan.Security) -> Dictionary:
	if security.kind == CrownLoan.Security.MANOR:
		return Msg.make("letter.loan.security_manor", {"manor": security.cell})
	return Msg.make("letter.loan.security_tariff", {"town": security.burg})

## A house lender's province; any other lender's, the realm's home province.
static func __lender_subject(repo: DataRepository, state: GameState, lender: String) -> MapTarget:
	if CrownLoans.lender_kind(repo, state, lender) == "house":
		return __house_subject(repo, state, lender)
	return _law_subject(repo, state)

## A house's letter as it takes home the regiments the crown left unpaid
## (ArmyPay.unpaid_leave): how many go and the pay the crown owes them.
static func left_unpaid(repo: DataRepository, state: GameState, family: String, sent: Array) -> Missive:
	var house := {"house": family}
	var owed := 0
	for code: String in sent:
		owed += state.regiments[code].house_service.owed
	return Missive.new("left_unpaid", "truth", state.absolute_day(),
		__house_subject(repo, state, family), Msg.make("letter.title.left_unpaid", house),
		[Missive.Exact.new("regiments@" + family, Msg.make("letter.label.left_regiments", house), sent.size()),
		Missive.Exact.new("owed@" + family, Msg.make("letter.label.left_owed", house), owed)])

## A house's letter the day an enemy shuts its men's way home (HouseWayHome.step_day): a line for each of
## `cut`, {regiment, foe (who stands in the way), and with an enemy at its home, town (where it goes to
## wait, "" for where it stands)}; without `town` it goes round him.
## About the first of them, where it stands.
static func cut_off(repo: DataRepository, state: GameState, family: String, cut: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	for one: Dictionary in cut:
		var code := String(one["regiment"])
		var words := {"regiment": code, "foe": ArmyAttack.name_of(repo, state, String(one["foe"])),
			"place": Intel.place_label(repo, state, ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))}
		var text := Msg.make("letter.cut_off.waits_here" if one.has("town") else "letter.cut_off.goes_round", words)
		if String(one.get("town", "")) != "":
			words["town"] = String(one["town"])
			text = Msg.make("letter.cut_off.waits_at", words)
		facts.append(Missive.Said.new("cut_off@" + code, Msg.make("letter.label.report"), text))
	var first := String((cut[0] as Dictionary)["regiment"])
	return Missive.new("cut_off", "truth", state.absolute_day(),
		MapTarget.regiment(first).on_map(repo, state),
		Msg.make("letter.title.cut_off", {"house": family}), facts)

## The marshal's letter as a house's serving regiments near the end of their
## free days (HouseLevies.step_day): the fewest free days any has left and
## how many serve. About the house's province (house_province).
static func free_days_ending(repo: DataRepository, state: GameState, family: String, fewest: int,
		regiments: int) -> Missive:
	var house := {"house": family}
	return Missive.new("free_days", "truth", state.absolute_day(),
		__house_subject(repo, state, family), Msg.make("letter.title.free_days_ending", house),
		[Missive.Exact.new("free_days@" + family, Msg.make("letter.label.free_days_left", house), fewest),
		Missive.Exact.new("regiments@" + family, Msg.make("letter.label.free_days_regiments", house), regiments)])

## A letter's subject for a house: its province (house_province) at its centre.
static func __house_subject(repo: DataRepository, state: GameState, family: String) -> MapTarget:
	return MapTarget.province(house_province(repo, state, family)).on_map(repo)


## The label of each part of a summons score (HouseSummons.score).
const SUMMONS_PART_LABELS := {"regard": "letter.label.summons_regard",
	"enemy_realm": "letter.label.summons_enemy_realm", "enemy_house": "letter.label.summons_enemy_house",
	"owed": "letter.label.summons_owed", "faction": "letter.label.summons_faction"}
## The words of each answer of data/realm/summons_answers.csv.
const SUMMONS_ANSWER_WORDS := {"all": "letter.summons.all", "all_late": "letter.summons.all_late",
	"half": "letter.summons.half", "money": "letter.summons.money", "refuse": "letter.summons.refuse"}
## The words of an answer short of all that pays no shield money.
const SUMMONS_UNPAID_WORDS := {"half": "letter.summons.half_unpaid", "money": "letter.summons.money_unpaid"}

## A house's reply to a summons (HouseSummons.answer's `result`), filed the day
## it arrives: each part of its score exactly (`summons_<part>@<family>`), the
## answer in words (`answer@<family>`), the shield money it pays
## (`shield@<family>`) and the points to the next better answer (`gap@<family>`);
## while the king may counter it, the counter-offers (HouseSummons.counter_offers).
static func summons_answer(repo: DataRepository, state: GameState, family: String, result: HouseSummons.Reply) -> Missive:
	var house := {"house": family}
	var facts: Array[Missive.Fact] = []
	for part: String in result.score:
		facts.append(Missive.Exact.new("summons_%s@%s" % [part, family],
			Msg.make(String(SUMMONS_PART_LABELS[part]), house), result.score[part]))
	facts.append(Missive.Said.new("answer@" + family, Msg.make("letter.label.summons_answer", house),
		summons_said(state, family, result)))
	facts.append(Missive.Exact.new("shield@" + family, Msg.make("letter.label.summons_shield", house), result.shield_gold))
	facts.append(Missive.Exact.new("gap@" + family, Msg.make("letter.label.summons_gap", house), result.next_gap))
	var actions: Array[OrderOffer] = []
	if Msg.is_ok(HouseSummons.counter_refusal(repo, state, family)):
		actions = HouseSummons.counter_offers(repo, state, family, result.next_gap)
	return Missive.new("summons", "truth", state.absolute_day(),
		__house_subject(repo, state, family), Msg.make("letter.title.summons", house), facts, actions)


## A house's answer to a summons (HouseSummons.answer's `result`) in words: the
## regiments it sends now and the gold it pays for the rest. A house with no
## regiment left to ask says so, unless it refuses; one that pays nothing says no gold.
static func summons_said(state: GameState, family: String, result: HouseSummons.Reply) -> Dictionary:
	var answer := result.answer
	var sent := result.sent.size()
	var gold := result.shield_gold
	if answer != "refuse" and result.asked == 0:
		return Msg.make("letter.summons.none_left", {"house": family})
	var said := {"house": family, "day": Calendar.date_of_day(state.absolute_day() + result.delay_days)}
	if sent > 0:
		said["n"] = sent
	if gold == 0 and SUMMONS_UNPAID_WORDS.has(answer):
		return Msg.make(String(SUMMONS_UNPAID_WORDS[answer]), said)
	said["gold"] = gold
	return Msg.make(String(SUMMONS_ANSWER_WORDS[answer]), said)


## The first (sorted) province of the realm the house controls, else the first
## (sorted) that carries its name.
static func house_province(repo: DataRepository, state: GameState, family: String) -> String:
	var held := HouseContract.provinces_of(repo, state, family)
	if not held.is_empty():
		return String(held[0])
	var codes: Array = repo.provinces.keys()
	codes.sort()
	for code: String in codes:
		if MapObjects.house_name_of(repo, code) == family:
			return String(code)
	return ""


static func _last_total(state: GameState) -> int:
	var last := MissiveLog.newest_with(state, "tax_total")
	return (last.fact as Missive.Exact).exact if last != null else -1




## A letter of supply news (ArmyLetters says which events go into one): a fact per event, or one for
## all the regiments that ran low, or out, on the same day at the same town, and for an empty town.
static func supply_dispatch(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var shared := __regiments_by(events.filter(func(e: Dictionary) -> bool: return e["type"] in ["low", "empty", "town_dry"]))
	for i in events.size():
		var e: Dictionary = events[i]
		var with: Array = shared.get(__sort_of(e), [])
		if with.size() > 1 and with[0] != e["regiment"]:
			continue
		if with.size() > 1 and e["type"] != "town_dry":
			facts.append(Missive.Said.new("supply_%d" % i, Msg.make("letter.label.supply_" + String(e["type"])),
				Msg.make("letter.supply.low_all" if e["type"] == "low" else "letter.supply.empty_all", {"regiments": __names(with),
					"days": int(repo.bal("army_supply_low_days")), "fed": _fed_from(String(e.get("town", "")))})))
			continue
		var reg := String(e["regiment"])
		var town := String(e.get("town", ""))
		var words := {"regiment": reg, "town": town}
		var text: Variant = ""
		var fact: Variant = Msg.make("letter.label.supply_" + String(e["type"]))
		match String(e["type"]):
			"front", "front_cleared":
				# a line whose town lies ahead of its column:
				# order.supply.front_news / front_cleared_news
				var key := "front_news" if String(e["type"]) == "front" else "front_cleared_news"
				text = Msg.make("letter.supply.sentence", {"line": SupplyLines.event_words(repo, state, e, key)})
				fact = _data_label(repo, key, fact)
			"set_out":
				# a supply warrant delivered: the wagons leave the town
				text = Msg.make("letter.supply.sentence", {"line": SupplyLines.event_words(repo, state, e, "set_out_news")})
				fact = _data_label(repo, "set_out_news", fact)
			"cut":
				words["kingdom"] = String(e["by"])
				if e.has("at"):
					words["place"] = Intel.place_label(repo, state, e["at"])
				text = Msg.make("letter.supply.cut_near" if e.has("at") else "letter.supply.cut", words)
			"town_low", "low":
				words["days"] = int(e["days"]) if String(e["type"]) == "town_low" else int(repo.bal("army_supply_low_days"))
				words["fed"] = _fed_from(town)
				text = Msg.make("letter.supply.town_low_today" if int(words["days"]) == 0 else "letter.supply." + String(e["type"]), words)
			"empty":
				words["fed"] = _fed_from(town)
				text = Msg.make("letter.supply.empty", words)
			"town_dry":
				words["from"] = SupplyLines.fed_from_words(repo, "" if bool(e.get("realm", false)) else String(e.get("depot", "")))
				text = Msg.make("letter.supply.town_dry", words)
			_:   # opened, restored, cancelled, order_lost
				text = Msg.make("letter.supply." + String(e["type"]), words)
		facts.append(Missive.Said.new("supply_%d" % i, fact, text))
	return __army_letter(repo, state, "truth", events, facts)


## The Marshal's letter of `facts` about `events`, as ArmyLetters titles it, places it and lets it grow.
static func __army_letter(repo: DataRepository, state: GameState, column: String, events: Array,
		facts: Array[Missive.Fact]) -> Missive:
	var about := ArmyLetters.about(events)
	var letter := Missive.new("supply", column, state.absolute_day(),
		ArmyLetters.subject(repo, state, about), ArmyLetters.title(about), facts)
	letter.supply = Missive.SupplyNews.new()
	letter.supply.about = about
	return letter


## What makes two of a day's events one line: the same kind at the same town.
static func __sort_of(e: Dictionary) -> String:
	return "%s@%s" % [e["type"], e.get("town", "")]


## The regiments of `events`, by `__sort_of`, in the events' order.
static func __regiments_by(events: Array) -> Dictionary:
	var out: Dictionary = {}
	for e: Dictionary in events:
		(out.get_or_add(__sort_of(e), []) as Array).append(String(e["regiment"]))
	return out


## "A, B and C" of regiments.
static func __names(codes: Array) -> Dictionary:
	var labels: Array = codes.map(func(code: String) -> Dictionary: return Msg.make("words.regiment", {"regiment": code}))
	return Msg.make("words.and", {"items": labels.slice(0, -1), "last": labels.back()})


## A conduct event's message key, by its type.
const CONDUCT_KEYS := {"forage_unlawful": "conduct.forage_unlawful", "forage_incident": "conduct.forage_incident",
	"forage_havoc": "conduct.forage_havoc", "stripped_bare": "conduct.stripped_bare",
	"deserting": "conduct.deserting", "deserting_big": "conduct.deserting_big"}


## A letter of the marshal's on desertion or plunder (ArmyLetters says which events go into
## one; each carries its regiment); each fact a message
## (conduct.<type>), the regiments men slipped away from all in one, and after the plunder that
## cost the crown's name, by how much and why (conduct.crown_answers).
static func conduct_dispatch(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var deserted: Array = __regiments_by(events).get("deserting@", [])
	for i in events.size():
		var e: Dictionary = events[i]
		var type := String(e["type"])
		if type == "deserting" and deserted.size() > 1:
			if deserted[0] == e["regiment"]:
				facts.append(Missive.Said.new("conduct_%d" % i, Msg.make("letter.label.conduct_deserting"),
					Msg.make("conduct.deserting_all", {"regiments": __names(deserted)})))
			continue
		var reg := String(e["regiment"])
		var prov := String(e.get("province", ""))
		var params := {}
		match type:
			"forage_unlawful":
				params = {"regiment": reg, "province": prov}
			"forage_incident":
				params = {"regiment": reg, "province": prov, "kingdom": String(e.get("kingdom", ""))}
			"forage_havoc", "stripped_bare":
				params = {"province": prov}
			_:
				params = {"regiment": reg}
		facts.append(Missive.Said.new("conduct_%d" % i, Msg.make("letter.label.conduct_" + type),
			Msg.make(CONDUCT_KEYS.get(type, "conduct.deserting"), params)))
		if int(e.get("legitimacy", 0)) > 0:
			facts.append(Missive.Said.new("conduct_%d_crown" % i, Msg.make("letter.label.conduct_crown_answers"),
				Msg.make("conduct.crown_answers", {"regiment": reg, "legitimacy": int(e["legitimacy"])})))
	return __army_letter(repo, state, "credible", events, facts)


## A supply event's label: its row's (order.supply.<key>.label).
static func _data_label(_repo: DataRepository, key: String, _fallback: Variant) -> Variant:
	return SupplyLines.words(key, {}, "label")


static func _fed_from(town: String) -> Dictionary:
	return Msg.make("letter.supply.fed_from", {"town": town}) if town != "" else Msg.make("letter.supply.no_point")


## The marshal's month: a row per land regiment — his CLAIM of what
## arrived, beside days in hand, load, point, rate, road, cartage and
## purchases.
static func marshal_report(repo: DataRepository, state: GameState, tick: int, rows: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var fee := 0
	var buy := 0
	var houses: Dictionary = {}
	for r: Dictionary in rows:
		var label := Units.label_of(repo, String(r["code"]), state, String(r["code"]))
		var town := String(r["town"]) if repo.burgs.has(String(r["town"])) else ""
		var where: Dictionary = Msg.make("letter.supply.no_point") if town == "" else Msg.make("letter.marshal.where", {"town": town, "times": "%.1f" % (float(int(r["rate"])) / 1000.0), "km": int(r["km"])})
		@warning_ignore("integer_division")  # whole per cent of the permille
		var lost := int(r.get("loss_permille", RoadLoss.of_length(repo, int(r["km"])))) / 10
		var robbers: Array = r.get("robbers", [])
		var loss: Variant = "" if town == "" else (Msg.make("letter.marshal.loss", {"lost": lost}) if robbers.is_empty() \
			else Msg.make("letter.marshal.loss_robbed", {"lost": lost, "items": robbers}))
		facts.append(Missive.Said.new("days@" + String(r["code"]), Msg.make("letter.label.regiment", {"regiment": String(r["code"])}),
			Msg.make("letter.marshal.row_unmanned" if int(r["days"]) == ArmyStores.NO_ONE_EATS else "letter.marshal.row", {"days": int(r["days"]), "carry": int(r["carry"]), "where": where, "loss": loss,
				"arrived": int(r["claimed"]), "fee": int(r["fee"])})))
		fee += int(r["fee"])
		buy += int(r["buy"])
		for h: String in (r["bought"] as Dictionary):
			houses[h] = int(houses.get(h, 0)) + int((r["bought"] as Dictionary)[h])
	var names: Array = houses.keys()
	names.sort()
	for i in range(names.size() - 1, -1, -1):
		var who: Dictionary = Msg.make("letter.label.bought_unheld") if String(names[i]) == "" \
			else Msg.make("letter.label.bought_from_house", {"house": String(names[i])})
		facts.push_front(Missive.Exact.new("bought@" + String(names[i]), who, int(houses[names[i]])))
	facts.push_front(Missive.Exact.new("supply_buy", Msg.make("letter.label.supply_buy"), buy))
	facts.push_front(Missive.Exact.new("supply_fee", Msg.make("letter.label.supply_fee"), fee))
	var home := MapManors.home_province(repo, state)
	return Missive.new("supply_month", "truth", state.absolute_day(),
		MapTarget.province(home).on_map(repo),
		Msg.make("letter.title.supply_month", {"season": Calendar.season_name(tick), "month": Calendar.MONTH_ORDINALS[Calendar.month_ordinal_in_season(tick) - 1], "year": Calendar.year_of(tick)}), facts)


## A decree's letters: kind `law`, the ground-truth column (the crown's own act), about the
## realm's home province (its capital town's point). Kept apart from the column's count
## (missive_keep_law).
static func _law_subject(repo: DataRepository, state: GameState) -> MapTarget:
	var home := MapManors.home_province(repo, state)
	return MapTarget.province(home).placed(LawSystem.province_px(repo, home))


## "<law>: <value>", as a message (the letter's screen words it).
static func _law_said(_repo: DataRepository, law: String, value: String) -> Dictionary:
	return Msg.make("law.said", {"law_label": law, "value_word": value})


## The chancery's letter as a decree is sealed: the law, its value and how
## many couriers carry it (`last_days`, when known: the longest ride).
static func law_decree(repo: DataRepository, state: GameState, law: String, couriers: int,
		last_days: int = -1) -> Missive:
	var value := LawSystem.decreed(repo, state, law)
	var facts: Array[Missive.Fact] = [Missive.Said.new("decree", Msg.make("letter.label.decree"), _law_said(repo, law, value)),
		Missive.Exact.new("couriers", Msg.make("letter.label.couriers"), couriers)]
	if last_days >= 0:
		facts.append(Missive.Exact.new("last_days", Msg.make("letter.label.last_days"), last_days))
	return Missive.new("law", "truth", state.absolute_day(), _law_subject(repo, state),
		Msg.make("letter.title.decree_sent", {"law_label": law}), facts)


## The chancery's letter when the decree's last courier is home or lost:
## "reached X of Y places in N days", and the places it has not reached.
static func law_reach(repo: DataRepository, state: GameState, law: String, reached: int, total: int,
		days: int) -> Missive:
	var value := LawSystem.decreed(repo, state, law)
	var facts: Array[Missive.Fact] = [Missive.Said.new("decree", Msg.make("letter.label.decree"), _law_said(repo, law, value)),
		Missive.Exact.new("reached", Msg.make("letter.label.reached"), reached),
		Missive.Exact.new("total", Msg.make("letter.label.total"), total),
		Missive.Exact.new("days", Msg.make("letter.label.days"), days)]
	var names: PackedStringArray = []
	for place in LawSystem.untold(repo, state, law):
		names.append(place.label)
	if not names.is_empty():
		facts.append(Missive.Said.new("not_reached", Msg.make("letter.label.not_reached"), Msg.make("letter.places", {"items": Array(names)})))
	var title := Msg.make("letter.title.decree_in_force", {"law_label": law})
	if reached < total:
		title = Msg.make("letter.title.decree_reached", {"reached": reached, "total": total, "law_label": law})
	return Missive.new("law", "truth", state.absolute_day(), _law_subject(repo, state), title, facts)


## --- The battle report -------------

## A letter's words: `letter.battle.<key>` with `vars`,
## worded by the screen (Words binds the realm slots, invariant 5). The battle,
## siege, raid, defeat, scouting and host-news letters ask for theirs here.
static func letter_words(key: String, vars: Dictionary) -> Dictionary:
	return Msg.make("letter.battle." + key, vars)



## What battles, sieges and raids did in ONE letter, like supply_dispatch (a fact
## per event, in the order they came): where they met, who joined, how the days
## of fighting went and what they cost (`_round_facts`), who broke, who left the
## field and how each battle ended. Which days a battle's letter covers is
## BattleLetters'. Numbers are the events' own; nothing is
## recomputed here. About the first of the player's regiments in the fights.
##
## The day's siege news (SiegeSystem.news: begin, starving, repulsed, fallen,
## lifted, liberated) rides in the same letter, a line each after the
## fighting, the town by name and the figures the events carry
## (`letter.battle.siege_*`); a letter of siege news alone is about the town.
## The day's raid news (RaidSystem.news: raid_begin, raid_spoils) follows the
## same way (`letter.battle.raid_*`, the place and the event's figures); a
## letter of raid news alone is about the first raid's place. A fall's cost
## (DefeatSystem: defeat_*) follows its siege_fallen line (`_defeat_fact`). A
## crown town's militia gone home is siege news too (`_militia_fact`).
static func battle_report(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var pick := state.absolute_day()   # names a declined fight's fact
	var at: Dictionary = {}       # battle id -> what carries its place: an event, else the battle
	var rounds: Dictionary = {}   # battle id -> its round event today
	var first_battle := -1
	var siege_town := ""
	var raid_at: Dictionary = {}  # the first raid line's event (its place)
	var declined_at: Dictionary = {}  # the first declined contact (battle id -1, its own place)
	for e: Dictionary in events:
		if String(e["kind"]) == "declined":
			declined_at = e if declined_at.is_empty() else declined_at
			continue
		if String(e["kind"]).begins_with("raid_"):
			raid_at = e if raid_at.is_empty() else raid_at
			continue
		if String(e["kind"]).begins_with("siege_") or String(e["kind"]).begins_with("defeat_") or String(e["kind"]) == MILITIA_HOME:
			siege_town = String(e["town"]) if siege_town == "" else siege_town
			continue
		var id := int(e["battle_id"])
		first_battle = id if first_battle < 0 else first_battle
		if not at.has(id):
			at[id] = BattleSystem.place_of(state, id)
		if e.has("place_x_m"):
			at[id] = e
		if String(e["kind"]) == "round":
			rounds[id] = e
	var facts: Array[Missive.Fact] = []
	var first_mine := ""
	var gone: Dictionary = {}     # the units whose leaving is told: a round and the end of one day both name them
	for e: Dictionary in events:
		if String(e["kind"]).begins_with("siege_"):
			facts.append(_siege_fact(repo, e))
			continue
		if String(e["kind"]).begins_with("defeat_"):
			facts.append(_defeat_fact(repo, e))
			continue
		if String(e["kind"]) == MILITIA_HOME:
			facts.append(_militia_fact(repo, state, e))
			continue
		if String(e["kind"]).begins_with("raid_"):
			facts.append(Missive.Said.new("%s@%s.%d" % [e["kind"], e["host"], int(e.get("day", 0))], Msg.make("letter.label.raid"),
				letter_words(String(e["kind"]), {"place": e.get("place", ""),
					"spoils": int(e.get("spoils", 0)), "plunder": int(e.get("plunder", 0))})))
			continue
		var id := int(e["battle_id"])
		var place: Variant = battle_place(repo, state, at.get(id, {}))
		match String(e["kind"]):
			"battle_event":
				var receipt_row: Dictionary = e.get("receipt", {})
				# the choice's reason, then each metric it moved, nested in turn
				var text: Variant = receipt_row.get("reason", "")
				for effect: Dictionary in receipt_row.get("effects", []):
					if effect.has("metric") and int(effect.get("delta", 0)) != 0:
						text = Msg.make("letter.battle_event.metric", {"text": text, "metric": __metric_word(repo, String(effect.metric)), "delta_signed": int(effect.get("delta", 0))})
				facts.append(Missive.Said.new(String(e.token), StorySource.title_of(repo, String(e.event_id), Msg.make("letter.label.battlefield_decision")), text))
			"start":
				facts.append(Missive.Said.new("start@%d" % id, Msg.make("letter.label.contact"), letter_words("battle_start",
					{"att": _battle_names(repo, state, e, e["att"]), "def": _battle_names(repo, state, e, e["def"]),
						"place": place})))
			"declined":
				facts.append(Missive.Said.new("declined@%d.%s.%s" % [pick, ",".join(e["att"]), ",".join(e["def"])], Msg.make("letter.label.no_battle"),
					letter_words("battle_declined", {"att": _battle_names(repo, state, e, e["att"]), "def": _battle_names(repo, state, e, e["def"]),
						"place": battle_place(repo, state, e)})))
			"join":
				facts.append(Missive.Said.new("join@%d.%s" % [id, e["code"]], Msg.make("letter.label.joined"),
					letter_words("battle_join_" + String(e["side"]), {"unit": _fighter_label(repo, state, e, String(e["code"])),
						"place": place})))
			BattleEnvoys.STEP:
				facts.append(Missive.Said.new("envoys@%d.%d" % [id, int(state.absolute_day())], Msg.make("letter.label.envoys"),
					BattleEnvoysView.letter(e, place)))
			"duel":
				facts.append(Missive.Said.new("duel@%d.%d" % [id, int(state.absolute_day())], Msg.make("letter.label.duel"), _duel_words(e, place)))
			"round":
				_round_facts(repo, state, e, place, facts)
				__left_facts(repo, state, e, int(e["round"]), gone, facts)
			"break":
				for code: String in e["codes"]:
					if gone.has(code):
						continue
					gone[code] = true
					facts.append(Missive.Said.new("break@%d.%s" % [id, code], Msg.make("letter.label.broke"),
						letter_words("battle_left_rout", {"unit": _fighter_label(repo, state, e, code)})))
			"withdrawal":
				__left_facts(repo, state, e, int(e["day"]), gone, facts)
			"end":
				__left_facts(repo, state, e, int(e["rounds"]), gone, facts)
				facts.append(Missive.Said.new("end@%d" % id, Msg.make("letter.label.result"),
					letter_words(_end_key(repo, state, e, rounds.get(id, {})),
						{"place": place, "rounds": int(e["rounds"])})))
		if first_mine == "":
			first_mine = _first_mine(repo, state, e)
	var head: Dictionary = at.get(first_battle, {})
	if head.is_empty() and siege_town != "":
		var town_m := EnemyTargets.target_point_m(repo, EnemyAi.KIND_TOWN, siege_town)
		head = {"town": siege_town, "place_x_m": town_m.x, "place_y_m": town_m.y}
	if head.is_empty() and not raid_at.is_empty():
		head = {"town": "", "place_x_m": int(raid_at["place_x_m"]), "place_y_m": int(raid_at["place_y_m"])}
	if head.is_empty():
		head = declined_at
	var pack := ArmyRoute.metres_to_pack(repo, Vector2i(int(head.get("place_x_m", 0)), int(head.get("place_y_m", 0))))
	var subject := MapTarget.regiment(first_mine).placed(pack) if first_mine != "" else MapTarget.point(pack)
	return Missive.new("battle", "credible", state.absolute_day(), subject,
		letter_words("battle_title", {"place": battle_place(repo, state, head)}), facts)


## The courier carries the authored battle facts, not a second empty report.
static func king_report_payload(repo: DataRepository, state: GameState, events: Array) -> KingReport:
	var letter := battle_report(repo, state, events)
	var payload := KingReport.new()
	payload.title = letter.title
	for fact in letter.facts:
		payload.facts.append(fact.clone() as Missive.Fact)
	var realm := repo.resolve_realm("player_realm")
	for event: Dictionary in events:
		var id := int(event.get("battle_id", -1))
		if id < 0: continue
		if event.get("kind", "") == "end" and state.battle_records.has(str(id)):
			payload.details = BattleReport.for_realm(repo, state.battle_records[str(id)], realm, KingSystem.attends_event(repo, state, event))
		if event.get("kind", "") == "raid_spoils":
			var spoils := KingReport.Settlement.new()
			spoils.battle_id = id
			spoils.kind = "spoils"
			spoils.strategic = int(event.get("spoils", 0))
			spoils.keep("strategic")
			spoils.reason = Msg.make("letter.battle_spoils_at", {"place": event.get("place", Msg.make("letter.the_field"))})
			payload.settlements.append(spoils)
		var active := BattleSystem.battle_by_id(state, id)
		var codes := {}
		var participants: Array = []
		if active != null and not active.book.unit_entries.is_empty():
			participants = active.book.unit_entries.values()
		elif state.battle_records.has(str(id)):
			participants = state.battle_records[str(id)].participants
		for row: BattleRecord.UnitEntry in participants:
			codes[row.code] = true
		for code: String in codes:
			if ArmySystem.realm_of(repo, code, state) != realm: continue
			var unit := Units.record_or_start(repo, state, code)
			var reading := KingReport.UnitReading.new()
			reading.fit = MilitaryRoster.fit(state, code)
			reading.wounded = MilitaryRoster.living(state, code) - reading.fit
			reading.morale = unit.morale if unit != null else 0
			reading.supplies = unit.supplies if unit != null else 0
			reading.day = state.absolute_day()
			payload.unit_readings[code] = reading
		payload.custody = BattlePresentation.custody_observations(repo, state, realm, id)
	return payload


## One line of a fall's cost (DefeatSystem.on_town_lost):
## `letter.battle.<kind>` (defeat_town_lost) with the town's name and the event's own
## figures: the gold the treasury lost and the contentment's points. A figure
## of 0 has no clause: `_gold` (only gold lost), `_people` (only contentment),
## `_bare` (neither).
static func _defeat_fact(repo: DataRepository, e: Dictionary) -> Missive.Fact:
	var kind := String(e["kind"])
	var gold := int(e.get("gold", 0)) > 0
	var people := int(e.get("morale", 0)) > 0
	var key := kind if gold and people else kind + ("_gold" if gold else ("_people" if people else "_bare"))
	var town := String(e["town"])
	var vars := {"town": repo.burg_label(town),
		"gold": int(e.get("gold", 0)), "morale": int(e.get("morale", 0))}
	return Missive.Said.new("%s@%s.%d" % [kind, town, int(e.get("day", 0))], Msg.make("letter.label.cost"),
		letter_words(key, vars))


## A town's militia gone home (TownMilitia.stand_down): `letter.battle.militia_home`, and with
## prisoners on its hands who took them over (`_handed`), that they were let go (`_freed`) or that
## the enemy freed them (`_lost`). Of a town the crown has lost only the prisoners are told
## (`letter.battle.militia_fallen_*`): the fall has its own line.
static func _militia_fact(repo: DataRepository, state: GameState, e: Dictionary) -> Missive.Fact:
	var town := String(e["town"])
	var crown := repo.resolve_realm("player_realm")
	var to := String(e["to"])
	var key := "militia_home" if SiegeSystem.holder_of(repo, state, town) == crown else "militia_fallen"
	if int(e["prisoners"]) > 0:
		key += "_freed" if to == "" else ("_handed" if ArmySystem.realm_of(repo, to, state) == crown else "_lost")
	return Missive.Said.new("%s@%s.%d" % [MILITIA_HOME, town, int(e.get("day", 0))], Msg.make("letter.label.siege"),
		letter_words(key, {"town": repo.burg_label(town),
			"prisoners": int(e["prisoners"]), "unit": _unit_label(repo, state, to)}))


## One line of siege news: `letter.battle.<kind>` (siege_begin, siege_starving,
## siege_repulsed, siege_fallen (siege_fallen_slain when no one of the
## garrison marched out), siege_lifted, siege_liberated) with
## the town's name and the event's own figures.
static func _siege_fact(repo: DataRepository, e: Dictionary) -> Missive.Fact:
	var kind := String(e["kind"])
	if kind == "siege_fallen" and int(e.get("garrison_out", 1)) == 0:
		kind = "siege_fallen_slain"     # no one of the garrison left to march out
	var town := String(e["town"])
	var vars := {"town": repo.burg_label(town),
		"progress": int(e.get("progress", 0)), "attack": int(e.get("attack", 0)), "defend": int(e.get("defend", 0)),
		"gain": int(e.get("gain", 0)), "lost": int(e.get("lost", 0)), "days": int(e.get("days", 0))}
	return Missive.Said.new("%s@%s.%d" % [kind, town, int(e.get("day", 0))], Msg.make("letter.label.siege"),
		letter_words(kind, vars))


## --- Scouts and contact ---

## A scouts' letter: each of `rows` ({foe, unit}: a foe unit in one of our marching
## units' sectors, and that unit) as a fact (`letter.battle.scout_line`) — which
## of ours saw it, the foe's unit and arm, where, what it is doing, and ABOUT
## how many men (Sighting.about). Kind `scout`, column `credible`: our own men's
## word from a distance. About the first foe's place.
static func scout_report(repo: DataRepository, state: GameState, rows: Array) -> Missive:
	return _sighting_letter(repo, state, rows, "scout", "credible", Msg.make("letter.label.scouts"))


## A contact letter: the same facts for a foe within contact of one of ours, seen
## at close range with our own eyes — kind `contact`, column `truth`; the men still ABOUT.
static func contact_report(repo: DataRepository, state: GameState, rows: Array) -> Missive:
	return _sighting_letter(repo, state, rows, "contact", "truth", Msg.make("letter.label.contact"))


static func _sighting_letter(repo: DataRepository, state: GameState, rows: Array, kind: String, column: String,
		label: Variant) -> Missive:
	var q := int(repo.bal("player_sight_estimate_quality"))
	var facts: Array[Missive.Fact] = []
	var first_at := Vector2.ZERO
	for row: Dictionary in rows:
		var foe := String(row["foe"])
		var unit := String(row["unit"])
		if Units.row(repo, foe, state) == null:
			continue
		var at := ArmyRoute.metres_to_pack(repo, Sighting.unit_at_m(repo, state, foe))
		if facts.is_empty():
			first_at = at
		var doing := letter_words("scout_doing_stand", {})
		if ArmyRoute.order_of(repo, state, foe) == ArmySystem.ORDER_MARCH:
			var heading := ArmyRoute.heading_of(repo, state, foe)
			if heading != Vector2.ZERO:
				doing = letter_words("scout_doing_march",
					{"compass": WarFront.compass_words(WarFront.facing_deg(heading))})
		facts.append(Missive.Said.new("%s@%s" % [kind, foe], label, letter_words(kind + "_line", {
			"unit": _unit_label(repo, state, unit),
			"foe": _unit_label(repo, state, foe), "foe_arm": _arm_word(repo, state, foe), "realm": _realm_word(repo, state, foe),
			"place": Intel.place_label(repo, state, at), "doing": doing,
			"men": Intel.num(Sighting.about(repo, Sighting.men_of(repo, state, foe), q, 0))})))
	if facts.is_empty():
		return null
	return Missive.new(kind, column, state.absolute_day(), MapTarget.point(first_at),
		letter_words(kind + "_title", {}), facts)


## The label of the kingdom a unit serves (its own realm slot, not a fixed one).
static func _realm_word(repo: DataRepository, state: GameState, code: String) -> String:
	var k := Units.realm_of(repo, code, state)
	return repo.realm_label(k)


## A unit's arm as a word ("foot", "horse", "guns"), a message.
static func _arm_word(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	return Msg.make("army.arm." + MapRegiments.regiment_arm(repo, Units.row(repo, code, state)))


## --- Word of the enemy ---------------

## The border rumour (EnemyAi.warnings): men gathering beyond the border near
## `at_m` (a host's assembly point, whole metres), under the raider realm's
## banners — no figure, column and source `rumour`. Fixed prose, the
## `letter.battle.raid_rumour*` lines. It offers the summons of the house that
## controls the threatened march: the province of the realm's town nearest
## `at_m`; none when the crown controls it.
static func raid_rumour(repo: DataRepository, state: GameState, at_m: Vector2i) -> Missive:
	var at := ArmyRoute.metres_to_pack(repo, at_m)
	var place: Variant = Intel.place_label(repo, state, at)
	var town := TownStores.nearest(repo, at, TownStores.realm_towns(repo, state))
	var march := MapManors.controller_of(repo, state, repo.province_of_burg(town))
	var actions: Array[OrderOffer] = []
	if march in HouseContract.houses(repo, state):
		actions.append(OrderOffer.make(HouseSummons.ACTION, {"house": march},
			Msg.make("letter.order.summon", {"house": march})))
	return Missive.new("rumour", "rumour", state.absolute_day(), MapTarget.point(at),
		letter_words("raid_rumour_title", {}),
		[Missive.Said.new("word", Msg.make("letter.label.border_word"), letter_words("raid_rumour", {"place": place}))],
		actions)


## The Marshal's word that `wave` (BorderWatch.WAVES) is in the realm, first seen at `at_m` (whole
## metres): our own men saw it, so it stands among what is known. With no Marshal it is word from the
## border.
static func border_crossed(repo: DataRepository, state: GameState, wave: String, at_m: Vector2i) -> Missive:
	var marshal := String(state.council.get("marshal", ""))
	return Missive.new(BorderWatch.KIND, "truth", state.absolute_day(), MapTarget.point(ArmyRoute.metres_to_pack(repo, at_m)),
		letter_words("border_crossed_title", {}),
		[Missive.Said.new(wave, Msg.person(marshal) if marshal != "" else Msg.make("letter.label.border_word"),
			letter_words("border_crossed", {}))])


## The hosts' day (EnemyAi.step_day / think_day events) in ONE letter, a line
## per host that crossed the border (`host_advance`) or changed its mode
## (`host_mode`: SIEGE, RAID, WITHDRAW, RETREAT — `letter.battle.host_news_*`),
## and one for a host that goes on from the town it holds (`left`, moves_on);
## null when none of them is news. Where: a siege's or a raid's target, else the
## host's first column. No figure and no kernel reason (the enemy's morale and
## stores are not the crown's to read). Column `credible` when a siege or a raid
## is in it (the crown's own people see it), else `rumour`.
static func host_news(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var seen_close := false
	var first_at := Vector2.ZERO
	for e: Dictionary in events:
		var host := String(e.get("host", ""))
		var mode := "ADVANCE" if String(e["type"]) == "host_advance" else String(e.get("mode", ""))
		if String(e["type"]) == "host_mode" and mode == "ADVANCE":
			if not e.has("left"):
				continue                # setting out again from a stripped manor is no crossing
			mode = "MOVES_ON"
		if not mode in ["ADVANCE", "DEPLOYING", "SIEGE", "RAID", "WITHDRAW", "RETREAT", "MOVES_ON"]:
			continue
		var mind := HostMind.of(state, host)
		var at_m := _host_at_m(repo, state, host)
		if mode in ["DEPLOYING", "SIEGE", "RAID"] and mind != null and mind.target_id != "":
			at_m = EnemyTargets.target_point_m(repo, mind.target_kind, mind.target_id)
			seen_close = true
		elif mode == "MOVES_ON":
			at_m = EnemyTargets.target_point_m(repo, EnemyAi.KIND_TOWN, String(e["left"]))
			seen_close = true
		var at := ArmyRoute.metres_to_pack(repo, at_m)
		if facts.is_empty():
			first_at = at
		facts.append(Missive.Said.new("host@%s.%s" % [host, mode.to_lower()], Msg.make("letter.label.enemy"),
			letter_words("host_news_" + mode.to_lower(), {"place": Intel.place_label(repo, state, at)})))
	if facts.is_empty():
		return null
	return Missive.new("host_news", "credible" if seen_close else "rumour", state.absolute_day(),
		MapTarget.point(first_at), letter_words("host_news_title", {}), facts)


## A host's first foe's place in whole metres (code order); its home with none.
static func _host_at_m(repo: DataRepository, state: GameState, host: String) -> Vector2i:
	for c: String in EnemyAi.regiments_of(state, host):
		return state.foes[c].at()
	return EnemyAi.home_m(repo, state, host)


## Where a battle was fought, in words ("" with no event to ask).
static func battle_place(repo: DataRepository, state: GameState, e: Dictionary) -> Variant:
	return "" if e.is_empty() else BattleSystem.event_place_label(repo, state, e)


## The days a battle was fought, one or several made one (BattleLetters.fold), told through the fog:
## how the last of them went, OUR side's dead and wounded exactly, the enemy's together as our men
## count them (KnownStrength.fallen); no side's strength and no odds (they would give the enemy's
## strength away). Then a line for each regiment of OURS that lost men or changed its morale, never a
## foe's.
static func _round_facts(repo: DataRepository, state: GameState, e: Dictionary, place: Variant,
		facts: Array[Missive.Fact]) -> void:
	var id := int(e["battle_id"])
	var n := int(e["round"])
	var from := int(e.get("from_round", n))
	var results: Dictionary = e["results"]
	var own := [0, 0]
	var foe_men := 0
	var ours: Array = []
	for code: String in results:
		var r: Dictionary = results[code]
		if _is_theirs(repo, state, e, code):
			foe_men += int(r["dead"]) + int(r["wounded"])
			continue
		ours.append(code)
		own[0] += int(r["dead"])
		own[1] += int(r["wounded"])
	var fallen := KnownStrength.fallen(repo, foe_men)
	var told := {"round": n, "place": place, "tier": BattleSystem.outcome_word(repo, String(e["tier"])),
		"own_dead": own[0], "own_wounded": own[1], "foe_lo": int(fallen["lo"]), "foe_hi": int(fallen["hi"])}
	if from == n:
		facts.append(Missive.Said.new("round@%d.%d" % [id, n], Msg.make("letter.label.battle_day", {"day": n}), letter_words("battle_round", told)))
	else:
		told["from"] = from
		facts.append(Missive.Said.new("round@%d.%d-%d" % [id, from, n], Msg.make("letter.label.battle_days", {"from": from, "to": n}),
			letter_words("battle_rounds", told)))
	ours.sort()
	for code: String in ours:
		var r: Dictionary = results[code]
		var morale := int(r["morale"])
		if int(r["dead"]) + int(r["wounded"]) == 0 and morale == 0:
			continue
		facts.append(Missive.Said.new("loss@%d.%d.%s" % [id, n, code], Msg.make("letter.label.losses"), letter_words("battle_loss", {
			"unit": _fighter_label(repo, state, e, code), "dead": int(r["dead"]), "wounded": int(r["wounded"]),
			"morale": ("%+d" % morale).replace("-", "−") if morale != 0 else "0"})))


## A line for each unit that left the field in event `e` and is not in `gone` yet. One that broke
## here was told on the day it broke.
static func __left_facts(repo: DataRepository, state: GameState, e: Dictionary, on: int, gone: Dictionary, facts: Array[Missive.Fact]) -> void:
	for departure: Dictionary in e.get("left", []):
		var code := String(departure["code"])
		if gone.has(code) or (bool(departure.get("broke", false)) and String(departure["why"]) == "rout"):
			continue
		gone[code] = true
		facts.append(Missive.Said.new("left@%d.%d.%s" % [int(e["battle_id"]), on, code], Msg.make("letter.label.left_field"),
			letter_words("battle_left_" + String(departure["why"]), {"unit": _fighter_label(repo, state, e, code)})))


## How a battle ended, from the player's side: the template key.
static func _end_key(repo: DataRepository, state: GameState, e: Dictionary, round_ev: Dictionary) -> String:
	var winner := String(e["winner"])
	if String(e["why"]) == "rounds":
		return "battle_end_draw"
	if String(e["why"]) == "withdrawn":
		return _withdrawn_key(repo, state, e)
	if String(e["why"]) in BattleEnvoys.ENDS.values():
		return "battle_end_" + String(e["why"])
	if winner == "":
		return "battle_end_none"
	# who held the field: the winning side's regiments, as they fought (the
	# round's list) or, with no round today, as they stood at the end
	var codes: Array = round_ev.get(winner, e[winner])
	if codes.is_empty():
		return "battle_end_none"
	return "battle_end_lost" if _is_theirs(repo, state, e, String(codes[0])) else "battle_end_won"


## The duel line as a message: who called and was refused, or who bested whom and the loser's fate.
static func _duel_words(e: Dictionary, place: Variant) -> Dictionary:
	if String(e.get("refused_by", "")) != "":
		var crown_refused: bool = String(e["refused_by"]) == String(e["crown_side"])
		return letter_words("duel_refused_crown" if crown_refused else "duel_refused_foe",
			{"character": e["enemy"], "character_to": e["crown"], "place": place})
	var crown_won: bool = String(e["winner"]) == String(e["crown_side"])
	return letter_words("duel_fought", {"character": e["crown"] if crown_won else e["enemy"],
		"character_to": e["enemy"] if crown_won else e["crown"], "fate": e["fate"], "place": place})


## A battle ended "withdrawn" (BattleSystem's quiet end) by who drew off,
## from the units that left it: the enemy alone, held not won; the king's men
## alone, the enemy left holding the field; both, broken off.
static func _withdrawn_key(repo: DataRepository, state: GameState, e: Dictionary) -> String:
	var ours := false
	var theirs := false
	for departure: Dictionary in e.get("left", []):
		if _is_theirs(repo, state, e, String(departure["code"])):
			theirs = true
		else:
			ours = true
	if ours and theirs:
		return "battle_end_draw"
	return "battle_end_withdrawn_ours" if ours else "battle_end_withdrawn"


static func _first_mine(repo: DataRepository, state: GameState, e: Dictionary) -> String:
	var seen: Array = []
	for k: String in ["att", "def"]:
		seen.append_array(e.get(k, []))
	seen.append_array(e.get("codes", []))
	for departure: Dictionary in e.get("left", []):
		seen.append(departure["code"])
	if e.has("code"):
		seen.append(e["code"])
	if e.get("crown_code", "") != "":
		seen.append(e["crown_code"])
	for c: Variant in seen:
		if not _is_theirs(repo, state, e, String(c)):
			return String(c)
	return ""


static func _unit_label(repo: DataRepository, state: GameState, code: String) -> String:
	return Units.label_of(repo, code, state, code)


## Who a unit in battle event `e` is, {label, realm}: it may be off the roster since.
static func _fighter(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> Dictionary:
	var told: Dictionary = e.get("fighters", {})   # a declined contact's own
	return told[code] if told.has(code) else BattleReport.fighter(repo, state, int(e["battle_id"]), code)


static func _fighter_label(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> String:
	return String(_fighter(repo, state, e, code)["label"])


## Whether a unit in battle event `e` is the enemy's: in the field against us now, or
## off the roster since and another realm's when it fought.
static func _is_theirs(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> bool:
	if ArmySystem.is_foe(state, code):
		return true
	if Units.row(repo, code, state) != null:
		return false
	return not String(_fighter(repo, state, e, code)["realm"]) in ["", repo.resolve_realm("player_realm")]


## "A", "A and B", "A, B and C", in code order.
static func _battle_names(repo: DataRepository, state: GameState, e: Dictionary, codes: Array) -> Variant:
	var sorted: Array = codes.duplicate()
	sorted.sort()
	var labels: Array = sorted.map(func(c: Variant) -> String: return _fighter_label(repo, state, e, String(c)))
	if labels.size() <= 1:
		return "" if labels.is_empty() else String(labels[0])
	return Msg.make("words.and", {"items": labels.slice(0, labels.size() - 1), "last": String(labels[labels.size() - 1])})


## What a battle choice moved: a regiment's morale or supplies, or a metric of the realm.
static func __metric_word(repo: DataRepository, metric: String) -> Variant:
	if metric in ["morale", "supplies"]:
		return Msg.make("letter.label." + metric)
	return WorldLedger.label_of(repo, "metrics." + metric)

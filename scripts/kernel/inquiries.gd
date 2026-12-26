class_name Inquiries
extends RefCounted
## The Spymaster set on one person (COUNCIL_SYSTEM.md, "The Spymaster's inquiry"): the order
## CHARACTER_INVESTIGATE, and the letter that answers it some days later. One stands at a time
## (GameState.inquiry). Two rolls of state.rng, both on the day the letter is written: how much
## the Spymaster found out, and whether the person came to hear of it. Figures: the `inquiry_*`
## rows of data/council/balance.csv, and the lines a spy's report is held to
## (`spy_credible_threshold`, `spy_text_threshold`).

const ORDER := "CHARACTER_INVESTIGATE"
const SEAT := "spymaster"
const __KING := "you"


## What the Spymaster found out, as his letter tells it.
class Findings extends RefCounted:
	var who := ""
	var sure := false                ## he would swear to it; else it is hearsay
	var known: Array[String] = []    ## the factions the king knew the person to stand in
	var found: Array[String] = []    ## those the king learns of now
	var heard := 0                   ## what the person's opinion lost by hearing of it, 0 or less


## Why the order is refused, Msg.ok() when it may be given. It says nothing of what an inquiry
## would find.
static func refusal(repo: DataRepository, state: GameState, who: String) -> Dictionary:
	var spymaster := __spymaster(state)
	if spymaster == "":
		return Msg.make("order.refused.inquiry_no_spymaster")
	if state.inquiry != null:
		return Msg.make("order.refused.inquiry_under_way", {"character": state.inquiry.who})
	if who == __KING:
		return Msg.make("order.refused.inquiry_king")
	if who == spymaster:
		return Msg.make("order.refused.inquiry_himself", {"character": who})
	if not within_reach(repo, state, who):
		return Msg.make("order.refused.inquiry_out_of_reach", {"character": who})
	return Msg.ok()


## Whether the Spymaster's people can get near `who`: one of the king's own realm, at his court.
static func within_reach(repo: DataRepository, state: GameState, who: String) -> bool:
	return who != __KING and FactionSystem.at_court(state, who) \
		and (state.characters[who] as Character).kingdom == repo.resolve_realm("player_realm")


## The order to look into `who`, for their page.
static func offer(who: String) -> OrderOffer:
	return OrderOffer.new(ActionRequest.make(ORDER, {}, who), Msg.make("card.order.inquiry", {"character_upper": who}))


## The Spymaster begins. The ledger line, with the day his letter comes.
static func begin(repo: DataRepository, state: GameState, who: String) -> Effect:
	state.inquiry = Inquiry.of(who, state.absolute_day() + int(repo.bal("inquiry_days")))
	return Effect.Note.new("intel", begun(state))


## Whom the Spymaster looks into, and the day his letter comes: the inquiry that stands.
static func begun(state: GameState) -> Dictionary:
	return Msg.make("outcome.inquiry.begun",
		{"character": state.inquiry.who, "day": Calendar.date_of_day(state.inquiry.due_day)})


## The day of an inquiry: on its last the letter is written by whoever holds the seat now.
static func step_day(repo: DataRepository, state: GameState) -> void:
	if state.inquiry == null or state.absolute_day() < state.inquiry.due_day:
		return
	var who := state.inquiry.who
	state.inquiry = null
	var spymaster := __spymaster(state)
	if spymaster == "":
		__file(repo, state, InquiryLetter.ended(state, who, "letter.inquiry.no_spymaster"))
	elif spymaster == who:
		__file(repo, state, InquiryLetter.ended(state, who, "letter.inquiry.himself"))
	elif not within_reach(repo, state, who):
		__file(repo, state, InquiryLetter.ended(state, who, "letter.inquiry.gone"))
	else:
		__answer(repo, state, who, spymaster)


## The orders a filed letter offers now: to buy the person out of each faction it told of, at
## today's price, while the king still sees them there.
static func offers(repo: DataRepository, state: GameState, letter: Missive) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	for kept in letter.orders:
		var faction := String(kept.request.params["faction"])
		var who := String(kept.request.params["character"])
		if faction in FactionSystem.known_of(repo, state, who):
			out.append(FactionOrders.split_offer(repo, state, faction, who))
	return out


static func __answer(repo: DataRepository, state: GameState, who: String, spymaster: String) -> void:
	var quality := __quality(repo, state, spymaster, state.rng.randi_range(0, 999))
	var overheard := state.rng.randi_range(0, 999) < __chance_heard(repo, state, spymaster)
	var findings := Findings.new()
	findings.who = who
	if overheard:
		findings.heard = int(repo.bal("inquiry_heard_opinion"))
		(state.characters[who] as Character).change_opinion(findings.heard, Msg.make("opinion.reason.inquired"), state.tick)
	if quality < int(repo.bal("spy_text_threshold")):
		__file(repo, state, InquiryLetter.unclear(repo, state, findings))
		return
	findings.sure = quality >= int(repo.bal("spy_credible_threshold"))
	var seen := FactionSystem.known_of(repo, state, who)
	for faction in FactionSystem.all_of(state, who):
		if faction in seen:
			findings.known.append(faction)
		elif not state.factions[faction].members.has(spymaster):   # one of them himself says that he found nothing
			findings.found.append(faction)
			FactionSystem.find_out(repo, state, faction, who, Msg.make("faction.reason.found_out", {"character": spymaster}))
	__file(repo, state, InquiryLetter.report(repo, state, findings))


## How much he found out, 0..999: the roll, moved by his skill and by his own loyalty.
static func __quality(repo: DataRepository, state: GameState, spymaster: String, roll: int) -> int:
	var c: Character = state.characters[spymaster]
	return clampi(roll + __skill_worth(repo, c)
		+ (int(c.attributes.get("loyalty", 0)) - int(repo.bal("inquiry_middling_loyalty"))) * int(repo.bal("inquiry_loyalty_step")), 0, 999)


## How likely the person is to hear of it, per mille: less for a Spymaster of skill.
static func __chance_heard(repo: DataRepository, state: GameState, spymaster: String) -> int:
	return int(repo.bal("inquiry_heard_chance")) - __skill_worth(repo, state.characters[spymaster])


static func __skill_worth(repo: DataRepository, c: Character) -> int:
	return (int(c.skills.get("sk_intrigue", 0)) - int(repo.bal("inquiry_middling_skill"))) * int(repo.bal("inquiry_skill_step"))


static func __spymaster(state: GameState) -> String:
	return String(state.council.get(SEAT, ""))


static func __file(repo: DataRepository, state: GameState, letter: Missive) -> void:
	MissiveLog.add(repo, state, letter)

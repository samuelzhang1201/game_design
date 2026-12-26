class_name InquiryLetter
extends RefCounted
## The Spymaster's letter about one person (Inquiries): sentences, the king's figures inside them,
## then what counts most with the person. How sure he is opens it and is its column; one he can
## make nothing of reads the same whether or not there was something to find, and so does a false
## "nothing" and a true one. MissiveLog files it.

const KIND := "inquiry"
const __KNOWN := {"well": "letter.inquiry.thinks_well", "ill": "letter.inquiry.thinks_ill", "cool": "letter.inquiry.thinks_little"}
const __HEARSAY := {"well": "letter.inquiry.said_well", "ill": "letter.inquiry.said_ill", "cool": "letter.inquiry.said_little"}


static func report(repo: DataRepository, state: GameState, findings: Inquiries.Findings) -> Missive:
	var who := findings.who
	var person := {"character": who}
	var c: Character = state.characters[who]
	var words := __KNOWN if findings.sure else __HEARSAY
	var facts: Array[Missive.Fact] = [
		__sentence("sureness", "letter.inquiry.sure" if findings.sure else "letter.inquiry.hearsay", person),
		__sentence("opinion", String(words[__regard(repo, c)]), {"character": who, "opinion_signed": int(c.opinion)})]
	var orders: Array[OrderOffer] = []
	for faction in findings.known:
		facts.append(__stands(repo, who, faction, "letter.inquiry.stands_known"))
	for faction in findings.found:
		facts.append(__stands(repo, who, faction, "letter.inquiry.stands"))
	var stands := findings.known + findings.found
	if stands.is_empty():
		facts.append(__sentence("nothing", "letter.inquiry.nothing", person))
	facts.append(__sentence("loyalty", __loyalty(repo, c, not stands.is_empty()), person))
	for faction in stands:
		__offer_to_buy(facts, orders, repo, state, who, faction)
	__own_up(facts, findings)
	var weighs := __heaviest(c)
	if findings.sure and weighs != null:
		facts.append(Missive.Said.new("why", Msg.make("letter.label.inquiry_why", person),
			Msg.make("letter.text.inquiry_why", {"reason": weighs.reason, "change_signed": int(weighs.delta)})))
	return __letter(state, who, "credible" if findings.sure else "rumour", facts, orders)


## He learned nothing he can use.
static func unclear(repo: DataRepository, state: GameState, findings: Inquiries.Findings) -> Missive:
	var facts: Array[Missive.Fact] = [__sentence("unclear", "letter.inquiry.unclear",
		{"character": findings.who, "days": int(repo.bal("inquiry_days"))})]
	__own_up(facts, findings)
	return __letter(state, findings.who, "rumour", facts, [])


## An inquiry that came to nothing, and why (`key`, a letter.inquiry.* sentence).
static func ended(state: GameState, who: String, key: String) -> Missive:
	return __letter(state, who, "truth", [__sentence("ended", key, {"character": who})], [])


static func __stands(repo: DataRepository, who: String, faction: String, key: String) -> Missive.Fact:
	return __sentence("stands@" + faction, key, {"character": who, "faction": repo.factions[faction].named()})


## The order to buy the person out of a faction, and its price where the king may give it. The
## leader is not for sale.
static func __offer_to_buy(facts: Array[Missive.Fact], orders: Array[OrderOffer], repo: DataRepository, state: GameState,
		who: String, faction: String) -> void:
	if who == repo.factions[faction].leader:
		return
	orders.append(FactionOrders.split_offer(repo, state, faction, who))
	if Msg.is_ok(FactionOrders.split_refusal(repo, state, {"faction": faction, "character": who})):
		facts.append(__sentence("price@" + faction, "letter.inquiry.for_sale", {"character": who,
			"faction": repo.factions[faction].named(),
			"gold": MapRegiments.grouped(FactionOrders.price_of(repo, state, faction, who))}))


static func __own_up(facts: Array[Missive.Fact], findings: Inquiries.Findings) -> void:
	if findings.heard != 0:
		facts.append(__sentence("heard", "letter.inquiry.heard", {"character": findings.who, "lost": absi(findings.heard)}))


static func __regard(repo: DataRepository, c: Character) -> String:
	var line := int(repo.bal("inquiry_regard_line"))
	return "well" if c.opinion >= line else "ill" if c.opinion <= -line else "cool"


## Which side the person would choose; of one who stands in a faction (`stands`) and would still
## choose the crown, it is said as the surprise it is.
static func __loyalty(repo: DataRepository, c: Character, stands: bool) -> String:
	var loyalty := int(c.attributes.get("loyalty", 0))
	if loyalty >= int(repo.bal("inquiry_loyal")):
		return "letter.inquiry.loyal_even_so" if stands else "letter.inquiry.loyal"
	return "letter.inquiry.wavering" if loyalty >= int(repo.bal("inquiry_wavering")) else "letter.inquiry.disloyal"


## What moved the person's opinion of the king most, the newer of two alike; null for nothing.
static func __heaviest(c: Character) -> Change.Entry:
	var most: Change.Entry = null
	for entry in c.opinion_log:
		if not Msg.is_blank(entry.reason) and (most == null or absf(entry.delta) >= absf(most.delta)):
			most = entry
	return most


static func __sentence(key: String, said: String, params: Dictionary) -> Missive.Fact:
	return Missive.Said.new(key, "", Msg.make(said, params))


static func __letter(state: GameState, who: String, column: String, facts: Array[Missive.Fact], orders: Array[OrderOffer]) -> Missive:
	return Missive.new(KIND, column, state.absolute_day(), MapTarget.ledger("character"),
		Msg.make("letter.title.inquiry", {"character": who}), facts, orders)

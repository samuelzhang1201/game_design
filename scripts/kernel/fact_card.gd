class_name FactCard
extends RefCounted
## What the LEFT column says of one thing (CLAUDE.md, invariant 10): its name, whose arms it
## wears, its facts, and the orders the crown could give about it. A town, a province and a
## manor are a Land, a regiment an Army, a courier a Rider; a house's, a realm's and a
## faction's page is a plain card. Codes and messages (Msg), which the panel words
## (MapDetailPanel). Made anew each time it is asked for, and not saved.

## burg, province, manor, house, realm, faction, army or courier: which sections of
## data/screens/ui/fact_card_sections.csv its facts stand under.
var kind := ""
var code := ""
var title: Variant = ""       ## a data label or a message, as every text here
var subtitle: Variant = ""
var kingdom_code := ""
var house := ""               ## the house whose arms it wears, "" for none
var initial := ""             ## the letter on its shield where no arms are painted
var facts: Array[Fact] = []
var actions: Array[OrderOffer] = []
var ask: Variant = ""         ## what ASK would ask a minister about it, "" for nothing


func _init(p_kind: String, p_code: String, p_title: Variant, p_kingdom: String, p_initial_of: String) -> void:
	kind = p_kind
	code = p_code
	title = p_title
	kingdom_code = p_kingdom
	initial = p_initial_of.substr(0, 1)


## Adds a fact by its code; `leads_to` the page its value opens, null for none.
func say(p_code: String, text: Variant, leads_to: MapTarget = null) -> void:
	var f := Fact.new(p_code, text)
	f.leads_to = leads_to
	facts.append(f)


## Adds a fact named by a message: a line of a log, a regiment's conduct.
func tell(label: Variant, text: Variant) -> void:
	var f := Fact.new("", text)
	f.label = label
	facts.append(f)


## The first fact of that code, null for none.
func fact(p_code: String) -> Fact:
	for f in facts:
		if f.code == p_code:
			return f
	return null


## One fact.
class Fact extends RefCounted:
	var code := ""                ## named by `card.field.<code>`; "" for one its label names
	var label: Variant = ""       ## its name where the code's own does not serve
	var text: Variant = ""
	var leads_to: MapTarget = null   ## the page its value opens, null for none

	func _init(p_code: String, p_text: Variant) -> void:
		code = p_code
		text = p_text


## A fact with an icon, named by its code's row of data/screens/ui/resource_icons.csv: a
## short value, and the whole of it in the tooltip.
class Stat extends Fact:
	var tooltip: Variant = ""
	var warns := false            ## written in the card's warning ink
	var bare := ""                ## a month's figure alone, for under a heading that says it is a month's

	func _init(p_code: String, p_text: Variant, p_tooltip: Variant, p_named := "") -> void:
		super(p_code, p_text)
		tooltip = p_tooltip
		if p_named != "":
			label = Msg.make("card.field." + p_named)

	## Whole units a month ("217/mo").
	static func month(p_code: String, amount: int, p_tooltip: Variant) -> Stat:
		var s := Stat.new(p_code, Msg.make("card.per_month", {"count": amount}), p_tooltip)
		s.bare = str(amount)
		return s


## What the crown knows of a fact it cannot see for itself (Intel.fact).
class Estimate extends Fact:
	var tag: Variant = ""         ## the letter it came from and its day; "" for common knowledge
	var column := ""              ## the board's column the letter stands in, "" for none


## A good a place makes.
class Good extends RefCounted:
	var good := ""
	var label: Variant = ""
	var units := 0.0
	var tag := ""                 ## the row of resource_icons.csv it is drawn by, "" for none


## A good a manor makes in a month (ManorEconomy): whole units, and what they are worth.
class Output extends Good:
	var gold := 0
	var pool := ""


## A town's, a province's or a manor's card.
class Land extends FactCard:
	var known := ""               ## Intel.level: "full" inside the crown's sight, else "general" or "basic"
	var center := Vector2.ZERO    ## in pack px
	var estimates: Array[Estimate] = []   ## what is known of land the crown does not see in full
	var features: Array[String] = []      ## keys of resource_icons.csv
	var production: Array[Good] = []      ## most units first
	var wealth := 0.0
	var treasury := 0.0

	func is_full() -> bool:
		return known == "full"


## A manor's card (MANOR_SYSTEM.md §3).
class Manor extends Land:
	var cell := -1
	var estate := ""              ## "<focus>_<tier>", for its painting (CardArt); "" for none
	var stats: Array[Stat] = []
	var rates: Array[Output] = [] ## what it makes a month, most units first
	var slot_count := 0
	var slots: Array[Slot] = []   ## the slots taken: what stands, then what is being built

	## What stands or is being built under that code, null for nothing.
	func slot(building: String) -> Slot:
		for s in slots:
			if s.building == building:
				return s
		return null

	func stat(p_code: String) -> Stat:
		return FactCard.stat_of(stats, p_code)


## A manor's slot with a building in it.
class Slot extends RefCounted:
	var building := ""
	var days_left := -1           ## the days a work has still to run, -1 for a building that stands
	var artisan_pct := 0          ## how much the province's artisans hurry a work
	var idle: Variant = ""        ## why it stands idle, "" for one at work
	var pull_down: OrderOffer = null   ## null where the crown may not order it

	func is_work() -> bool:
		return days_left >= 0


## A regiment's card, or a ghost's (Sighting).
class Army extends FactCard:
	var piece := ""               ## for its painting (CardArt), "" for none
	var stats: Array[Stat] = []
	var group: Group = null   ## the army it marches with, null for none

	func stat(p_code: String) -> Stat:
		return FactCard.stat_of(stats, p_code)


## A courier's card.
class Rider extends FactCard:
	var courier_kind := ""
	var foul_weather := false     ## which painting he has (CardArt)


static func stat_of(stats: Array[Stat], p_code: String) -> Stat:
	for s in stats:
		if s.code == p_code:
			return s
	return null


## What a card shows of an army that marches as one (ArmyGroups).
class Group:
	extends RefCounted

	var id := ""
	var name := ""
	var codes: Array[String] = []
	## The regiments' names, in the order of `codes`.
	var labels: Array[String] = []
	var men := 0
	## What the slowest of them covers in a day.
	var slowest_km := 0.0

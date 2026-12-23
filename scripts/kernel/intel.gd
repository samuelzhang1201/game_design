class_name Intel
extends RefCounted
## The one place that decides what the player knows. A caller hands over the
## TRUE value and gets back what may be shown: exact for land the crown
## controls; else the newest report's estimate; else, in the player's own
## realm, a word; else (abroad) only who holds it, the stance and a wealth
## word. DEV MODE (dev_all, set by GameRoot) sees everything.

static var dev_all := false

## The keys a
## manor's report may answer for its whole province.
const PROVINCE_KEYS := ["stance", "wealth"]
## The word for the letter a report's fact came by, by its kind; any other is "a letter".
const REPORT_WORDS := {"spy": "intel.source.spy", "audit": "intel.source.audit", "scout": "intel.source.scout",
	"contact": "intel.source.scout", "battle": "intel.source.battle", "king_report": "intel.source.battle",
	"rumour": "intel.source.rumour"}



static func province_of(repo: DataRepository, state: GameState, subj: Dictionary) -> String:
	match String(subj.get("kind", "")):
		"province":
			return String(subj.get("code", ""))
		"manor":
			return MapManors.province_of(repo, int(subj.get("cell", -1)), state)
		"burg":
			return String((repo.burgs.get(String(subj.get("code", "")), {}) as Dictionary).get("province_code", ""))
	var cell := MapEconomy.cell_at(repo, Vector2(float(subj.get("x", 0)), float(subj.get("y", 0))))
	return MapManors.province_of(repo, cell, state) if cell >= 0 else ""


static func level(repo: DataRepository, state: GameState, subj: Dictionary) -> String:
	if dev_all:
		return "full"
	var realm := repo.resolve_realm("player_realm")
	if String(subj.get("kind", "")) == "regiment":
		var reg := Units.row(repo, String(subj["code"]), state)
		return "full" if String(reg.get("kingdom_code", "")) == realm else "basic"
	var prov := province_of(repo, state, subj)
	if prov == "":
		return "basic"
	if prov in MapManors.controlled_provinces(repo, state):
		return "full"
	return "general" if MapOwnership.owner_of(repo, state, prov) == realm else "basic"


## The own realm's stance code (no diplomacy row names it).
const OUR_REALM := "ours"
## Each stance code's words: the code is what logic matches (Forage,
## SupplyLines' hostile stances), the word is what a screen shows.
const STANCE_WORDS := {OUR_REALM: "diplomacy.stance.ours", "Enemy": "diplomacy.stance.enemy",
	"Neutral": "diplomacy.stance.neutral", "Suspicion": "diplomacy.stance.suspicion",
	"Rival": "diplomacy.stance.rival", "Friendly": "diplomacy.stance.friendly", "Ally": "diplomacy.stance.ally",
	"Suzerain": "diplomacy.stance.suzerain", "Vassal": "diplomacy.stance.vassal",
	"Unknown": "diplomacy.stance.unknown"}
## An older save's letter may say "unclear" as a String.
const UNCLEAR_LEGACY := "unclear"


## A kingdom's diplomatic stance toward the crown, as a code: OUR_REALM; with
## a state that keeps the kingdom's record, the band of its standing
## (ForeignCourts.band); else the pack's diplomacy row's `stance`, or
## "Unknown". Its words are stance_word's.
static func stance_of(repo: DataRepository, state: GameState, kingdom: String) -> String:
	var realm := repo.resolve_realm("player_realm")
	if kingdom == realm:
		return OUR_REALM
	if state != null and state.realms.has(kingdom):
		return ForeignCourts.band(state, kingdom)
	var row: Dictionary = repo.world_table("political", "diplomacy").get("%s>%s" % [realm, kingdom], {})
	return String(row.get("stance", "Unknown"))


## A stance code's words, a message.
static func stance_word(code: String) -> Dictionary:
	return Msg.make(String(STANCE_WORDS.get(code, "diplomacy.stance.unknown")))


## What a fact the crown cannot make out says, a message.
static func unclear() -> Dictionary:
	return Msg.make("intel.unclear")


## Whether a fact's text says it could not be made out (a message, or an
## older save's String).
static func is_unclear(text: Variant) -> bool:
	return Msg.key_of(text) == "intel.unclear" or (text is String and String(text) == UNCLEAR_LEGACY)


## 0 poor, 1 middling, 2 rich: the province's tier as the STATE holds it —
## settled by TickEngine right after the month's economy, never computed here on
## demand, so no reader (a card the player opens, say) can decide when the
## month's figures are sampled and what a spy's saved report then says. 1 for a
## province (or a state) with none.
static func wealth_tier(_repo: DataRepository, state: GameState, province: String) -> int:
	return int(state.wealth_tiers.get(province, 1)) if state != null else 1


## Every province's tier from the state as it stands: its tax per person
## against every province's terciles, in code order. Pure.
static func compute_wealth_tiers(repo: DataRepository, state: GameState) -> Dictionary:
	var rates: Array = []
	var per: Dictionary = {}
	var codes := repo.provinces.keys()
	codes.sort()
	for c: String in codes:
		var people := RealmEconomy.figure(repo, state, "economy.provinces.%s.rural_population" % c) \
			+ RealmEconomy.figure(repo, state, "economy.provinces.%s.urban_population" % c)
		if people <= 0:
			continue
		@warning_ignore("integer_division")  # gold per 1000 people, whole
		var rate := int(RealmEconomy.province(repo, state, c)["tax"]) * 1000 / people
		per[c] = rate
		rates.append(rate)
	rates.sort()
	var out: Dictionary = {}
	for c: String in per:
		out[c] = tercile_of(rates, int(per[c]))
	return out


## The month's settlement of the tiers into the state (TickEngine.advance,
## and a new campaign's first state).
static func settle_wealth_tiers(repo: DataRepository, state: GameState) -> void:
	state.wealth_tiers = compute_wealth_tiers(repo, state)


## A save written before the tiers were state carries none: compute them
## once, from the loaded state (the kernel's load_campaign).
static func ensure_wealth_tiers(repo: DataRepository, state: GameState) -> void:
	if state != null and state.wealth_tiers.is_empty():
		settle_wealth_tiers(repo, state)


## A kingdom's tier: the mean of the settled tiers of
## the provinces it holds now, rounded half up; 1 for a kingdom with none.
static func kingdom_wealth_tier(repo: DataRepository, state: GameState, kingdom: String) -> int:
	var provs := MapOwnership.provinces_of(repo, state, kingdom)
	if provs.is_empty():
		return 1
	var total := 0
	for p: String in provs:
		total += wealth_tier(repo, state, p)
	@warning_ignore("integer_division")  # whole tiers, half up
	return clampi((total * 2 + provs.size()) / (provs.size() * 2), 0, 2)


## The tercile (0/1/2) of value v within sorted_rates. A tie takes the
## MIDDLE rank of its run, so a run of equal values never all falls into the
## lowest tier: [1,1,1,1,1,2,2,2,3] -> 1:0, 2:2, 3:2.
static func tercile_of(sorted_rates: Array, v: int) -> int:
	var n := sorted_rates.size()
	if n == 0:
		return 1
	var first := sorted_rates.find(v)
	var last := sorted_rates.rfind(v)
	@warning_ignore("integer_division")
	var rank := (first + last) / 2
	@warning_ignore("integer_division")
	return clampi(rank * 3 / n, 0, 2)


## A wealth tier as a message: the tier's code (intel_facts.csv `tiers`)
## names its line, intel.wealth.<code>.
static func wealth_word(repo: DataRepository, tier: int) -> Variant:
	var tiers: PackedStringArray = (repo.intel_facts.get("wealth", {}) as Dictionary).get("tiers", PackedStringArray())
	return Msg.make("intel.wealth." + tiers[clampi(tier, 0, tiers.size() - 1)]) if not tiers.is_empty() else str(tier)


## A headcount as the crown has heard it, a message: a handful, hundreds,
## thousands, many thousands.
static func magnitude(repo: DataRepository, n: int) -> Dictionary:
	if n < int(repo.bal("intel_magnitude_hundreds")):
		return Msg.make("intel.magnitude.handful")
	if n < int(repo.bal("intel_magnitude_thousands")):
		return Msg.make("intel.magnitude.hundreds")
	if n < int(repo.bal("intel_magnitude_many")):
		return Msg.make("intel.magnitude.thousands")
	return Msg.make("intel.magnitude.many")


static func num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


static func place_label(repo: DataRepository, state: GameState, px: Vector2) -> Variant:
	var cell := MapEconomy.cell_at(repo, px)
	if cell < 0 or not MapManors.is_manor(repo, cell):
		return Msg.make("intel.open_sea")
	var prov := MapManors.province_of(repo, cell, state)
	if prov == "":  # the wildlands: no province to name
		return MapManors.label_of(repo, cell)
	return "%s (%s)" % [MapManors.label_of(repo, cell), String(repo.provinces.get(prov, {}).get("label", prov))]


## What may be shown of one fact about a subject.
static func fact(repo: DataRepository, state: GameState, subj: Dictionary, key: String,
		exact: Variant) -> Dictionary:
	var lvl := level(repo, state, subj)
	var today := state.absolute_day() if state != null else 0
	if lvl == "full":
		return {"text": _show(repo, key, exact), "source": Msg.make("intel.source.own_records"), "day": today, "column": "truth"}
	var m := estimate(repo, state, subj, key)
	if not m.is_empty():
		return m
	if key in ["holder", "stance", "wealth"]:
		return {"text": _show(repo, key, exact), "source": Msg.make("intel.source.common_knowledge"), "day": today, "column": ""}
	if lvl == "general" and exact is int:
		return {"text": magnitude(repo, int(exact)), "source": Msg.make("intel.source.common_knowledge"), "day": today, "column": ""}
	return {"text": "—", "source": "", "day": today, "column": ""}


static func _show(repo: DataRepository, key: String, v: Variant) -> Variant:
	if key == "wealth":
		return wealth_word(repo, int(v))
	if key == "stance":
		return stance_word(String(v))
	return num(int(v)) if v is int else String(v)


## A fact dictionary's own words: an exact number, a span as "≈ lo–hi", or
## its own text (a String, or the message of a words fact, which the screen
## words). Public — panels outside this file render a report's fact
## the same way `fact()` does.
static func text_of(f: Dictionary) -> Variant:
	if f.has("exact"):
		# an audit's fact carries the governor's word too (AuditWriter): the
		# letter names it when the truth is not what he said
		if f.has("claimed") and int(f["claimed"]) != int(f["exact"]):
			return Msg.make("intel.reported", {"exact": num(int(f["exact"])), "claimed": num(int(f["claimed"]))})
		return num(int(f["exact"]))
	if f.has("lo"):
		# no width: one number, and a count of nobody is "none" (not "≈ 0–0")
		if int(f["lo"]) == int(f["hi"]):
			return Msg.make("intel.none") if int(f["lo"]) == 0 else Msg.make("intel.about", {"figure": num(int(f["lo"]))})
		return Msg.make("intel.span", {"lo": num(int(f["lo"])), "hi": num(int(f["hi"]))})
	return f.get("text", "—")


## The newest report carrying `key` about `subj` (see `_latest`'s own
## matching rules), rendered as `fact()` would: {text, source, day, column},
## or {} when no report answers. Public — a caller that already knows its
## subject is not `full` (a table row, say) can ask for a report's estimate
## directly rather than reaching into `_latest` and `text_of` itself.
static func estimate(repo: DataRepository, state: GameState, subj: Dictionary, key: String) -> Dictionary:
	var m := _latest(repo, state, subj, key)
	if m.is_empty():
		return {}
	return {"text": text_of(m["fact"]), "source": Msg.make(String(REPORT_WORDS.get(String(m["kind"]), "intel.source.letter"))), "day": int(m["day"]),
		"column": String(m["column"])}


## The newest letter carrying `key` about this subject:
## - tier 1: a manor query matches a report whose own subject is a manor of
##   the SAME cell; a town (burg) query resolves to its cell
##   (MapEconomy.burg_cells) and matches a report on that cell the same way
##   (the town card asks for `town_people`, never the manor's
##   own `people`);
## - tier 2: a province query matches a report whose subject lies in that
##   same province — but a manor's report answers its province only in the
##   province's own words (PROVINCE_KEYS: stance, wealth); its people, tax,
##   output and holder are that one manor's and answer only a query about
##   the same manor;
## - tier 3 (distance): only a report whose subject kind is "point", within
##   intel_match_km of the query's point AND in the SAME province as the
##   query (both province_of non-empty and equal). A manor or province
##   report never answers a different manor or province merely by distance
##   (two provinces' centers can sit a few px apart on the pack).
## A words fact that reads "unclear" (a poor spy's holder, stance or wealth)
## answers nothing: those are always given, so the next report or common
## knowledge speaks instead (the letter itself still says it).
static func _latest(repo: DataRepository, state: GameState, subj: Dictionary, key: String) -> Dictionary:
	if state == null:
		return {}
	var prov := province_of(repo, state, subj)
	var qkind := String(subj.get("kind", ""))
	var qcell := int(subj.get("cell", -2))
	if qkind == "burg":
		qcell = int(MapEconomy.burg_cells(repo).get(String(subj.get("code", "")), -2))
	var reach := repo.bal("intel_match_km") * 1000.0 / float(ArmyRoute.metres_per_pack_px(repo))
	var here := Vector2(float(subj.get("x", 0)), float(subj.get("y", 0)))
	var best: Dictionary = {}
	for m: Dictionary in state.missives:
		if not best.is_empty() and int(m["id"]) < int(best["id"]):
			continue
		var f: Dictionary = {}
		for x: Dictionary in m["facts"]:
			if String(x["key"]) == key and not is_unclear(x.get("text", "")):
				f = x
		if f.is_empty():
			continue
		var ms: Dictionary = m["subject"]
		var mkind := String(ms.get("kind", ""))
		if mkind == "ledger":
			# An audit's letter (LEDGER_AUDIT) is about a governed flow, never
			# a place — its subject carries no cell and sits at (0,0), which
			# province_of's point fallback would otherwise resolve to
			# whatever cell sits at the map's origin. Never let it stand in
			# for a place's own estimate.
			continue
		var hit := false
		if qkind in ["manor", "burg"] and mkind == "manor" and qcell >= 0 \
				and int(ms.get("cell", -1)) == qcell:
			hit = true
		elif qkind == "province" and prov != "" and province_of(repo, state, ms) == prov \
				and (mkind != "manor" or key in PROVINCE_KEYS):
			hit = true
		elif mkind == "point" and prov != "" \
				and province_of(repo, state, ms) == prov \
				and here.distance_to(Vector2(float(ms.get("x", 0)), float(ms.get("y", 0)))) <= reach:
			hit = true
		if hit:
			best = {"id": int(m["id"]), "kind": String(m["kind"]), "day": int(m["day"]),
				"column": String(m["column"]), "fact": f}
	return best

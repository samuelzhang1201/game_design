class_name ChangeLog
extends RefCounted
## A log says what changed, when and why, oldest first. Every log is an Array[Change.Entry], in the
## state, on a person or in a record: StateRecord copies, saves and hashes it like any list of
## records, and an entry is never written again. This is what the logs share.

## What a line of `state.manor_log` says happened to a manor. `from` and `to` are its holders, its
## provinces, or the building or focus it got (`to`); its `delta` the days a work takes or was cut
## by, and the gold a building pulled down gave back.
const OWNER := "owner"
const ANNEXED := "annexed"
const FOCUS := "focus"
const BUILT := "built"
const BEGUN := "begun"
const RUSHED := "rushed"
const DEMOLISHED := "demolished"

## The names a line had before every log wrote the same ones, and what they are now.
const __OLD_NAMES := {"attribute": "about", "path": "about", "province": "about", "cell": "about", "group": "about",
	"change": "kind", "annexed_from": "from", "annexed_to": "to", "building": "to", "focus": "to", "codes": "to",
	"value": "to", "from_tier": "from", "to_tier": "to", "begun": "delta", "rushed": "delta", "demolished": "delta"}
## What such a line of the manors' log said by the names it had.
const __OLD_KINDS := {"annexed_from": ANNEXED, "focus": FOCUS, "begun": BEGUN,
	"rushed": RUSHED, "demolished": DEMOLISHED, "building": BUILT, "from": OWNER}


## Writes `entry` at the end; the newest `keep` lines stay, every one for 0.
static func add(log: Array[Change.Entry], entry: Change.Entry, keep := 0) -> void:
	log.append(entry)
	if keep > 0 and log.size() > keep:
		log.assign(log.slice(log.size() - keep))


## The newest line about `about`, of `kind` where one is named; null for none.
static func last(log: Array[Change.Entry], about: String, kind := "") -> Change.Entry:
	for i in range(log.size() - 1, -1, -1):
		if log[i].about == about and (kind == "" or log[i].kind == kind):
			return log[i]
	return null


## Fills the empty `log` from a saved one, an older save's too.
static func read(saved: Array, log: Array[Change.Entry]) -> void:
	StateRecord.load_list(saved.map(__renamed), log)


## For a save from before a log's reasons were messages: each one, a sentence then, becomes
## Msg.legacy, shown as written and never mapped to a key (I18N.md §7).
static func keep_sentences(log: Array[Change.Entry]) -> void:
	for entry in log:
		entry.reason = Msg.legacy(String(entry.reason)) if entry.reason is String else entry.reason


static func __renamed(row: Dictionary) -> Dictionary:
	if row.has("about") or not row.keys().any(func(key: String) -> bool: return key in __OLD_NAMES):
		return row
	var out := {}
	if row.has("cell"):
		for key: String in __OLD_KINDS:
			if row.has(key):
				out["kind"] = __OLD_KINDS[key]
				break
	for key: String in row:
		var now: String = __OLD_NAMES.get(key, key)
		out[now] = int(row[key]) if now == "delta" and key != "delta" else str(row[key]) if key in __OLD_NAMES else row[key]
	if row.has("axis"):
		out["about"] = DevelopmentTier.path_of(row["realm"], row["axis"])
	for gone: String in ["axis", "realm", "day"]:   # an army's line had the day of the month, which nothing read
		out.erase(gone)
	return out

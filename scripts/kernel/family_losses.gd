class_name FamilyLosses
extends RefCounted
## What a noble house feels when its kin die or are taken in battle. Pure and replay-safe:
## the same loss id returns its saved result; a different request under it is refused.

const CAUSES := {"dead": "dead", "captured_current": "captured"}
## The words of a loss's cause and of who was lost: a noble of the family's following, or one of its own named kin.
## `captured` words the opinions of older saves; a capture now has its own line, which names no order.
const CAUSE_WORDS := {"dead": "opinion.reason.family_loss_dead", "captured": "opinion.reason.family_loss_captured"}
const PART_WORDS := {"cadre": "opinion.reason.family_loss_cadre", "named": "opinion.reason.family_loss_named"}

## `changes` are MilitaryRoster transition rows {cohort_id, from, to, count}; `context` names
## {place, order}. Returns the applied rows [{family, person, delta, reason}] or {error}.
static func consume(repo: DataRepository, state: GameState, loss_id: String, changes: Array, context: Dictionary) -> Variant:
	if loss_id.strip_edges().is_empty():
		return {"error": Msg.diag("family_losses.no_id")}
	var key := "family:" + loss_id
	var request := {"changes": changes.duplicate(true), "context": context.duplicate(true)}
	if state.military_events.has(key):
		var saved: Dictionary = state.military_events[key]
		if saved.get("request", null) != request:
			return {"error": Msg.diag("family_losses.id_reused", {"loss_id": loss_id})}
		return (saved["result"] as Array).duplicate(true)
	var rows := rows_for(repo, state, changes, context)
	for row: Dictionary in rows:
		(state.characters[String(row["person"])] as Character).change_opinion(int(row["delta"]), row["reason"], state.tick)
	state.military_events[key] = {"request": request, "result": rows.duplicate(true)}
	return rows


## What `consume` would charge for `changes` now, without charging it: the rows
## [{family, person, delta, reason}], by family, then person, then the kind of loss. Pure.
static func rows_for(repo: DataRepository, state: GameState, changes: Array, context: Dictionary) -> Array:
	# family -> "cause|kind" -> heads
	var tally: Dictionary = {}
	for change: Dictionary in changes:
		var cohort: MilitaryCohort = state.military_cohorts.get(String(change.get("cohort_id", "")))
		var cause: String = CAUSES.get(String(change.get("to", "")), "")
		var from := String(change.get("from", ""))
		if cohort == null or cohort.identity != "noble" or cause == "" or cohort.family_name == "" or not from in ["fit", "wounded"]:
			continue
		var family := cohort.family_name
		var slot := cause + "_" + ("named" if cohort.person_id != "" else "cadre")
		if not tally.has(family):
			tally[family] = {}
		tally[family][slot] = int(tally[family].get(slot, 0)) + int(change.get("count", 0))
	var realm := repo.resolve_realm("player_realm")
	var ids: Array = state.characters.keys()
	ids.sort()
	var families: Array = tally.keys()
	families.sort()
	var rows: Array = []
	for family: String in families:
		var slots: Array = tally[family].keys()
		slots.sort()
		for person: String in ids:
			var character: Character = state.characters[person]
			if character.family_name != family or character.kingdom != realm:
				continue
			for slot: String in slots:
				var heads := int(tally[family][slot])
				var delta := heads * int(repo.bal("family_loss_opinion_" + slot))
				if delta == 0:
					continue
				var parts := slot.split("_")
				var said := {"family": family, "heads": heads, "part": Msg.make(PART_WORDS[String(parts[1])], {"n": heads}),
					"place": context.get("place", Msg.make("prisoner.the_field"))}
				var reason := Msg.make("opinion.reason.family_captured", said)
				if String(parts[0]) != "captured":
					said["kind"] = Msg.make(CAUSE_WORDS[String(parts[0])])
					said["order"] = __order(repo, context.get("order", Msg.make("battle.reason.no_order")))
					reason = Msg.make("opinion.reason.family_losses", said)
				rows.append({"family": family, "person": person, "delta": delta, "reason": reason})
	return rows


## The order they were lost under: a message as it is, an order's code by its label.
static func __order(repo: DataRepository, order: Variant) -> Variant:
	return order if Msg.is_message(order) else BattleOrders.word(repo, String(order))

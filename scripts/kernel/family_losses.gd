class_name FamilyLosses
extends RefCounted
## What a noble house feels when its kin die or are taken in battle. A loss is charged once:
## its id is a PersonnelReceipt, "family:<id>".

const CAUSES := {"dead": "dead", "captured_current": "captured"}
## The words of a loss's cause and of who was lost: a noble of the family's following, or one of its own named kin.
## `captured` words the opinions of older saves; a capture now has its own line, which names no order.
const CAUSE_WORDS := {"dead": "opinion.reason.family_loss_dead", "captured": "opinion.reason.family_loss_captured"}
const PART_WORDS := {"cadre": "opinion.reason.family_loss_cadre", "named": "opinion.reason.family_loss_named"}

## The loss was charged, or why not.
class Charged:
	extends Answer

	var rows: Array[Grief] = []   ## empty for a loss charged before


## What one of the crown's people thinks of it that their family lost men: a row of a battle's
## report (BattleRecord.family_changes).
class Grief:
	extends StateRecord
	const ALWAYS: Array[String] = ["family", "person", "delta", "reason"]
	var family := ""
	var person := ""
	var delta := 0
	var reason: Variant = ""

	func _init(p_family := "", p_person := "", p_delta := 0, p_reason: Variant = "") -> void:
		family = p_family
		person = p_person
		delta = p_delta
		reason = p_reason

	func _always() -> Array[String]:
		return ALWAYS


## `moves` are the men lost; `context` names
## {place, order}.
static func consume(repo: DataRepository, state: GameState, loss_id: String, moves: Array[MenMove.OfCohort], context: Dictionary) -> Charged:
	var charged := Charged.new()
	if loss_id.strip_edges().is_empty():
		charged.error = Msg.diag("family_losses.no_id")
		return charged
	var key := "family:" + loss_id
	var request := {"changes": StateRecord.save_list(moves), "context": context.duplicate(true)}
	var repeated := PersonnelReceipt.repeated(state, key, request)
	if repeated != null:
		charged.error = repeated.error
		return charged
	charged.rows = rows_for(repo, state, moves, context)
	for row in charged.rows:
		(state.characters[row.person] as Character).change_opinion(row.delta, row.reason, state.tick)
	PersonnelReceipt.file(state, key, request)
	return charged


## What `consume` would charge for `moves` now, without charging it: by family, then person, then
## the kind of loss. Pure.
static func rows_for(repo: DataRepository, state: GameState, moves: Array[MenMove.OfCohort], context: Dictionary) -> Array[Grief]:
	# family -> "cause|kind" -> heads
	var tally: Dictionary = {}
	for move in moves:
		var cohort: MilitaryCohort = state.military_cohorts.get(move.cohort_id)
		var cause: String = CAUSES.get(move.to, "")
		if cohort == null or cohort.identity != "noble" or cause == "" or cohort.family_name == "" or not move.from in ["fit", "wounded"]:
			continue
		var family := cohort.family_name
		var slot := cause + "_" + ("named" if cohort.person_id != "" else "cadre")
		if not tally.has(family):
			tally[family] = {}
		tally[family][slot] = int(tally[family].get(slot, 0)) + move.count
	var realm := repo.resolve_realm("player_realm")
	var ids: Array = state.characters.keys()
	ids.sort()
	var families: Array = tally.keys()
	families.sort()
	var rows: Array[Grief] = []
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
				rows.append(Grief.new(family, person, delta, reason))
	return rows


## The order they were lost under: a message as it is, an order's code by its label.
static func __order(repo: DataRepository, order: Variant) -> Variant:
	return order if Msg.is_message(order) else BattleOrders.word(repo, String(order))

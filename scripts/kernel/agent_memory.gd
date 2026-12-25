class_name AgentMemory
extends StateRecord
## What one character remembers being told: a row of GameState.agent_memory by their id. Distinct
## from KnowledgeBase: remembering that the king said a thing is not the same as believing it,
## and belief is ClaimLedger's business. This unit only records that words
## were spoken, to whom, and in whose company. A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4); its row in the save is the list of its exchanges
## (save_all, load_all). Deterministic, no RNG, no Nodes.

const ALWAYS: Array[String] = ["exchanges"]

## Oldest first, capped at council/balance.csv's memory_exchanges_kept.
var exchanges: Array[Exchange] = []


func _always() -> Array[String]:
	return ALWAYS


## Words spoken in a character's hearing.
class Exchange:
	extends StateRecord

	const OF_WORDS: Array[String] = ["tick", "location", "speaker", "text", "audience"]

	var tick := 0
	var location := ""
	var speaker := ""  ## "you" for the ruler
	var text := ""
	## The whole set addressed, so a character can tell a private word from one spoken in front of
	## the room: the same sentence means different things depending on who else heard it.
	var audience: Array[String] = []


	func _always() -> Array[String]:
		return OF_WORDS


	func was_private() -> bool:
		return audience.size() <= 1


## Records one utterance against one listener. Silently ignores an unknown
## character or blank text: callers iterate an audience that may contain ids
## a given campaign no longer has.
static func remember(data: DataRepository, state: GameState, char_id: String,
		speaker: String, text: String, audience: Array, location: String,
		tick: int) -> void:
	if not state.characters.has(char_id) or text.strip_edges() == "":
		return
	var heard := Exchange.new()
	heard.tick = tick
	heard.location = location
	heard.speaker = speaker
	heard.text = text.strip_edges()
	heard.audience.assign(audience)
	if not state.agent_memory.has(char_id):
		state.agent_memory[char_id] = AgentMemory.new()
	(StateRecord.edit(state.agent_memory, char_id) as AgentMemory).keep_newest(heard, int(data.bal("memory_exchanges_kept")))


func keep_newest(heard: Exchange, cap: int) -> void:
	touch()
	exchanges.append(heard)
	while exchanges.size() > cap:
		exchanges.pop_front()


## This character's remembered exchanges, oldest first. Empty when they have
## never been spoken to.
static func exchanges_for(state: GameState, char_id: String) -> Array[Exchange]:
	return state.agent_memory[char_id].exchanges if state.agent_memory.has(char_id) else ([] as Array[Exchange])


## Prompt-ready recap for this character's LLM context: what was said in
## their hearing — the ruler's words, their own replies, and other speakers
## — and whether it was said in private or in company.
static func describe_for(state: GameState, char_id: String) -> String:
	var lines: Array = []
	for heard in exchanges_for(state, char_id):
		var company := "privately" if heard.was_private() else "with others present"
		if heard.speaker == "you":
			lines.append('You were told, %s: "%s"' % [company, heard.text])
		elif heard.speaker == char_id:
			lines.append('You replied, %s: "%s"' % [company, heard.text])
		else:
			var who := heard.speaker
			if state.characters.has(who):
				who = state.characters[who].display_name
			lines.append('%s said, %s: "%s"' % [who, company, heard.text])
	return "\n".join(lines)


static func save_all(table: Dictionary[String, AgentMemory]) -> Dictionary:
	var out := {}
	for id in table:
		out[id] = StateRecord.save_list(table[id].exchanges)
	return out


static func load_all(saved: Dictionary, table: Dictionary[String, AgentMemory]) -> void:
	for id: String in saved:
		table[id] = AgentMemory.new()
		StateRecord.load_list(saved[id], table[id].exchanges)

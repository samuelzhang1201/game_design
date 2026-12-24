class_name ChapterCards
extends RefCounted
## The chapter's full-screen cards: its title, the close of an act
## (docs/design/PROLOGUE_ACTS.md §7.2). Every card is one or more rows of
## data/story/chapter_cards.csv: when it is due (TriggerDsl), the last month it may still
## come, its words and its picture. A card with several rows says a different line for each
## `variant`. A card without a picture is never due.
##
## A card is due until the player has gone on from it, which leaves a flag, so a save made
## under a card brings it back and one made after it does not.


## The flag of a card the player has gone on from: this and the card's id.
const SEEN := "card_"


## The row of the first card that is due, {} when none is.
static func due(repo: DataRepository, state: GameState) -> Dictionary:
	for row: Dictionary in repo.chapter_cards:
		if String(row["picture"]) == "" or seen(state, String(row["card_id"])):
			continue
		if String(row["to_tick"]) != "" and state.tick > int(row["to_tick"]):
			continue
		if TriggerDsl.evaluate(String(row["requires"]), state, repo):
			return row
	return {}


## Whether the player has gone on from the card.
static func seen(state: GameState, card: String) -> bool:
	return SEEN + card in state.event_state["flags"]


## The player went on from the card. False for a card the table lacks, and for one seen before.
static func mark_seen(repo: DataRepository, state: GameState, card: String) -> bool:
	if seen(state, card) or not repo.chapter_cards.any(func(row: Dictionary) -> bool: return row["card_id"] == card):
		return false
	(state.event_state["flags"] as Array).append(SEEN + card)
	return true

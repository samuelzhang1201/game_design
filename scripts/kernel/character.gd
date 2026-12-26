class_name Character
extends RefCounted

## In `flags` of a person who has gone from the court (EventEffects `leave_court`).
const LEFT_COURT := "left_court"
## Beside LEFT_COURT, in `flags` of one who left the court to stand with a faction (`go_over`).
const WENT_OVER := "went_over"
## In `flags` of one the crown holds (EventEffects `hold`, `free`): in a cell where they have left
## the court as well, else at court under the king's eye. Nothing else says who is held.
const HELD := "held"
## In `flags` of one the king raised to banneret on a field of battle (BattleKingsRite), for life.
const BANNERET := "banneret"

var id: String = ""
var display_name: String = ""
var seat: String = ""
## Role taxonomy (data/council/roles.csv): player|family|relative|council|officer|
## noble|enemy|foreign|celebrity. Empty for pre-roster saves.
var category: String = ""
var family_name: String = ""
var kingdom: String = ""
var attributes: Dictionary = {}
var skills: Dictionary = {}
var ideology: Dictionary = {}
var traits: Array = []
var opinion: int = 0
var opinion_log: Array[Change.Entry] = []
## Every move of a role-level metric (health, wealth, prestige, influence),
## with its reason — the same rule as opinion_log. A line is about the metric.
var attribute_log: Array[Change.Entry] = []
var flags: Array = []

## `reason`: a message (Msg, opinion.reason.*); a String only from
## effect ops no translation table mirrors (EventEffects.apply).
func change_opinion(delta: int, reason: Variant, tick: int) -> void:
	opinion = clampi(opinion + delta, -100, 100)
	opinion_log.append(Change.Entry.new(tick, delta, reason, true))

## Role-level metrics move with a reason, like opinion: an attribute that
## changed without one is a number nobody can explain later.
func change_attribute(name: String, delta: int, reason: Variant, tick: int) -> void:
	attributes[name] = clampi(int(attributes.get(name, 50)) + delta, 0, 100)
	attribute_log.append(Change.Entry.of(tick, name, "", reason).by(delta, true))

## Whether the person died of age or illness: their health is gone (EventEffects
## `die`). One who fell in battle keeps his health; MilitaryIndex.is_dead knows both.
func is_dead() -> bool:
	return attributes.has("health") and int(attributes["health"]) <= 0

func is_held() -> bool:
	return HELD in flags

func is_banneret() -> bool:
	return BANNERET in flags

func raise_to_banneret() -> void:
	if not is_banneret():
		flags.append(BANNERET)

## The crown holds them from now on, or lets them go.
func hold(held: bool) -> void:
	flags.erase(HELD)
	if held:
		flags.append(HELD)

func to_dict() -> Dictionary:
	# Route every numeric field through GameState's hex-encoding walkers so
	# floats survive JSON serialization bit-exactly (Godot 4.7.1 JSON
	# float round-trip has a verified ~1-ULP bug; see GameState.encode_values).
	return {
		"id": id, "display_name": display_name, "seat": seat,
		"category": category, "family_name": family_name, "kingdom": kingdom,
		"attributes": GameState.encode_values(attributes.duplicate()),
		"skills": GameState.encode_values(skills.duplicate()),
		"ideology": GameState.encode_values(ideology.duplicate()),
		"traits": traits.duplicate(),
		"opinion": GameState.encode_values(opinion),
		"opinion_log": GameState.encode_values(StateRecord.save_list(opinion_log)),
		"attribute_log": GameState.encode_values(StateRecord.save_list(attribute_log)),
		"flags": flags.duplicate(),
	}

## A hash of every saved field, read in place (GameState.fingerprints).
func fingerprint() -> int:
	return hash([id, display_name, seat, category, family_name, kingdom, attributes, skills,
		ideology, traits, opinion, StateRecord.fingerprint_of(opinion_log),
		StateRecord.fingerprint_of(attribute_log), flags])

## An independent copy: changing either leaves the other as it was.
func clone() -> Character:
	var c := Character.new()
	c.id = id; c.display_name = display_name; c.seat = seat
	c.category = category; c.family_name = family_name; c.kingdom = kingdom
	c.attributes = attributes.duplicate(true)
	c.skills = skills.duplicate(true)
	c.ideology = ideology.duplicate(true)
	c.traits = traits.duplicate(true)
	c.opinion = opinion
	c.opinion_log = StateRecord.hand_out(opinion_log)
	c.attribute_log = StateRecord.hand_out(attribute_log)
	c.flags = flags.duplicate(true)
	return c

static func from_dict(d: Dictionary) -> Character:
	var c := Character.new()
	c.id = d["id"]; c.display_name = d["display_name"]; c.seat = d["seat"]
	c.category = String(d.get("category", ""))
	c.family_name = String(d.get("family_name", ""))
	c.kingdom = String(d.get("kingdom", ""))
	c.attributes = GameState.decode_values(d["attributes"])
	c.skills = GameState.decode_values(d["skills"])
	c.ideology = GameState.decode_values(d["ideology"])
	c.traits = d["traits"].duplicate()
	c.opinion = int(GameState.decode_values(d["opinion"]))
	ChangeLog.read(GameState.decode_values(d["opinion_log"]), c.opinion_log)
	ChangeLog.read(GameState.decode_values(d.get("attribute_log", [])), c.attribute_log)
	c.flags = d.get("flags", []).duplicate()
	return c

## A save from before SAVE_VERSION 9 (GameState.from_dict calls it): each log
## entry's reason, a sentence then, becomes Msg.legacy, shown as written and
## never mapped to a key (I18N.md §7). A version 9 save is read as it is:
## effect ops no translation table mirrors still write
## a String, and the save must round-trip bit-exact (invariant 7).
func wrap_old_reasons() -> void:
	ChangeLog.keep_sentences(opinion_log)
	ChangeLog.keep_sentences(attribute_log)

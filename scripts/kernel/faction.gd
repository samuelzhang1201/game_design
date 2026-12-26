class_name Faction
extends RefCounted
## One faction founded this reign: the stage it stands at, who stands in it and how
## far each will go. `state.factions` holds faction_id -> Faction; the save holds
## `to_dict()`. Fields are read directly; only FactionSystem writes them. Its power
## and its cohesion are worked out when they are asked for (FactionCourse.power_of).


## A person who stands in a faction.
class Member extends RefCounted:
	var commitment := 0        # how far he will go for it, 0..100
	var hidden := false        # the king does not see him in it
	var joined_tick := 0

	func to_dict() -> Dictionary:
		return {"commitment": GameState.encode_values(commitment), "hidden": hidden,
			"joined_tick": GameState.encode_values(joined_tick)}

	static func from_dict(d: Dictionary) -> Member:
		var m := Member.new()
		m.commitment = int(GameState.decode_values(d["commitment"]))
		m.hidden = bool(d["hidden"])
		m.joined_tick = int(GameState.decode_values(d["joined_tick"]))
		return m


var leader := ""               # who leads it: whom its row names, else who founded it; "" in a save from before it was kept
var stage := ""                # a stage_code of faction_escalation.csv
var stage_tick := 0            # the month it came to it
var told := ""                 # the stage the king has last been told of
var heard: Dictionary[String, int] = {}   # stage, or an ending's branch -> the month its beat went before the council
var over_tick := -1            # the month it ended, -1 while it stands
var members: Dictionary[String, Member] = {}   # character id -> Member; the leader is one
var left: Array[String] = []   # who left by the story's word, and is not drawn in again
## [{tick, kind, who, delta, reason}]: who joined, left and was found out, the king's answers that
## moved a member's commitment, the stages, the end. The monthly drift of commitment
## is not in it. Saved as "log".
var history: Array = []


func stands() -> bool:
	return over_tick < 0


## The ids of the members, sorted.
func member_ids() -> Array[String]:
	var ids: Array[String] = members.keys()
	ids.sort()
	return ids


func clone() -> Faction:
	var f := Faction.new()
	f.leader = leader
	f.stage = stage
	f.stage_tick = stage_tick
	f.told = told
	f.heard = heard.duplicate()
	f.over_tick = over_tick
	for who: String in members:
		var m := Member.new()
		m.commitment = members[who].commitment
		m.hidden = members[who].hidden
		m.joined_tick = members[who].joined_tick
		f.members[who] = m
	f.left = left.duplicate()
	f.history = history.duplicate(true)
	return f


## A hash of every field, for the kernel's write seal (GameState.fingerprints).
func fingerprint() -> int:
	var parts: Array = [leader, stage, stage_tick, told, heard, over_tick, left, history]
	for who: String in members:
		parts.append_array([who, members[who].commitment, members[who].hidden, members[who].joined_tick])
	return hash(parts)


func to_dict() -> Dictionary:
	var people := {}
	for who: String in members:
		people[who] = members[who].to_dict()
	var brought := {}
	for at: String in heard:
		brought[at] = heard[at]
	return {"leader": leader, "stage": stage, "stage_tick": GameState.encode_values(stage_tick), "told": told,
		"heard": GameState.encode_values(brought), "over_tick": GameState.encode_values(over_tick),
		"members": people, "left": left.duplicate(), "log": GameState.encode_values(history.duplicate(true))}


static func from_dict(d: Dictionary) -> Faction:
	var f := Faction.new()
	f.leader = String(d.get("leader", ""))   # absent from an earlier save
	f.stage = String(d["stage"])
	f.stage_tick = int(GameState.decode_values(d["stage_tick"]))
	f.told = String(d["told"])
	var brought: Dictionary = GameState.decode_values(d["heard"])
	for at: String in brought:
		f.heard[at] = int(brought[at])
	f.over_tick = int(GameState.decode_values(d["over_tick"]))
	for who: String in d["members"]:
		f.members[who] = Member.from_dict(d["members"][who])
	f.left.assign(d.get("left", []))   # absent from an earlier save
	f.history = GameState.decode_values(d["log"])
	return f

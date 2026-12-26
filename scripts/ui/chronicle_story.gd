class_name ChronicleStory
extends MarginContainer
## One story of the chapter on the CHRONICLE: its name, the stage it has come to and since when,
## how things stand, what the king can do, and what moved it, the newest first. The look is
## scenes/panels/chronicle_story.tscn and chronicle_move.tscn; every line is Chronicle's.

const MOVE := preload("res://scenes/panels/chronicle_move.tscn")

## The lines of the list as they are shown, [when, what] each.
var __listed: Array = []


func fill(data: DataRepository, state: GameState, story: Chronicle.Story) -> void:
	var into := {%Name: story.title, %Stage: story.stands_at, %Since: Msg.make("chronicle.since", {"tick": story.since}),
		%Stands: story.stands, %Help: story.help}
	for label: Label in into:
		label.text = Words.text(data, state, into[label])
	(%Help as Label).visible = not story.ended
	var lines := story.moves.map(func(m: Chronicle.Move) -> Array: return [__when(data, state, m), Words.text(data, state, m.said)])
	if lines != __listed:
		__list(lines)


## The month, and the stage or the end it brought.
func __when(data: DataRepository, state: GameState, move: Chronicle.Move) -> String:
	if move.came_to == Msg.ok():
		return Words.text(data, state, Calendar.month(move.tick))
	return Words.say(data, state, "chronicle.month_to", {"tick": move.tick, "stage_name": move.came_to})


func __list(lines: Array) -> void:
	__listed = lines
	for old in %Moves.get_children():
		%Moves.remove_child(old)
		old.queue_free()
	for line: Array in lines:
		var row := MOVE.instantiate()
		(row.get_node("When") as Label).text = line[0]
		(row.get_node("Said") as Label).text = line[1]
		%Moves.add_child(row)

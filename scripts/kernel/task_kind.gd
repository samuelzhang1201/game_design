class_name TaskKind
extends WordedRow
## A task a regiment can be sent on: a row of data/army/task_kinds.csv.

var kind := ""
var label := ""
var needs_target := false
var default_encounter := ""   ## what it does when it meets the enemy
var allowed_encounters: Array[String] = []
var law_limits: Array[LawLimit] = []


## A law that narrows the task while it stands at a value; the player reads the line
## order.limit.<limit>.
class LawLimit:
	extends RefCounted

	var law := ""
	var value := ""
	var limit := ""


static func of(line: CsvLine) -> TaskKind:
	var out := TaskKind.new()
	out.kind = line.text("kind")
	out.label = line.text("label")
	out.needs_target = line.flag("needs_target")
	out.default_encounter = line.text("default_encounter")
	out.allowed_encounters = line.parts("allowed_encounters")
	for part in line.parts("law_limits"):
		var at := part.split(":")
		if at.size() != 3:
			line.wrong("law_limits", "is not a list of law:value:limit")
			break
		var narrowed := LawLimit.new()
		narrowed.law = at[0]
		narrowed.value = at[1]
		narrowed.limit = at[2]
		out.law_limits.append(narrowed)
	return out


func named() -> Variant:
	return said("label", label)


## The name of the kind `code`, the code itself for one the table lacks.
static func name_of(repo: DataRepository, code: String) -> Variant:
	var known: TaskKind = repo.task_kinds.get(code)
	return known.named() if known != null else code

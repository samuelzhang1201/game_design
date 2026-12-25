class_name FigureArt
extends RefCounted
## How a figure is drawn and moves on the 3D map, measured off its installed model: a row of
## data/screens/map3d/army_art.csv (an arm's) or courier_art.csv (a rider's, which has a size and a
## stride alone). A blank one is a model as it is, with no blows of its own.

var piece := ""
var stand_deg := 0.0          ## the yaw its rest pose stands turned
var size := 1.0               ## of the drawn height
var stride_m := 0.0           ## model metres one MARCH loop carries it
var rank_depth := 1.0         ## how much deeper its ranks stand than its body is
var spacing := 1.0            ## the share of the formation gap its figures stand apart: a pose that reaches wide closes up by it
var crowd_spacing := 1.0      ## the same outside a battle, where they stand loose: `spacing` when its cell is empty
var exact_pace := false       ## its steps match the movement
var steps: Array[float] = []  ## its MARCH clip's footfall shares, rising
var chains: Dictionary[String, Array] = {}   ## action -> the clips it plays by turns (Map3DClipChain)
## The knots of its MARCH clip's distance-to-phase map, [phase, metres, phase, metres, ...]
## (Map3DMarchPhase); none for one that keeps its stride. In 64 bits: a Vector2 merges the nearest.
var phase_map := PackedFloat64Array()
var duel: Dictionary[String, Array] = {}     ## STRIKE, BLOCK, HIT, DEATH, CHEER -> its clips
## clip -> the share of its length where the blade meets (a strike), the shield is fully up (BLOCK)
## or the jolt lands (HIT).
var contact: Dictionary[String, float] = {}
## STRIKE clip -> where its blow strikes at its `contact` share, model metres (side, + the figure's
## right; forward): what its hands hold reaching farthest forward (test_duel_reach.gd measures it).
var reach: Dictionary[String, Vector2] = {}
var commander_gallops := false
var own_pivot := false        ## it turns by its model's own pivot clips (Map3DOwnPivot)
var torch := ""               ## the bone of the fist that holds its torch, and the grip


static func of(line: CsvLine) -> FigureArt:
	var out := of_rider(line, "piece")
	out.stand_deg = line.number("stand_deg")
	out.rank_depth = __share(line, "rank_depth")
	out.spacing = __share(line, "spacing")
	out.crowd_spacing = __share(line, "crowd_spacing") if line.text("crowd_spacing") != "" else out.spacing
	out.exact_pace = line.flag("exact_pace")
	for cell: String in line.text("steps").split(";", false):
		out.steps.append(clampf(__number(line, "steps", cell), 0.0, 1.0))
	out.steps.sort()
	out.chains = __clips(line, "chains")
	out.phase_map = __knots(line, "phase_map")
	out.duel = __clips(line, "duel")
	for clip: PackedStringArray in __pairs(line, "contact", ";"):
		out.contact[clip[0]] = __number(line, "contact", clip[1])
	for clip: PackedStringArray in __pairs(line, "reach", ";"):
		var at := clip[1].split(",")
		if at.size() != 2:
			line.wrong("reach", "\"%s\" is no side and forward" % clip[1])
			break
		out.reach[clip[0]] = Vector2(__number(line, "reach", at[0]), __number(line, "reach", at[1]))
	out.commander_gallops = line.text("commander_gallops") == "1"
	out.own_pivot = line.text("pivot") == "own"
	out.torch = line.text("torch")
	return out


## A rider's: the columns both tables have. `key` names the figure.
static func of_rider(line: CsvLine, key := "kind") -> FigureArt:
	var out := FigureArt.new()
	out.piece = line.text(key)
	out.size = line.number("size")
	out.stride_m = line.number("stride_m")
	return out


## Whether it strikes in a duel.
func strikes() -> bool:
	return duel.has("STRIKE")


## How far it turns off its foe (radians, + = the foe on its right): the mean bearing of its blows'
## reach, so a rider who strikes to his right side presents it and his spear meets the foe (0: none
## measured).
func bearing() -> float:
	var sum := 0.0
	for blow: Vector2 in reach.values():
		sum += atan2(blow.x, blow.y)
	return sum / reach.size() if not reach.is_empty() else 0.0


## 1 for an empty cell.
static func __share(line: CsvLine, column: String) -> float:
	return line.number(column) if line.text(column) != "" else 1.0


static func __number(line: CsvLine, column: String, cell: String) -> float:
	if not cell.strip_edges().is_valid_float():
		line.wrong(column, "\"%s\" is no number" % cell)
	return cell.to_float()


## The parts of "name:value;name:value", each [name, value].
static func __pairs(line: CsvLine, column: String, between: String) -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	for part: String in line.text(column).split(between, false):
		var pair := part.split(":")
		if pair.size() != 2 or pair[0] == "" or pair[1] == "":
			line.wrong(column, "\"%s\" is no name and value" % part)
			break
		out.append(PackedStringArray([pair[0].strip_edges(), pair[1].strip_edges()]))
	return out


## The clips each action plays, from "ACTION:clip;clip|ACTION:clip;clip".
static func __clips(line: CsvLine, column: String) -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	for action: PackedStringArray in __pairs(line, column, "|"):
		out[action[0]] = Array(action[1].split(";", false))
	return out


## The knots of "phase:metres;phase:metres": from (0, 0) to phase 1, both rising strictly.
static func __knots(line: CsvLine, column: String) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for knot: PackedStringArray in __pairs(line, column, ";"):
		out.append(__number(line, column, knot[0]))
		out.append(__number(line, column, knot[1]))
	var n := out.size()
	if n == 0:
		return out
	var whole := n >= 4 and out[0] == 0.0 and out[1] == 0.0 and out[n - 2] == 1.0
	for i in range(2, n, 2):
		whole = whole and out[i] > out[i - 2] and out[i + 1] > out[i - 1]
	if not whole:
		line.wrong(column, "it does not rise from 0:0 to phase 1")
	return out

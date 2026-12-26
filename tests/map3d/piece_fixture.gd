extends RefCounted
## Hand-built Map3DPiece values for tests: a piece's build from its node, players and
## figures; the rest of its build and parts are set on the result.


## A piece of `node` with these players and figures.
static func piece(node: Node3D, anims: Array = [], figs: Array = []) -> Map3DPiece:
	var b := Map3DPieceBuild.new()
	b.node = node
	b.anims = anims
	b.figs = figs
	return Map3DPiece.new(b)


## A battle group's figure (it has a walk).
static func figure(node: Node3D, anims: Array = []) -> Map3DPiece:
	var p := piece(node, anims)
	p.figure = Map3DPiece.Figure.new()
	return p


## A battle piece of `node` holding `figures` (Map3DPiece figures), one group each, slots 0, 1, ...
static func battle(node: Node3D, figures: Array = [], facing_deg := 0) -> Map3DPiece:
	var p := piece(node)
	p.battle = Map3DPiece.InBattle.new()
	p.battle.facing_deg = facing_deg
	for i in figures.size():
		var g := Map3DPiece.Group.new()
		g.slot = i
		g.count = 1
		g.role = "front"
		g.figure = figures[i]
		p.battle.groups.append(g)
		p.build.anims.append_array((figures[i] as Map3DPiece).build.anims)
	p.build.figures = figures.size()
	return p


## What Map3DBattleGroups.sample gives for figures `[slot, men, role]` whose unit stands at `at_m`.
static func sample(figures: Array[Array], facing_deg := 0, at_m := Vector2i.ZERO) -> Map3DBattleGroups.Sample:
	var out := Map3DBattleGroups.Sample.new()
	out.facing_deg = facing_deg
	out.lay_deg = facing_deg
	for row in figures:
		var g := group(null, row[0])
		g.place = Map3DBlock.place_of(preload("res://tests/suite_data.gd").repo(), "", g.slot)
		g.count = row[1]
		g.role = row[2]
		g.x_m = at_m.x
		g.y_m = at_m.y
		out.groups.append(g)
	return out


## A bare piece of model `model` (what the sound, dress and turn read by its model).
static func of_model(model: String, node: Node3D = null, anims: Array = [], figs: Array = []) -> Map3DPiece:
	var p := piece(node, anims, figs)
	p.build.model = model
	return p


## A battle group holding `figure` at `slot`.
static func group(figure: Map3DPiece, slot := 0) -> Map3DPiece.Group:
	var g := Map3DPiece.Group.new()
	g.slot = slot
	g.count = 1
	g.role = "front"
	g.figure = figure
	return g


## A figure's art from the cells a test names, in the table's own words; the others are empty.
static func art(cells: Dictionary) -> FigureArt:
	return FigureArt.of(__art_line(cells))


## What is wrong with those cells, as the loading would say it; "" when they are right.
static func art_error(cells: Dictionary) -> String:
	var line := __art_line(cells)
	FigureArt.of(line)
	return line.error


static func __art_line(cells: Dictionary) -> CsvLine:
	var row := {"piece": "", "stand_deg": "0", "size": "1", "stride_m": "0", "rank_depth": "", "exact_pace": "0", "steps": "",
		"spacing": "", "crowd_spacing": "", "chains": "", "phase_map": "", "duel": "", "contact": "", "reach": "", "commander_gallops": "",
		"pivot": "", "torch": ""}
	row.merge(cells, true)
	var line := CsvLine.new("a test's art", PackedStringArray(row.keys()))
	line.take(2, PackedStringArray(row.values()))
	return line


## A duellist of unit `code` at `slot`, a height of 1, in a battle piece of its own, played by its
## figure `child`'s player.
static func duellist(code: String, slot: int, xz: Vector2, art: FigureArt, child: Map3DPiece,
		stands_in: Map3DPiece = null) -> Map3DDuellist:
	var f := Map3DDuellist.new(code, slot)
	f.child = child
	f.anim = child.build.anims[0] if not child.build.anims.is_empty() else null
	f.piece = stands_in if stands_in != null else battle(null)
	f.art = art
	f.xz = xz
	f.h = 1.0
	return f


## The one fight of these duellists; `loose` strike with no foe of their own.
static func fights(a: Array, b: Array, loose: Array = []) -> Array[Map3DDuelPairing.Fight]:
	var fight := Map3DDuelPairing.Fight.new()
	fight.a.assign(a)
	fight.b.assign(b)
	fight.loose.assign(loose)
	return [fight]


## A duel's balance with every hash off: the turns alternate, every reply is a BLOCK, the guards are
## 0.2 s, no hit-stop. Its clips are the game's map3d_animation.csv rows.
static func duel_tune() -> Map3DDuelTune:
	var tune := Map3DDuelTune.new()
	tune.clips.rows = preload("res://tests/suite_data.gd").repo().map3d_animation
	tune.clips.rest_min_s = 0.1
	tune.clips.rest_max_s = 0.2
	tune.rest_min_s = 0.2
	tune.rest_max_s = 0.2
	tune.fall.hold_s = 2.0
	tune.fall.fade_s = 1.5
	return tune

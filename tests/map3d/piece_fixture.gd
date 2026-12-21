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


## A battle group's figure (it has a walk and duel steps).
static func figure(node: Node3D, anims: Array = []) -> Map3DPiece:
	var p := piece(node, anims)
	p.figure = Map3DPiece.Figure.new()
	return p


## A battle piece of `node` holding `figures` (Map3DPiece figures), one group each, slots 0, 1, ...
static func battle(node: Node3D, figures: Array = [], facing_deg := 0) -> Map3DPiece:
	var p := piece(node)
	p.build.layout = Map3DBattleGroups.BATTLE
	p.battle = Map3DPiece.Battle.new()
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

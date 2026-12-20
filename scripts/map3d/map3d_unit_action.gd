class_name Map3DUnitAction
extends RefCounted
## What each regiment's figures play (Map3DLayerUnits' action): its situations
## (Map3DSituations.regiment — it walks, the battle's projection, its stance,
## its order) pick a clip and a blend from map3d_animation.csv
## (Map3DAnimator.pick), and the clip is looked up for each figure only on a
## change. It owns the halts held to the next footfall (Map3DUnitSettle).

var settle := Map3DUnitSettle.new()  ## a halt into GARRISON held to the next footfall


## Put a piece's figures into an action by name (Map3DUnitRig.play_piece).
static func play(repo: DataRepository, code: String, piece: Dictionary, action: String) -> void:
	Map3DUnitRig.play_piece(repo, piece, code, action, float(piece.get("blend_s", 0.0)))


## Pick and play `code`'s clip from its situations; `walking` whether it walks
## its march now, `battle_action` its battle's projected action ("" none).
func sync(ctx: Map3DContext, game: Map3DGameView, code: String, piece: Dictionary, walking: bool, battle_action: String) -> void:
	var st := game.state()
	var order := ArmyRoute.order_of(ctx.repo, st, code) if st != null else ArmySystem.ORDER_STANDBY
	var stance := BattleSystem.stance_of(st, code) if st != null else ""
	var picked := Map3DAnimator.pick(ctx.repo.map3d_animation,
		Map3DSituations.regiment(walking or bool(piece.get("easing", false)), order, stance, battle_action),
		String(piece.get("model", "")))
	var action := String(picked.get("action", ""))
	piece["blend_s"] = float(picked.get("blend_s", 0.0))  # its row's blend (map3d_animation.csv)
	if String(piece.get("action", "")) == action:
		settle.cancel(code, piece)  # marching on: a held halt is dropped
	elif piece.get("layout", "") == "physical_groups" or not settle.holds(ctx.repo, code, piece, action):  # a halt into GARRISON waits for the footfall
		play(ctx.repo, code, piece, action)  # each figure's clip looked up only on a change

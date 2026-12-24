class_name Map3DUnitAction
extends RefCounted
## What each regiment's figures play (Map3DLayerUnits' action): its situations
## (Map3DSituations.regiment — it walks, the battle's projection, its stance,
## its order) pick a clip and a blend from map3d_animation.csv
## (Map3DAnimator.pick), and the clip is looked up for each figure only on a
## change. It owns the halts held to the next footfall (Map3DUnitSettle).

var settle := Map3DUnitSettle.new()  ## a halt into GARRISON held to the next footfall


## Keeps the action `piece`'s figures play (`clip.action`), what `sync` compares the picked
## one with. "" has the next sync play its clip again (a stepped turn's end, Map3DUnitTurn.stop).
static func set_action(piece: Map3DPiece, action: String) -> void:
	piece.clip.action = action


## Put a piece's figures into an action by name (Map3DUnitRig.play_piece), at its row's blend.
static func play(repo: DataRepository, code: String, piece: Map3DPiece, action: String) -> void:
	set_action(piece, action)
	Map3DUnitRig.play_piece(repo, piece, code, action, piece.clip.blend_s)


## Put a piece's figures into `action` at `blend_s`, its row's blend from now on.
static func play_row(repo: DataRepository, code: String, piece: Map3DPiece, action: String, blend_s: float) -> void:
	piece.clip.blend_s = blend_s
	play(repo, code, piece, action)


## Pick and play `code`'s clip from its situations; `walking` whether it walks
## its march now, `battle_action` its battle's projected action ("" none). A battle block stands
## ready (GARRISON) but for the blows of its front rank and the shots of its bows (Map3DDuelDriver,
## Map3DVolleys), and for a gun or any other shooter the kernel has firing.
func sync(ctx: Map3DContext, game: Map3DGameView, code: String, piece: Map3DPiece, walking: bool, battle_action: String) -> void:
	var st := game.state()
	var order := ArmyRoute.order_of(ctx.repo, st, code) if st != null else ArmySystem.ORDER_STANDBY
	var stance := BattleSystem.stance_of(st, code) if st != null else ""
	if piece.in_battle():
		battle_action = "ATTACK" if __fires(ctx, game, code) else "GARRISON"
		stance = ""
	var picked := Map3DAnimator.pick(ctx.repo.map3d_animation,
		Map3DSituations.regiment(walking or (piece.in_battle() and piece.battle.marching), order, stance, battle_action),
		piece.build.model)
	var action := String(picked.get("action", ""))
	piece.clip.blend_s = float(picked.get("blend_s", 0.0))  # its row's blend (map3d_animation.csv)
	if piece.clip.action == action:
		settle.cancel(code, piece)  # marching on: a held halt is dropped
	elif piece.in_battle() or not settle.holds(ctx.repo, code, piece, action):  # a halt into GARRISON waits for the footfall
		play(ctx.repo, code, piece, action)  # each figure's clip looked up only on a change


## Whether the kernel has `code` shooting today (BattleRanged.fires).
static func __fires(ctx: Map3DContext, game: Map3DGameView, code: String) -> bool:
	var st := game.state()
	var battle := BattleSystem.battle_of(st, code) if st != null else null
	return not battle.is_empty() and bool(game.per_revision(StringName("fires|" + code),
		func() -> bool: return BattleRanged.fires(ctx.repo, st, battle, code)))

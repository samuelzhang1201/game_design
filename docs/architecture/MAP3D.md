# The 3D map's structure

`scripts/map3d/` is one display module in layer 2 (CLAUDE.md, "Layers"). `Map3DView` is its only entry, as `Kernel` is the kernel's. Everything under it is a part with one job: a layer that draws, a HUD piece, the picker, the input, or an owner of display state. This document is how the parts reach each other. `tests/map3d/test_map3d_structure.gd` checks what a source scan can.

## The rule

1. **Each piece of display state has one owner.** Only the owner changes it, and it emits a signal when it does.
2. **Every other part reads the owner or listens to it.** A part gets the owners it reads when the view wires it at load (its `bind` arguments). It never gets them through the view, and it never holds the view.
3. **Owners work the drawing parts through those parts' drawing commands.** Examples: the selection lights pieces (`Map3DSelection.light`), shows a ring (`Map3DLayerSettlements.show_selected`) or lays lines (`Map3DLayerLines.set_lines`). A drawing part does not change an owner's state; it reports through a signal.
4. **Game facts come from the kernel** (`Map3DGameView.state()`, `regiments()`, …). Exception: what the fog of war filters stays filtered on the screen's side and is handed in (`apply_battle_snapshot`, `apply_snapshot`).
5. **What is drawn where on screen belongs to the drawing parts.** That covers projection, ground height, animation, pose, and which clip follows which (#739's situation table). Each part answers its own screen footprint when asked, and nobody keeps a copy:
   - the regiments: `Map3DLayerUnits.screen_rects`, `drawn_positions`;
   - the couriers: `Map3DLayerCouriers.screen_rects`;
   - the king: `Map3DKing.screen_rect`;
   - the HUD's counters, badges, landmarks and route ends: `Map3DHud.armies()`, `badges()`, `landmarks()`.

   Each footprint is a typed record, so a reader does not have to guess its keys:
   - `ArmyMark`: a counter (`ArmyCounter`), a far symbol (`Map3DSymbolMarker`) or a route end;
   - `ManorBadge`;
   - `Map3DLandmarkMark`;
   - `Map3DCourierBox`.

   What a click or the hover picks, and what is selected, is a `MapTarget`, the kernel's class for one thing on the map; `null` is nothing. The same class is what a card shows and what a letter is about, so a pick, a selection and a letter's subject go straight to one another.
6. **The view wires and steps.** It loads the world, wires the parts, steps them each frame in a fixed order (`Map3DView._process`), relays the picks as its signals and takes the screens' commands. It hands out no part.

The decisions about what to show stay pure functions where a test can call them without a scene: `Map3DUnits.symbol_mode`, `Map3DSituations`, `MapTargets.realm_in`, and others like them.

## Who owns what

| State | Owner | Changed by |
|---|---|---|
| The selection (`target`, one `MapTarget`; `armies()` for the regiments in it), the drag box, what glows | `Map3DSelection` | its click methods (`select_at`, `right_click`, `toggle_at`, `select_box`), called by `Map3DInput`; the view's `select_object`, `select_armies`, `clear_selection` |
| The order being aimed and the supply pick | `Map3DAim`, one per map view (`Map3DOrderView.aim`) | the order menus; `Map3DRouteEdit` bends the waypoints |
| Whether the regiments show, symbols or figures, the ground's theme | `Map3DDisplayMode` | the view, from `set_military`, `set_manor_theme` and the camera's distance |
| The sky's hour (a look with its own pace; no rule reads it) | `Map3DDaylight`, one for every view | its `step` in the view's frame, by the date or on its own (`mode`, the player's choice); the title sets it. The light (`Map3DSun`), the sky (`Map3DSky`) and the shader globals `daylight` and `night_lamps` take it from there |
| DEV MODE | `Map3DGameView.dev` | the view's `set_dev_mode` (it changes which regiments the map reads) |
| The king's snapshot | `Map3DKing` (which reads the block of the regiment he rides with from `Map3DLayerUnits.built_piece`) | the view's `apply_snapshot`, with a `Map3DSnapshot` (`KingMapBridge` makes it) |

- **A unit's strength in a battle is `KnownStrength.of`** (the kernel's reading of what the crown knows). The block's figures (`Map3DBattleGroups`) and the bar over it (`Map3DHudStrength`) both draw from it, and nothing else on the map reads a fighting unit's men.
- **The battles the crown knows are the `fields` of `BattlePresentation.map_snapshot`** (a `BattleMapView`, made for each call, so it is handed on and not copied). The screen hands the snapshot to `apply_battle_snapshot`; `Map3DHudBattles` draws a mark for each far out, and `look_at_battle(id)` frames one. The slips over the map (`BattleStrip`, a screen's) read the same sites, so mark and slip always name the same battles.

- **A small thing throws a shadow while it is high enough on the screen**, `balance.csv` `map3d_shadow_min_px` pixels of the 3D view, not by a height of the camera: `Map3DCameraView.shadow_reach_m` says how far off that is. The settlements' houses and small things, the farms and the flags are judged a batch at a time by `Map3DShadowCasters`, by the highest thing in the batch and its nearest side; the woods (`Map3DLayerTrees`) a square at a time, by a tree of middle height. The houses and the farms have the outer limits `map3d_house_shadow_m` and `map3d_house_shadow_view_m` besides.
- **Each settlement has batches of its own, a house type each, up to `map3d_house_shadow_view_m`; farther out all share one batch a type.** Nearer, one batch over many settlements saves draw calls and still costs the graphics card more than it saves.
- **A wall the crown pays for is drawn from the state, in the stages of its work** (`Map3DTownWall.STAGES`): `Map3DLayerWalls` follows `GameState.town_walls` once a revision and builds a further stage as work made ahead, along the line that `tools/map3d/bake_walls.py` found for that open town (`bake/town_walls.csv`, `Map3DContext.wall_line`). While that line has a wall on it, `Map3DLayerTrees` leaves out the trees that stand in it, and `Map3DLayerFires` finds the town's open fires again inside it. The houses and the fields stay as they were baked.
- **What a new place needs is made over several frames**, through `FrameShare` (`UI.md`, "What can wait"). `Map3DLayerHouses` makes the settlements it is to draw ready as what the player waits for, the nearest to the camera first and that one whole in the frame that finds it, and draws each as soon as it is, those that share batches together with the last. While it does (`is_busy()`) the layers fed with the same settlements, the streets, the walls and the fires, put their own making off. The fires (`Map3DLayerFires`) are then found a settlement a step, and drawn together once the last is; until then those known before burn. The farms (`Map3DLayerFarms`) come after the settlements; those shown before stand until the new ones are drawn, and only the batches whose farms are others are filled again. A map's load makes the first settlements at once, and what the fires need once (`finish()`).
- **The frame of a leap draws the new place and little else.** The grass lays at once only what the camera shows (`Map3DLayerSward.in_view`: the tiles in its view and within their level's distances); the rest round the eye follows from the next frame on, `TILES_A_FRAME` a frame. The other settlements, the farms, the fires and the left column's card of the place begin in the frame after (`FrameWork.from_next`).
- **What follows the standing men is worked out when one of them moves**, not once a frame. `Map3DLayerUnits.stands()` goes up whenever a piece or its commander may stand elsewhere, or comes into sight or goes out of it; whoever moves one says so (`stir()`). The woods' clearing (`Map3DLayerTrees`) and the scouting fans keep what they have while that, the camera and the realm are the same. The duels, the arrows, the rides and the battle signals are stepped only while there is a battle or something of one is left on the field, and the march's sound only while somebody is afoot or still heard. The king keeps his stand the same way, by what he himself reads.
- **What a zoom in will show is made ahead, hidden**, while the camera rests or comes nearer: each settlement's own batches, and the farms'. The houses no view has asked for yet are seated ahead as well, but only in frames in which the camera rests. A settlement's batches hang under one node, so that crossing the line shows one node each; its apron and its flag are left alone while it stays in view.
- **The regiments' figures are made ready while the symbols still show**: once the camera is nearer than `map3d_unit_ready_ahead` times the distance at which they appear (`soon`, which the view sets), they follow the state as the shown ones do, but as work made ahead.
- **A new day comes to the map in pieces**, through `FrameShare` (`UI.md`, "What can wait"). `Map3DLayerUnits` first cuts who is drawn, with the battles' blocks, then gives one regiment a step its day and its place, the nearest to the camera first; until its turn a piece walks out the day it has (`Map3DUnitWalk.owe`, `Map3DGameView.share_of`), and so do the king and the camps until his snapshot is made (`ShellDay`). When the weather's spell turns, `Map3DLayerWeather` fills the maps the ground, the houses and the woods already wear, one a frame, and the next spell's field is a background job.
- **A map is bound to a material once.** Setting a texture on a material makes the renderer take up again every instance that wears it, all the houses and woods; a map that changes is filled in place (`ImageTexture.update`).
- **A figure takes no per-instance shader value.** The renderer has 4096 places for them (`rendering/limits/global_shader_variables/buffer_size`, 16 values a place), all kinds together. A mesh that wears an `instance uniform`, or was once given a value, keeps its place until it is freed, hidden or bare as it may be; one that is refused goes without until it is freed too, and is drawn black where the value was its colour. DEV MODE draws over three hundred units, of a dozen figures each. So what is the same for a whole realm or unit is a material they share (`Map3DUnitDress.dyed`: one a model and realm), and an `instance uniform` is for what there are few of: a tile of the grass, a column's dust, a fire, a scouting fan, a glow, a piece in the WAR ROOM.
- **A name that grows with the ground is lettered in one of a few sizes** (`MapLettering.cut_px`) and drawn that much smaller, because the engine cuts a font's letters anew for each size. `Map3DNameCuts` has them cut from the map's first frame on, under the title, one name a frame through `FrameShare` (`FrameWork.uploads`: they are cut in the drawing).
- **What lies all over the land is cut into squares** (the woods, the farms, the bridges), a batch or a mesh for each, so that what is off the screen and out of the sun's shadow is not drawn.

The HUD's pieces read their owners through `Map3DHudSources`, handed to `Map3DHud.bind`.

The same rule holds inside a part that has grown several jobs.

- **The units layer** (`Map3DLayerUnits`) coordinates; it owns the screen boxes. Its parts:
  - `Map3DUnitBuild` owns the pieces, the drawn set and the men leaving a battlefield. It says `piece_ready` and `dropped`.
  - `Map3DUnitWalk` owns where each piece is drawn, its track, its yaws and its day's march, which ends in the middle of the day where a foe is met (`ArmyMarch.day_walk_of`). Its `Map3DUnitStands` finds the open ground a unit that marches nowhere is drawn on, by its place in the kernel.
  - `Map3DMarchMen` walks the men of a marching unit. `Map3DUnitWalk` moves the piece along its road and wheels it no faster than its men can follow; each man, and the commander, walks to his place in it only the way he faces, his clip as fast as the ground he covers. So the figures of a marching piece stand at places in the world: whoever seats the piece anew has them laid again (`Map3DUnitRig.seat` does).
  - `Map3DUnitAction` picks and plays the clips, and owns the halts held to the next footfall.
  - `Map3DPoses` poses the figures: it advances the players of the pieces and of their commanders, last in the units' frame, as often as their height on the screen asks (`balance.csv` `map3d_pose_*`): near ones in every frame, smaller ones a number of times a second, those off the view not at all. A clip keeps its pace whatever the rate. A figure that leaves its piece (the fallen, the men leaving a field) is handed back to the engine (`Map3DAnimator.by_hand`), which also poses the champions, the envoys, the king and the couriers.
  - `Map3DUnitFires` hangs the torches in the fists (the bone `army_art.csv` `torch` names) and lays the campfires, by night only. The Fires layer casts their light, out of the tier's `fire_lights`, and `Map3DFireShadows` picks the few that throw shadows.
  - `Map3DDuelShow` plays the champions' duel before a field battle, from the battle snapshot's `duel_shows`. It owns its two champions, each a `Map3DDuelRider`: a `Map3DPiece` of its own that is no unit's, with the stops and the clips the show lays out for him when the duel begins. `Map3DInput` asks it first whether a left click is its (`take_click`).
  - `Map3DEnvoyShow` rides the two envoys out between the lines and back, from the battle snapshot's `envoy_shows`: a show is there while the king has the envoys' choice.
  - `Map3DRiteShow` plays the king's rite, from the battle snapshot's `rite_shows`. It owns the banneret (a `Map3DDuelRider`) and the banner's bearer, but not the king: `Map3DKing` tells it each frame where he stands (`stage`) and, while a show plays, stands where it answers. `Map3DInput` asks it for a left click after the duel. `Map3DLineCheer` raises a line's weapons for this show and the duel's.
  - A part changes another's state only through that part's methods, such as `Map3DUnitWalk.put`.
- **The duel driver** (`Map3DDuelDriver`) owns the pairs: which front men trade blows. It moves nobody: `Map3DBlock` says where a man of a block stands, a weapon's length from the foe opposite, and `Map3DBattleGroups` puts him there. Its parts:
  - `Map3DDuelPairing` says who fights whom each frame: a man pairs only with a foe that a blow of one of them reaches from where they stand.
  - `Map3DDuelPace` claims a figure from its unit's clip, plays its answer and hands it back.
  - `Map3DDuelBout` handles a pair's turns.
  - `Map3DDuelFalls` owns the bodies. A body is the figure of the man who fell, taken out of his block (`Map3DFall.step_up`): it lies until its battle is over, is not animated once it lies, and is never saved.
  - Pairing, pace and bout are static: they work on what the driver hands them and keep nothing.
  - What they hand each other is typed. `Map3DDuellist` is one figure in a duel, made afresh each frame. `Map3DDuelPairing.Fight` is two engaged units' front men (the kernel's `BattleEngagement.pairs`), with the men who strike with no foe of their own. `Map3DDuelBout.Pair` lasts as long as two figures fight, with its running `Turn`; a `Blow` is what the sounds hear. `Map3DDuel.Choice` is what a turn is hashed to be, `Map3DDuel.Timing` when its two clips start and meet. `Map3DFall.Body` is a man fallen.
  - What they are tuned by is typed, read from `balance.csv` once for a repo: `Map3DDuelTune` for the duels and the falls, `Map3DVolleyTune` for the arrow rain. Both hold a `Map3DClipTune`, which says which clip a situation plays and makes a figure's chain of clips (`Map3DClipChain`).
  - `Map3DVolleys` looses the archers' arrows. A `Map3DArrow` flies, lands, and stands in the ground or in the man it struck, whose bone then carries it (`Map3DArrow.Pin`).

### A unit piece

A unit piece is a `Map3DPiece` (`scripts/map3d/map3d_piece.gd`). Its build, a `Map3DPieceBuild`, is made once and not written after: by `Map3DFormation` for a piece outside a battle (a loose crowd, `Map3DFormation.crowd`, of one figure for each `map3d_figure_men`, as in a battle, each `map3d_piece_size` times a battle figure's height), each figure of a battle block and each champion of a duel, by `Map3DBattleGroups` for a battle block. Everything that changes after the build sits in a typed part, and each part has one writer. Another file reads a part's fields, and asks its owner when it needs a change.

| Part | Holds | Written by | Others ask |
|---|---|---|---|
| `seat` | the stand it was seated at, the camera's scale, its ground and lift | `Map3DUnitWalk` (key, scale), `Map3DUnitRig` (ground, lift) | `Map3DUnitWalk.size_seat`, `Map3DUnitRig.planted` |
| `clip` | the action its figures play, the row's blend, a halt held to its next footfall | `Map3DUnitAction`, with its `Map3DUnitSettle` (the halt) | `Map3DUnitAction.set_action` |
| `lag` | the pace last set, whether its players run; its men on their feet on the march | `Map3DUnitRig` (pace, players), `Map3DMarchMen` (men) | `Map3DUnitRig.drop_pace`, `Map3DUnitRig.run` |
| `turn` | a stepped turn under way | `Map3DUnitTurn` | |
| `rally` | its men walking back to their places | `Map3DRally` | |
| `battle` | a battle block's figures, its shape (`Map3DBlock.Shape`), its clock, its drawn bounds | `Map3DBattleGroups`, with `Map3DFall` | `Map3DBattleGroups.stand_on` |
| `figure` | a block figure's walk and stand, whether he steps up into a fallen man's place | `Map3DBattleGroups`, with `Map3DFall` | `Map3DBattleGroups.halt` |
| `battle.ride`, `parted`, `yields`, `hurried`, `aside`; `figure.rider`, `look` | the horse's ride of the day and each rider's way; how a block makes way for horse who come at it | `Map3DBattleRides` | |
| `figure` turn and duel cache (`ease`, `pivot`, `posed`; `duels`, `duels_for`) | its stepped turn in place; whether it can duel | `Map3DUnitTurn`; `Map3DDuelDriver` | |
| `looks` | what its glow, dress and signals were last drawn with | each of `Map3DUnitGlow`, `Map3DUnitDress`, `Map3DBattleSignals`, its own field | |

A figure's walk is a `Map3DPiece.Walk` between two `Stand`s. `Map3DBattleGroups` starts it; the falls hold back the men stepping up by moving its start (`Map3DFall`). In a block on the march nobody is held: they are taken along and stand when it stands. A piece of one figure that enters a battle breaks up into its whole block at once, the front rank where the figure stood, and the block walks to its place as one; the blocks forming up for the same battle at one refresh step off together at the slowest one's pace (`Map3DBattleGroups.set_off_together`), so that none walks through another. A unit on its way out of a battle is a piece of one figure again once it has given up its cell and nobody strikes it, though the battle still lists it: whether a unit is drawn in its battle is `Map3DBattleGroups.sample`'s answer, read off the piece (`Map3DPiece.in_battle`), not the battle's lists.

The horse's ride on their tactic is a function of the day's share: `Map3DBattleRides` asks the kernel while the day runs who rides in the round it ends with (`BattleTacticUse.riding_out`), lays out each rider's way once, one unit of a battle a frame (`Map3DBattleRide`, geometry only), and `Map3DBattleGroups.ride_on` stands him on it. That runs on every frame of a ride, so it does less for him than `place` does for a man of a block; what the block they come at does is worked out when it changes, and its men turn with no pivot solved. The state turns a little before the day is over on the map, so a ride belongs to its day and is ridden out on the next one's state. A block that stands is not placed each frame: whoever gives its men a new place or facing calls `Map3DBattleGroups.rouse`.

`tests/map3d/test_map3d_structure.gd` checks the writers above by a source scan; tests build pieces with `tests/map3d/piece_fixture.gd`.

## What a part is given

A part gets the narrow views it reads, never the whole map. Here is where the context is in that narrowing (#770 step 4):

- **The graphics tier is `Map3DQualityView`.** It carries the row and the line, road and river steps. Only a part whose look or cost follows the tier gets it at `bind` or `build`. When none is given, the part takes high's (today's look). A static helper that needs a step takes the step itself, as a number: `Map3DSupplyLines.world`, `Map3DLayerRivers.arrays_for`, `Map3DLayerRoads.plan_for`, `Map3DUnitCamps.sync`.
- **The game is `Map3DGameView`.** It holds the live state, the clock's speed, the day's share, the revision and whether the kernel is part-way through a day (`settling`: the units, the couriers and the king end the day on the roads they know, and `Map3DView` steps no other part that draws the state until it is done) (the screen's feed, `Map3DFeed`), plus DEV MODE and what the map may see of the regiments (`regiments`, `fogged`, `ghosts`, `couriers`). Only a part that draws the game gets it at `bind` or `build`. A HUD piece gets it through `Map3DHudSources.game`. A helper that reads the game takes it as an argument right after the context: `Map3DBattleGroups.sample`, `Map3DDuelDriver.gather`, `Map3DRouteEdit.control_points`, `Map3DSupplyLines.roads_world` / `lines_world` / `to_piece`, the units layer's parts, `Map3DVolleys`.
- **The camera is `Map3DCameraView`.** It holds the Camera3D and the SubViewport, the view's size, the rig's pose (`Map3DCameraRig` writes it and emits `camera_moved`), the pixel scales, and what the camera makes of the ground and the settlements on screen (`project`, `ground_at`, `metres_per_pixel`, `shown_settlements`, `settlement_rects`, `pick_reach_px`). It reads the ground and the tier. The rig's height follows the wide ground (`Map3DWideGround`, the bake's heights averaged over about the camera's distance), not each hill, so the target is only near the middle of the screen: ask `project` or `ground_at` where a place shows. Only a part that projects or follows the camera gets it at `bind` or `build`. A HUD piece gets it through `Map3DHudSources.cam` (its `cam`). A helper that needs it takes it right after the context.
- **What `Map3DContext` is now: the ground.** It holds the map pack (`repo`, `meta`, `bounds`), the built world and its terrain, the heights and the coordinates (`height_at`, `to_world`, `to_pack`, `ground_of_pack`, `pack_ground`, `cell_ground`, `burg_ground`), the marked settlements, the baked houses, and the water's ripples. It also assembles the three views (`qual`, `game`, `cam`): the view, the feed and the preview fill them through it. A part takes the context for the ground. It never reads the views through the context; it is given the ones it reads.

## The two map views

`Map3DOrderView` is the base of `Map3DView` and the WAR ROOM's `WarRoomView`. It carries their shared signals (`army_menu_requested`, `ground_clicked`, `route_clicked`, `route_bent`, `ground_menu_requested`), their `aim`, and the methods the order menus call (`screen_pos_of_px`, `selected_army`, `selected_armies`, `clear_selection`, `believed_position`, `confirm_opened`). `ArmyOrderMenu` and `SpyOrderMenu` hold a `Map3DOrderView` and call it typed. No script calls a view by a member's name in a string.

## What the view offers

- The signals: the five above, plus `object_selected` (a `MapTarget`, `null` when nothing is selected any more), `country_hovered`, `king_menu_requested`.
- Creating and feeding: `create`, `scene_path_for`, `has_scene`, `feed`, `context`.
- Life: `activate`, `deactivate`, `load_step`, `is_loaded`, `release_world`.
- Commands: `set_quality` / `quality_tier`, `set_dev_mode`, `set_manor_theme`, `set_military`, `refresh_borders`, `look_at_pack`, `weigh_tactics` (the tactics the player weighs in the stand-off: the men stand in them, and the one pointed at is laid on the ground), `look_at_battle`, `look_at_home`, `select_object`, `select_armies`, `pick_at`, `opens_stack`, `observe_king`, `apply_snapshot`, `apply_battle_snapshot`.
- `unit_pack_positions`, read by the WAR ROOM.
- `layer_names` / `set_layer_visible`, used by the bench.
- The `Map3DOrderView` methods.

A new need from a screen becomes a command here, never a forwarder to a part.

## Tests and tools

Tests and tools may name anything (CLAUDE.md, "Layers"). They reach a part as the view's member (`view._units`, `view._hud.armies()`), and they test an owner or a decision on its own where they can. Scripts never reach the view's parts.

The ground is Terrain3D's shader with ours spliced in (`Map3DGroundTint.patch`), and most of the screen, so each read in it is paid by nearly every pixel. A pixel reads the pictures of the two grounds that weigh most in it, once each (`Map3DGroundPictures`); a new stage asks for a picture once a pixel, not once a vertex. The maps that several stages ask for (the fields, the woods, the weather) are read once, at the head of `Map3DGroundTint.TINTED_ALBEDO`; a stage takes them from there, and works out its noise only where it shows.

A change to how the map is drawn is merged after a timed frame (`tools/map3d/bench.gd`; the budget is the graphics tier's `bench_budget_ms`), not after a count of draw calls, triangles or instructions.

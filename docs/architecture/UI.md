# The UI's structure

The game's UI is layer 4, the flow (`scripts/app/`), and layer 3, the game UI (`scripts/ui/`), over the three display modules of layer 2: the 3D map (`scripts/map3d/`, its structure in `MAP3D.md`), the war room (`scripts/war_room/`) and the LEDGER (`scripts/ledger3d/`). The layers and what each may name are in CLAUDE.md, "Layers". This document is how the UI's parts reach each other.

## The rule

1. **The UI reads the kernel through a session and writes it only by orders.** A node finds its `Session` in the scene tree (`Session.of`, in `_enter_tree`). It reads the kernel's state and asks through the session (`ask`, `run`). A change is a command on the kernel's queue (`send`, `run`; an order is an `ActionRequest`). How the queues work is in `KERNEL_INTERFACE.md` §3. A UI node holds no game fact of its own: it reads the state, and reads it again when the session says the kernel moved (`session.on(&"revision", …)`). A copy made only to show something (`KingMapBridge`'s prediction of the king's day) is never written back.
2. **Views draw and signal; screens decide.** A display module reads no session and names no screen. Its screen hands it what to draw:
   - the 3D map: `Map3DView.feed`, wired by `MapScreen`;
   - the war room: `WarRoomView.bind`, by `WarRoomScreen`;
   - the LEDGER: `LedgerView3D.bind` and `show_snapshot`, by `LedgerScreen`.

   A click comes back as the view's signal. The screen decides what opens, and the order goes to the session.
3. **Screens signal up; the shell decides what comes next.** A screen does not switch screens or open another screen's panel. It emits a signal (`audience_requested`, `finished`, `start_requested`), and the shell or the flow connects it and acts.
4. **Classes reach each other through their types** (CLAUDE.md, "How classes call each other"). The shell holds a screen as `Control` and asks `reign_screen() -> ReignScreen` for the parts every reign screen has. It tests `is CourtScreen` for what only the court has. What the engine tells every node (a language change) each class answers in its own `_notification`.
5. **Words come from the table, never from code.** A screen words a kernel message or code through `Words`, `CourtWords` and `CampaignMessages`. A scene's own texts are lines of the table (`SceneWords`). How the language works and changes is in `docs/design/I18N.md`.
6. **The look lives in the editor.** A screen's or panel's layout is its scene's (`scenes/screens/`, `scenes/panels/`, `scenes/hud/`), and the game draws what the editor shows. The theme is `game_theme.tres` (`UiPalette.THEME_PATH`). Colours, fonts and the `ui_*` sizes are the look's tables (`UiPalette.data()`). Code places only what depends on the window or the game: the columns' widths (`ScreenLayout`), a slot opening, what is shown.

## The flow, the shell and the screens

| Part | Class | Its job |
|---|---|---|
| The flow | `GameRoot` (`scripts/app/game_root.gd`), extending `GameShell` | The launch (`BootLoads` reads the heavy art on worker threads; no other code starts a threaded load or calls `load()` until it is done), the title, entering and leaving a reign (new, continue, load, restart), the play clock's frame (`_process` steps the session's `PlayClock`), the pause menu, the settings (`GameSettings`) and the music. It provides the game's `Session`. |
| The shell | `GameShell` (`scripts/ui/game_shell.gd`) | Everything a reign's screens stand in. It switches the one screen (`_switch_to`; `State` is `MENU`, `CONVERSATION` or `COURT`), makes the overlays and keeps their stacking, routes the bottom bar, holds the map view switches (height, manors, armies) and opens audiences. |
| The shell's parts | `ShellTools`, `ShellBattles`, `ShellDay`, `ShellReports` (the shell's `tools`, `battles`, `day`, `reports`) | The tools over the map, one at a time (LEDGER, WAR ROOM, MISSIVE, LAWS); the battles' encounter, parley, choice of tactics (`BattleTacticsPanel`), questions (`BattlePanel`), orders at the map's right edge (`BattleOrderPanel`), prisoners and result, and the slips over the map (`BattleStrip`) with the review of a deployment; whether time may run and each finished day's news; the letters waiting to open, a spy's report or the end of a battle the king attended. Each is made by the shell and reaches it through `host`. |
| A reign screen | `ReignScreen`, the abstract base of `CourtScreen` and `ConversationScene` | The map in the middle, the FACTS column on the left and the council on the right (invariant 10; the frame is `ScreenLayout`). It holds the map view and its theme and the military panel, and declares what the shell needs from either screen. |
| The court | `CourtScreen` (`scenes/screens/court.tscn`) | Numbers and orders: the realm's facts, the bright map, and the council column (the record, the order box, the suggestions) behind the ENTER THE COUNCIL handle. |
| The conversation stage | `ConversationScene` (`scenes/screens/conversation.tscn`) | The talk: a beat queue (`ConversationBeats`) played in the audience window, the speakers' figures, replies and their costs, events, free text through `CourtVoice`. |
| The title | `MainMenu` (`scenes/screens/main_menu.tscn`) | Start, Load, the settings rows and Quit, over the live map. `TableLanding` carries the title's map down onto the table as the reign begins. |
| The opening | `OpeningPlayer` (`scenes/screens/opening_player.tscn`), `OpeningFilm`, `OpeningShotKind` and its kinds `OpeningMapShot` and `OpeningLayerShot`, `OpeningDust` (`scripts/ui/opening/`) | The shots before a new reign's first screen. The flow makes the player over a living title and awaits it between starting the campaign and laying the reign (`GameRoot.begin_new_reign`); the black it ends on lifts off the reign's first screen. `OpeningFilm` is the list of shots as `data/screens/opening` gives it. The player shows each shot through the class of its kind (`OpeningShotKind`: `frame`, `end`, and a `begin` of its own). A shot on the 3D map is `OpeningMapShot`, drawn on the title's living map, which `TitleRealm` lends and takes back (`lend`, `take_back`), fed a field the kernel stages (`Kernel.staged_field`). A still cut into layers is `OpeningLayerShot`, drawn on the player's own `Stage`: its pictures are `GameArt.OPENING_ART`, the look of its lights and its dust their scenes' (`scenes/screens/opening/`), and `tools/art/cut_opening_layers.py` cuts a still into the layers. |

**The overlays** live above whichever screen shows. Most are made once at launch, one per frame (`GameShell.overlay_steps`), and kept across screen swaps:

- the LEDGER, the WAR ROOM, the MISSIVE board and the LAWS, each laid over the map panel. The LEDGER covers the screen's left column too, so its cards stand in a column of its own (`LedgerScreen.card`);
- the report popup and the info screen;
- the bottom bar and the news ticker;
- the pause menu, and the Graphics page (`GraphicsPage`) that it and the title open.

Each is placed with its rule for a screen switch (`place_overlay`), and `_overlays_in_order` is their stacking.

**The map panel** is `MapScreen`'s: it puts a `Map3DView` in the screen's map panel, feeds it from the session, and connects the panels that open on its signals:

- the fact card (`MapDetailPanel`);
- the hovered country (`CountryPanel`);
- the regiments' order menu (`ArmyOrderMenu`).

The king's order menu (`KingOrderMenu`, with the spies' `SpyOrderMenu`) follows the same view; `ShellDay` adds it to the screen. The LEDGER has its own order menu (`LedgerOrderMenu`).

## Who owns what

| State | Owner |
|---|---|
| Which screen shows, the overlays and their stacking | `GameShell` |
| Which tool is open over the map | `ShellTools` (one door) |
| The clock's speed, holds and banked days | `PlayClock`, one per session (`Session.clock`) |
| Whether time may run | `ShellDay.time_may_run` |
| The map view switches (height, manors, armies) | `GameShell` (`set_height_view`, `set_manor_view`, `set_army_view`), which passes them to the reign screen; `show_manor` lights the manors and opens one's card, asked for by an event's answer (`ConversationScene.manor_requested`) |
| The saved settings (language, music, quality, frame cap, day and night, DEV MODE) | `GameSettings`; the flow applies each change as GameSettings reports it |
| The map's selection, aim and display state | the 3D map's owners (`MAP3D.md`, "Who owns what") |
| Game facts | the kernel; the UI only reads them |

## Where a new piece goes

- **A panel that opens on a map click or a bottom-bar tab:** its scene in `scenes/panels/` and its script in `scripts/ui/` (or `scripts/ui/map/` for the map's cards and order menus). The screen or the shell connects it to the signal that opens it.
- **A tool over the map:** made as an overlay (`overlay_steps`, `place_overlay`), opened through `ShellTools`.
- **A shot of the opening:** a row of `data/screens/opening/opening_shots.csv`. On the map: its camera keys in `opening_camera.csv`; a field it needs that no row of `staged_fields.csv` gives is a new field there. In layers: the still's cut (`tools/art/opening_cuts/`, `tools/art/cut_opening_layers.py`), its pictures' keys in the opening's art table, its layers in `opening_layers.csv` and its push in `opening_push.csv`. No code, unless it is a new kind of shot: then a class beside `OpeningMapShot` that extends `OpeningShotKind`, a `KIND_` constant of `OpeningFilm`, and the player's choice of it (`OpeningPlayer.shows`, `__begin`).
- **A new kind of reign screen:** extend `ReignScreen`, and implement what it declares.
- **Words a node writes itself:** a `reword()` and the `_notification` that calls it (`I18N.md`, "Changing the language").
- **After a change to a screen:** `tools/random_screens.gd` walks the screens by random presses (with `--map 1` the 3D map too) and finds what no test asks for; its header says how to run it and how to read it. `tools/screens/screen_sizes.gd` opens every screen at the window sizes players have, in one language, and measures what is cut off, covered, off the window or past the end of its list.

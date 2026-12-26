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
6. **The look lives in the editor.** A screen's or panel's layout is its scene's (`scenes/screens/`, `scenes/panels/`, `scenes/hud/`), and the game draws what the editor shows. The theme is `game_theme.tres` (`UiPalette.THEME_PATH`). Colours, fonts and the `ui_*` sizes are the look's tables (`UiPalette.data()`). Code places only what depends on the window or the game: the columns' widths (`ScreenLayout`), a slot opening, what is shown. The theme's scrollbars take no width, so a scroll that hides its end says so with a `ScrollFade` beside it, set in the scene (the map card, the missive desk).

## The flow, the shell and the screens

| Part | Class | Its job |
|---|---|---|
| The flow | `GameRoot` (`scripts/app/game_root.gd`), extending `GameShell` | The launch (`BootLoads` reads the heavy art on worker threads; no other code starts a threaded load or calls `load()` until it is done), the title, entering and leaving a reign (new, continue, load, restart), the play clock's frame (`_process` steps the session's `PlayClock`), the pause menu, the settings (`GameSettings`) and the music. It provides the game's `Session`. |
| The shell | `GameShell` (`scripts/ui/game_shell.gd`) | Everything a reign's screens stand in. It switches the one screen (`_switch_to`; `State` is `MENU`, `CONVERSATION` or `COURT`), makes the overlays and keeps their stacking, routes the bottom bar, holds the map view switches (height, manors, armies) and opens audiences. |
| The shell's parts | `ShellTools`, `ShellBattles`, `ShellDay`, `ShellReports`, `ShellCards` (the shell's `tools`, `battles`, `day`, `reports`, `cards`) | The tools over the map, one at a time (LEDGER, WAR ROOM, MISSIVE, LAWS); the battles' encounter, parley, choice of tactics (`BattleTacticsPanel`), questions (`BattlePanel`), orders at the map's right edge (`BattleOrderPanel`), prisoners and result, and the slips over the map (`BattleStrip`) with the review of a deployment; whether time may run and each finished day's news; the letters waiting to open, a spy's report or the end of a battle the king attended; the chapter's full-screen cards (`ChapterCard`), each as the court is laid. Each is made by the shell and reaches it through `host`. |
| A reign screen | `ReignScreen`, the abstract base of `CourtScreen` and `ConversationScene` | The map in the middle, the FACTS column on the left and the council on the right (invariant 10; the frame is `ScreenLayout`). It holds the map view and its theme and the military panel, and declares what the shell needs from either screen. |
| The court | `CourtScreen` (`scenes/screens/court.tscn`) | Numbers and orders: the realm's facts, the bright map, and the council column (the record, the order box, the suggestions) behind the ENTER THE COUNCIL handle. |
| The conversation stage | `ConversationScene` (`scenes/screens/conversation.tscn`) | The talk: a beat queue (`ConversationBeats`) played in the audience window, the speakers' figures, replies and their costs, events, free text through `CourtVoice`. A council debate's two pages are played by its part `TalkDebate`. |
| The title | `MainMenu` (`scenes/screens/main_menu.tscn`) | Start, Load, the settings rows and Quit, over the live map. `TableLanding` carries the title's map down onto the table as the reign begins. |
| The opening | `OpeningPlayer` (`scenes/screens/opening_player.tscn`), `OpeningFilm`, `OpeningShot`, `OpeningLayer`, `OpeningPush`, `OpeningLayerShot`, `OpeningDust` (`scripts/ui/opening/`) | The shots before a new reign's first screen. The flow makes the player over a living title and awaits it between starting the campaign and laying the reign (`GameRoot.begin_new_reign`); the black it ends on lifts off the reign's first screen. `OpeningFilm` reads its own tables (`data/screens/opening`) into a list of `OpeningShot`, each with its layers and the keys of its camera. `OpeningLayerShot` draws a shot on the player's `Stage`: the pictures come from the shot's own art table (`GameArt.opening_layers`), read on a thread while the shot before it plays and let go when it ends; the look of the lights, the dust and the mist is their scenes' (`scenes/screens/opening/`). The opening asks nothing of the kernel and nothing of the 3D map. |

**The overlays** live above whichever screen shows. Most are made once at launch, one per frame (`GameShell.overlay_steps`), and kept across screen swaps:

- the LEDGER, the WAR ROOM, the MISSIVE board and the LAWS, each laid over the map panel. The LEDGER covers the screen's left column too, so its cards stand in a column of its own (`LedgerScreen.card`);
- the report popup and the info screen;
- the bottom bar and the news ticker;
- the pause menu, and the Graphics page (`GraphicsPage`) that it and the title open.

Each is placed with its rule for a screen switch (`place_overlay`), and `_overlays_in_order` is their stacking.

**The map panel** is `MapScreen`'s: it puts a `Map3DView` in the screen's map panel, feeds it from the session, and connects the panels that open on its signals:

- the fact card (`MapDetailPanel`); a person's name on it opens their own page over the map (`CharacterDossier`, which `ShellBattles` holds);
- the hovered country (`CountryPanel`);
- the regiments' order menu (`ArmyOrderMenu`).

The king's order menu (`KingOrderMenu`, with the spies' `SpyOrderMenu`) follows the same view; `ShellDay` adds it to the screen. The LEDGER has its own order menu (`LedgerOrderMenu`).

## What can wait

Work that need not be done in the frame that finds it goes through one class, `FrameShare` (`scripts/common/frame/`), so that several such works never fall into one frame together. `GameRoot` makes one node of it, which runs last of all `_process`; the screens reach it as `Session.frame_share`, the map as `Map3DContext.share`, from its feed. The camera, the walking pieces and the poses run before it and never go through it.

- **A piece of work is a `FrameWork`**: what it is for, and one step that does a little and says whether it is done. Its owner makes it once, keeps the list of what is left, and hands it over with `FrameShare.soon`. A `FrameJob` is one whose labour a background thread does and whose only step takes the result. The labour is a class of its own (`FrameLabour`), made with the values it needs, since the main thread goes on writing the state meanwhile (`tests/test_threads.gd`). A work marked `from_next` gets its first step in the frame after the one that handed it over: for what a frame finds that is heavy already, as the one in which the camera leaps.
- **Once a frame there is one common budget**: `frame_target_ms` less what the frame has taken and what drawing the last picture took, at most `frame_share_ms` (`balance.csv`). It goes first to what the player waits for (`NOW`), the nearest first, then to the day (`DAY`), then to what is made ahead (`AHEAD`). `NOW` and `DAY` get at least one step in every frame; on a late frame nothing is made ahead. After the first, a step begins only if one as long as the work's longest still fits. At most `frame_uploads` steps a frame hand the graphics card something whose price falls due only when the frame is drawn, a texture or letters (`FrameWork.uploads`). A batch of houses is filled within its step, so that step is timed and not counted.
- **What is still waiting must look right meanwhile.** Its owner shows what it knew before: a regiment walks out yesterday's march, the ground keeps the last spell's weather, a figure on the top bar stands.
- **Without one the work is done at once** (a tool, a preview, a test of one part; `frame_share_ms` 0, as the suite sets it). What would only be made ahead is then not handed over at all (`FrameShare.shares`). A test of the sharing sets `steps_a_frame`, never a time.

The frame a day ends in also delivers `month_closed` and `revision` to every screen, so what their handlers do adds up in it:

- **What only a hint tells is worked out when the hint is shown**, in `_get_tooltip`, and again only once `kernel.revision` has moved (`OfferButton`: the price of an offer runs the order on a copy of the state).
- **A view that fills itself on `revision` does not listen to `month_closed` too**: a month's close always moves the revision. `month_closed` is for who needs the month's report itself.

## Who owns what

| State | Owner |
|---|---|
| Which screen shows, the overlays and their stacking | `GameShell` |
| Which tool is open over the map | `ShellTools` (one door) |
| The clock's speed, holds and banked days | `PlayClock`, one per session (`Session.clock`) |
| What is left of each frame | `FrameShare`, one per game (below) |
| Whether time may run | `ShellDay.time_may_run` |
| The map view switches (height, manors, armies) | `GameShell` (`set_height_view`, `set_manor_view`, `set_army_view`), which passes them to the reign screen; `show_manor` lights the manors and opens one's card, asked for by an event's answer (`ConversationScene.manor_requested`) |
| The saved settings (language, music, the effects' loudness, quality, frame cap, day and night, DEV MODE) | `GameSettings`; the flow applies each change as GameSettings reports it |
| The map's selection, aim and display state | the 3D map's owners (`MAP3D.md`, "Who owns what") |
| Game facts | the kernel; the UI only reads them |

## Where a new piece goes

- **A panel that opens on a map click or a bottom-bar tab:** its scene in `scenes/panels/` and its script in `scripts/ui/` (or `scripts/ui/map/` for the map's cards and order menus). The screen or the shell connects it to the signal that opens it.
- **A tool over the map:** made as an overlay (`overlay_steps`, `place_overlay`), opened through `ShellTools`.
- **A shot of the opening:** a row of `data/screens/opening/opening_shots.csv`, its layers in `opening_layers.csv` and its camera in `opening_push.csv`; the still cut by `tools/art/cut_opening_layers.py` (a cut file in `tools/art/opening_cuts/`) into `assets/2D/opening/<shot>/`, with the shot's art table `<shot>_layers.tres` beside the pictures. No code, unless it needs a new kind of layer: then a scene in `scenes/screens/opening/`, a kind of `OpeningLayer`, and how `OpeningLayerShot` moves it.
- **A new kind of reign screen:** extend `ReignScreen`, and implement what it declares.
- **Words a node writes itself:** a `reword()` and the `_notification` that calls it (`I18N.md`, "Changing the language").
- **After a change to a screen:** `tools/random_screens.gd` walks the screens by random presses (with `--map 1` the 3D map too) and finds what no test asks for; its header says how to run it and how to read it. `tools/screens/screen_sizes.gd` opens every screen at the window sizes players have, in one language, and measures what is cut off, covered, off the window or past the end of its list.

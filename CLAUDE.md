# Beyond the King's Words

Text-first, LLM-narrated grand strategy game: rule a kingdom for ~60 years through a council of ministers with real personalities, ideologies and grudges. The kernel simulates the realm; the language model only gives the people their words. Godot 4 project. The campaign map is ONE 3D map (Terrain3D); there is no 2D map.

## Design documents (the source of truth)

- `docs/design/PRD.md` — scope of the first playable build and the build order (§6).
- `docs/design/GAME_RULES.md` — how the game plays as built: time, the king and his couriers, laws, regiments, supply, battles, prisoners, the enemy, sieges and raids, sight and intelligence, development axes, the screens.
- `docs/design/COUNCIL_SYSTEM.md` — the council: mechanics and formulas.
- `docs/design/MANOR_SYSTEM.md` — manors, houses, purses, focus, buildings.
- `docs/design/ECONOMY_SYSTEM.md` — the feudal contract: house purses, dues and the house page (built); summons and pay, loans, diplomacy (design).
- `docs/design/CHAPTER_0.md` + `game_story/chapter_0/` — the prologue's first act as built, which is the tutorial.
- `docs/design/PROLOGUE_ACTS.md` — the prologue in three acts: the calendar, the beats of Acts II and III, the two waves of the invasion, and what the story needs from the systems.
- `docs/design/REALM_HISTORY.md` — what happened before the reign, what it left behind, who knows what, and how much of it the prologue shows.
- `docs/design/BATTLE_PARLEY.md` — the rites before a field battle (envoys, champions, the king's rite); the duel and the envoys are built (`GAME_RULES.md`, "Battles"), the rite is design.
- `docs/design/ART_DIRECTION.md` — the project's aesthetic principles; add each new art ruling there.
- `docs/design/DATA_ARCHITECTURE.md` — the data layers and the schema of `data/` and `GameState`.
- `docs/design/I18N.md` — player text and languages: messages `{key, params}`, the translation files, what the save keeps.
- `docs/design/how_to_play.md`, `role_*.md` — the player's guide and the character roles.
- `game_story/RANDOM_EVENTS.md` — the random-event pool, **loaded at runtime**: the game shows each `### EV-NN` entry's `**Scene:**` prose verbatim, so keep those headings and labels intact. The "Your event seeds" section at the top is the inbox: expand each seed into a fully specified event (trigger, weight, choices with signatures, chain) in the pool below. **No event is ever model-written.**

## Scope

- **The MVP is ONE complete chapter, the prologue**, expanded so PRD §7's three arcs (the faction's rise to stage 6, the hungry crowd, the raid) play inside it: every feature, its art and its gameplay, nothing placeholder.
- Follow PRD §6's build order, except that the 3D map's look runs first.
- Post-MVP: succession, assassination, aging, stages 4–6 for other factions.

## Design invariants (do not violate)

1. **The kernel decides; the LLM only writes dialogue.** Concern scans, advisor suggestions, opinion drift, faction power and escalation are deterministic kernel code. A minister's suggestion is a real action with real parameters — always legal, always affordable; the model never invents actions. The model may propose **world deltas** only on paths listed in `data/realm/world_schema.csv`, each clamped to its cap, each with a reason, only on the player's own realm; the kernel applies everything.
2. **Determinism.** One seeded RNG stream owned by the kernel; no wall-clock in the simulation. Identical save + identical inputs ⇒ identical state. Model output enters the kernel only as validated action codes, clamped tone deltas (±3) and schema-listed world deltas.
3. **The simulation is pure.** It runs headless, apart from the screens, so every rule can be tested; the screens observe it and change it only through orders.
4. **Readable causality.** Every opinion change, and every move of land or manor, carries a reason at creation (`−8: revoked noble tax exemption (opposes, centralism)`).
5. **Authored prose never names a kingdom.** Story text, facts, role names and templates say `{player_realm}` / `{raider_realm}` / `{neighbor_realm}` / `{empire_realm}`; the map pack binds the names.
6. **Territory is state.** The map pack ships the starting border; who holds a province, a manor or a town now is game state, so conquest redraws borders, labels and land with no new art.
7. **A save is one JSON file**: `GameState.to_dict()`, read back bit-exact by `from_dict`. This fixes the on-disk format only. In memory, state may use typed classes, indexes or whatever structure the code needs, as long as `to_dict` / `from_dict` round-trip bit-exact.
8. **Every order carries a cost**: explicit (gold, grain, population) or hidden (opinion, relationship, attribute), from `data/realm/order_costs.csv`. A typed order is ONE model call returning a narrative and its impacts; the screen prints the narrative, then the ledger lines that actually applied, so an overreaching narrative is visible as such.
9. **Cost discipline.** Clicked suggestions bypass the model. Low-stakes minister lines use trait-tinted templates with no call. The flagship model is only for rare confrontation and betrayal scenes.
10. **The screen divides by kind.** The LEFT column is FACTS (the realm, the hovered country, whatever is clicked on the map), hidden until something is chosen; the RIGHT is PEOPLE (the council and the record of what was said). The talk is the **audience window** over the map; events and the opening narration stand in it. A map click never displaces the talk.
11. **The economy is whole gold, rounded once, at the manor.** Provinces and the realm are sums.
12. **Time flows; there is no End Turn.** A month is 30 days; the clock runs continuously, Space pauses, and an order never starts the clock.
13. **Design values live in `data/`**, never in code: each scene folder's CSVs and its `balance.csv`, indexed by `data/tables.csv`.

## Before you start

Other agents are working on this repository at the same time, and the GitHub issues are how they see you. Search them for the same work and claim yours before you begin, investigation included: `docs/architecture/CICD_PROCEDURE.md`, "Issues".

## Code architecture

The **kernel** is the module that simulates every event and every calculation: `scripts/kernel/`, entered through the class `Kernel`. `docs/architecture/KERNEL_INTERFACE.md` is how code outside the kernel calls it and how kernel code changes the state; `docs/architecture/KERNEL_INTERNALS.md` is how the kernel is built (state fields, transactions, the day, subsystems, guards). Read them before working on the kernel.

- **The architecture is Tommy's, and it binds every agent without exception.** Every architectural design Tommy has set (the layers and their test, the kernel's boundary and its write queue, the private-name rule, the static-state rule, codes instead of player wording in the kernel, and any he sets later) is kept exactly as written. No agent breaks, bypasses, loosens or works around one: not to make a task easier, not as a temporary step, not behind a flag, a `KNOWN` list, a skipped test or a comment explaining why. There is no "just this once", and tests, tools and scenes have only the latitude the rule itself names. If a task seems to need a break, stop, name the rule and the reason, and leave the change to Tommy: a design changes only when Tommy changes it, in the same PR as its document and its guard.
- **No private wheels: one way per job.** Before writing code that reads, parses, converts, stores, caches, looks up or hands on data, find how the repository already does that job (the documents in "Where a rule goes", then a search of the layer) and use or extend it. Do not build a private, parallel or one-off data-processing path because it is quicker for the change in hand: a hand-rolled CSV or JSON reader beside `DataRepository`, a second cache beside `state.cache`, a code-to-text table beside `Msg` and `Words`, an ad-hoc dictionary shape passed between modules in place of the documented type, a copy of a helper in another folder. If nothing fits, say so in the issue and extend the shared place where the rule lives, with its guard, instead of building beside it.
- **How classes call each other.** Code reaches another class through its type: a typed variable or return (`GameShell.reign_screen() -> ReignScreen`), and an abstract base when several classes answer the same calls (`ReignScreen` for the court and the conversation stage, `Map3DOrderView` for both map views). To learn which kind of object it holds, code tests the type (`is CourtScreen`) instead of asking for a method by name (`has_method("…")`, `call("…")`): a name in a string is never checked by the parser, so a rename breaks it silently. A Godot plugin with no GDScript type, such as Terrain3D, is the case that is called by name. What the engine already tells every node (a language change: `NOTIFICATION_TRANSLATION_CHANGED`) each class answers in its own `_notification`, not through a walk that calls a method by name.
- **Layers** (the reasons and the plan: issue #513). A script may name classes and scripts of its own layer and of the layers below, never above; `tests/`, `tools/` and `scenes/` may name anything. `tests/test_layers.gd` checks it; there is no exception (its `KNOWN` list is empty and nothing joins it). `scripts/llm/` is also reached only through `CourtVoice`.

  | Layer | Folder | Reads the session? |
  |---|---|---|
  | 4. Flow | `scripts/app/`: `GameRoot`, the launch, the title, entering and leaving a reign, the clock's frame, the pause menu, settings, music; it extends the in-game shell `GameShell` (`scripts/ui/`) | makes and provides it (the `Session` and `PlayClock` classes are layer 3: every screen names them) |
  | 3. Game UI | `scripts/ui/` | yes: `Session.of`, in `_enter_tree` |
  | 2. Views | `scripts/map3d/`, `scripts/war_room/`, `scripts/ledger3d/` | no: state, clock and data come in a context (the map: `Map3DView.feed`, from its screen, `MapScreen`); selection goes out as signals |
  | 1. Foundation | `scripts/common/`: `art/` (art, colours, arms, terrain paint for kernel keys), `theme/`, `words/` (`Words`, the player's text), `draw/` (the drawing helpers every view shares), `frame/` (`FrameShare`: what can wait shares what is left of a frame; `docs/architecture/UI.md`, "What can wait"), `settings/`; `scripts/llm/` (the model seam) | no: only `data` and values handed in |
  | 0. Kernel | `scripts/kernel/`: the simulation; `RefCounted`, headless, single-threaded | — |
- **The kernel stops at the regiment.** It holds regiment-level state and emits interaction metadata; where each figure stands, walks and turns is the 3D map's, derived and never saved. There is no per-figure body model in the kernel.
- **Only the kernel writes its state; writes are queued, reads are not.** A write is a command on the kernel's inbound queue, run when the kernel is stepped and answered on its outbound queue under the same id. Nothing outside `scripts/kernel/` writes a kernel's state by any route, tests and tools included (they use the `fixture` command). A test may write a `GameState` that no `Kernel` holds. A source scan and the runtime write seal check it (`KERNEL_INTERFACE.md` §1, §2.5). A `Session` (`scripts/ui/session.gd`) is the UI's end of one kernel's queues and holds the play clock. There is no global session: a view finds its own in the scene tree (`Session.of`), under the `GameRoot`, test or tool that provides it (`KERNEL_INTERFACE.md` §3, `test_session_lookup.gd`). The kernel replies with codes, ids and messages (`Msg`, `docs/design/I18N.md`), never player wording: the screens (`CampaignMessages`, `CourtWords`, `Words`, …) write the words.
- **Private is a double underscore**: `__name` is read or called only by its own class. A member another class needs is public (`tests/kernel/test_no_private_reach.gd`).
- **No campaign state in a `static var`.** What a subsystem derives from a state is cached on that state (`state.cache`); a `static var` holds only what is the same for every campaign, and each is listed with its reason (`KERNEL_INTERNALS.md` §4.1, `tests/kernel/test_static_state.gd`).

## Writing things down

A convention nobody wrote down is a quirk: the next agent cannot know it, so it copies whatever it saw last. Every rule the code follows is written in exactly one place.

- **Where a rule goes.** Invariants and layers: this file. How the kernel is called and changes state: `KERNEL_INTERFACE.md`. How it is built: `KERNEL_INTERNALS.md`. Data schema and lineage: `DATA_ARCHITECTURE.md`. How the 3D map's parts reach each other: `docs/architecture/MAP3D.md`. How the UI's flow, shell, screens and panels reach each other: `docs/architecture/UI.md`. Game rules: `docs/design/`. How we work and run the tests: `docs/architecture/CICD_PROCEDURE.md`. How CI works inside: `docs/architecture/CI.md`. Why the structure changed, and the old names and the new: the issue and its PR.
- **Documents state the current rule.** When code changes a rule, the same PR changes its document. History goes to the issue, the PR and git, not into the rule documents. A superseded document is deleted, not left beside its successor.
- **Point, don't copy.** Name the one place a rule lives; a copy drifts.
- **A comment states the rule, now.** It says what the code does and why, in the present tense. It does not say who asked, when, or in which review round (`2026-09-14, asked for in review`, `fix round 1`, a quoted instruction): that is history, and git and the issue keep it. Never write "owner" for a person. A decision of Tommy's is written as his, in a document, and only where it is certainly his; where who decided is not certain, the sentence stands without a name. `tools/check_attribution_wording.py` checks the common phrasings; "owner" in the game's or the code's own sense (a manor's owner, a node's `owner`) is not what it checks.
- **Not in the repo:** notes about one session, one machine or one tool (paths, credentials, which API a sandbox allows), and anyone's personal preferences. Those belong to the agent's own instructions or memory.
- **Links are promises.** A Markdown link, or a document named by its path in backticks, must point at a file that exists; a code or data file named in backticks may still be planned, and a file in a `model_wip/` work folder is local. `tools/check_doc_links.py` checks every tracked Markdown file but the history log.

## Before you push

1. `Godot --headless --path . -s tools/parse_all.gd`: every script compiles. What a parse does not catch: `KERNEL_INTERNALS.md` §9.
2. `./run_tests.sh --test <file>` for the suites your change touches; CI runs the selected categories (`docs/architecture/CICD_PROCEDURE.md`).
3. A change to how state is held or copied: `tools/state_golden.gd -- --days 20` on your branch and on `main` must print the same hashes (`KERNEL_INTERNALS.md` §9). A change to the kernel's rules or to what a save holds: `tools/random_reign.gd` plays reigns by random orders and finds what no test asks for; its header says how.
4. A change to a document or a comment: `python3 tools/check_doc_links.py` and `python3 tools/check_attribution_wording.py` both exit 0.
5. Issues, pull requests and commits follow `docs/architecture/CICD_PROCEDURE.md`, "Issues, pull requests and commits". Never write down anyone's approval of anything without their own words.
6. A change to what a value is (a return type, a field that becomes a message, a dictionary's shape) means checking every reader of that value: the kernel, the screens, the views, the tools and the tests. Search for each name the value is read by, not only for the function that makes it, and change the readers that would now break.

## Stack

- Godot 4.7, GDScript with type hints everywhere; Forward+ renderer. GUT for tests. OpenAI API by raw HTTP; model IDs and prices in one config table (PRD §8). The API key lives in a git-ignored `.env` / `user://config.json`; without it the game runs offline.
- Run: `/Applications/Godot.app/Contents/MacOS/Godot --path .`. Test: `./run_tests.sh` (`--test tests/...gd` for one file).
- Repo files are written in English.

## Layout

```
game_story/       # the random-event pool, opening narration and chapter documents, loaded at runtime; zh/ holds the Chinese copies
data/             # CSV tables by scene folder + tables.csv index; data/maps/<id>/ = map pack tables
scripts/          # kernel/ common/ llm/ ui/ map3d/ war_room/ ledger3d/
scenes/           # every scene, by kind
tests/            # GUT, one folder per scripts/ folder
tools/            # bakes, importers, snapshots, benches
assets/           # art only; */model_wip/ are local work folders (.blend, Tripo and Comfy output), never committed (.gitignore lists the exceptions)
docs/design/      # the design documents above
docs/architecture/ # KERNEL_INTERFACE.md, KERNEL_INTERNALS.md, MAP3D.md, UI.md, CI.md, CICD_PROCEDURE.md
```

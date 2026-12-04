<!-- Read with the root CLAUDE.md. -->

# scripts/common — what the views share

Presentation that more than one view reads: which art a key wears, the political and manor colours, the coats of arms, and the painted terrain mesh. It sits between the engine and the views: it may read `scripts/engine/` (the repository, the state); the engine never names a class here (`tests/engine/test_engine_isolation.gd`).

- `GameArt` names the `ArtTable` `.tres` tables (paintings, models, sounds, icons); `ArtTable` is the typed Resource the inspector edits.
- `MapPalette` (kingdom and named line colours, `political_palette.csv`), `ManorPalette` (the MANORS wash, `shade`), `HouseArms` (arms by key: binding, own, borrowed; `arms_bindings.csv` values are turned into paths here).
- `TerrainPaint`: biome tint × relief shade and the vertex-coloured terrain mesh. The geometry it paints (`is_water`, `cell_center`, `SEA_LEVEL`) stays in the engine's `MapTerrain`.
- **The engine's cards carry keys, not art**: an army card its `piece`, a manor card its `estate`, a courier card `courier_kind` and `foul_weather`, a production row its `good`. `CardArt` (`scripts/ui/`) turns them into paths. Never put a `res://` art path into an engine dictionary.
- **Caches here follow `DataRepository.derived_generation`**: each class compares it on access (`__sync`) and drops what it holds when `forget_derived` has run since. `forget_derived` must not call into this folder.

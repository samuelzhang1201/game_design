# Bringing in a new map

A map pack is one Azgaar export (`*Full*.json`). Nothing in the code or the
tests names a pack: every tool takes `--map ID` (`--map-id ID` for the
importer, `--pack ID` for `arms_prompts.py`, `ARMS_PACK=ID` for
`install_map_art.py arms`) and otherwise uses the row of `data/world/maps.csv`
whose `is_default` is 1. Re-running this list on `beria` reproduces the
committed files byte for byte.

`G` below is `/Applications/Godot.app/Contents/MacOS/Godot --headless --path .`

## 1. Import and bake — automatic, in this order

1. Put the export in `assets/maps/model_wip/<id>/` (the maps work folder) and add a `data/world/maps.csv` row
   (copy beria's, swap the id; set `is_default` to 1 to make it the game's map).
2. `G --script res://tools/map_import/import_azgaar.gd -- --map-id <id>` — every pack
   table but the manors, and the state, province and biome bitmaps. The tables are
   output: change the export, never a table (`tests/kernel/test_map_export.gd`).
3. `G -s tools/bake_manors.gd -- --map <id>` — `political/manors.csv`
   and `world_cell_index.png`, from the tables and bitmaps of step 2.
4. `G -s tools/bake_sea_distance.gd -- --map <id>`
5. `G -s tools/bake_relief.gd -- --map <id>` — the relief AND the biome
   weights at their own resolutions. `bake_biome_weights.gd` alone writes the
   weights at a different scale; run `bake_relief.gd` last.
6. 3D map: `tools/map3d/build_pack.sh --map <id>` — manor land, bake,
   scene and `manifest.json` in one command, into the pack's `maps.csv`
   `map3d_dir` (empty: `assets/3D/terrain/<id>`; its world scene is always `scenes/map3d/worlds/<id>.tscn`; tools/map3d/README.md).

**A pack's `world_*.png` are DATA, never pictures** — ids, distances, a
height field, blend weights, read as an `Image` or sampled for their exact
values — so they must import LOSSLESS and must never be re-imported as VRAM
compressed (VRAM compression scrambles manor ids and bands the sea). Two of
them are handed to 3D shaders, which is what makes the editor's "detect 3D"
want to recompress them. Nothing to do by hand: `project.godot`'s
`[importer_defaults] texture` sets `detect_3d/compress_to: 0` for the whole
project, so a bitmap imported for the first time already has it, and
`tests/map3d/test_map3d_look_assets.gd`'s
`test_a_packs_bitmaps_are_data_and_are_never_recompressed` fails if any of a
pack's bitmaps ever loses `compress/mode=0` or that flag. If it does fail,
fix the `.import` — do not "fix" the test.

## 2. Bindings — the decisions (`data/maps/<id>/`)

- `realm_bindings.csv` — which kingdom is `player_realm`, `raider_realm`,
  `neighbor_realm`, `empire_realm`. The authored story assumes the raider
  lies west of the player, the neighbour north, and the player borders all
  three: pick kingdoms that fit, or the prose will read wrong. It also needs
  the neighbour to be no one's vassal and the raider to open neither an Enemy
  nor bound by treaty: where the export says otherwise, change the state's
  `diplomacy` in the export, both ways, and import again.
- `political/landless_realms.csv` — the realms no state of the export is, which open with no land: the lords
  in revolt, bound to `rebel_realm`. `label` is worded in every language (`map.realm.*`), unlike a kingdom's. `enemy_of`: the slots they are at war with. No other pack has
  arms to lend them, so pin theirs in `arms_bindings.csv` (section 3).
- `house_bindings.csv` — each court family's provinces (the crown's is the
  capital's province alone).
- `command_bindings.csv` — the lands of a command the story speaks of: `western` is the provinces on
  the raider's border and those behind them. Who holds it takes its regiments into a revolt
  (`data/council/revolt_commands.csv`).
- `map_info.csv` comes from the import (its `lat_n` / `lat_s` / `lon_w` /
  `lon_e` from the export's `mapCoordinates` — the WAR ROOM's graticule,
  `MapCoords`; an older import without them spans the globe and warns);
  `arms_bindings.csv` is optional.
- **Names.** The export's names are forged letter by letter, so every place gets one of our own.
  `realm_name_styles.csv` says in which style each realm names its places (`english`, `french`,
  `german`, …; the row with no kingdom is the land no realm holds) and what share of them keeps an
  older people's names. The words of each style are in `data/world/place_name_parts.csv`. Then run
  `python3 tools/map_import/name_places.py --map <id>`: it writes `place_names.csv`
  (`kind,code,label`; towns, manors, provinces, rivers, regiments, landmarks), and no two towns,
  manors or rivers share a name. Run it again after an import, or after a change to these tables;
  `tools/map_import/test_name_places.py` fails while the file is not what the tool makes.
- `place_name_overrides.csv` — `kind,code,label,full_name`, written by hand, has the last word: the
  capitals, the player's own towns and rivers, the places the story names, the hazards (`zone`), a
  kingdom's `full_name` (the raiders' is a khanate). Codes never change: saves, data and tests go by them.
  A hazard's name is also in `locale/en.po` and `zh.po` (`map.hazard.<code>.label`).
  A province's kind (County, March) goes by `data/world/province_forms.csv` instead.

## 3. Coats of arms — usually nothing to do

`G -s tools/map_import/arms_report.gd -- --map <id>` says where each kingdom's and
house's arms come from. A pack with no arms of its own BORROWS every other
pack's installed art, in its own fixed order and never twice while the pool
lasts (HouseArms; beria gives 7 kingdom and 191 house arms, and nine of its own 200 houses are bound to one of them). A house is a
family, and every unbound province is its own family, so a map needs about
one house arms per province. Pin any key to a chosen coat of arms with
`arms_bindings.csv` (`key,arms`; `arms` is `res://...png` or
`<pack>/<key>`). Only when the report says **SHORT** do new arms need
generating: `arms_prompts.py --pack <id>`, generate, `ARMS_PACK=<id>
install_map_art.py arms`.

## 4. Check

- `./run_tests.sh` — fixtures derive their kingdoms, capitals and roads from
  the pack; a failure here is a real difference in the new map.
- Look at it: `Godot --path . res://scenes/tools/snapshot_screen.tscn -- --out /tmp/x.png`
  (`--screen root --layer "3d map"` for the 3D map).
- Numbers tuned on beria that may want retuning: the high-ground bands
  (`map_biome_hill/mountain/peak_height`), the 3D scale (50 m per pack px —
  a larger canvas is a larger world; `map3d_zoom_*`), and the economy seeded
  from the towns' production.

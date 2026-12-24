# The town walls' stone and slate

From Poly Haven, CC0; each a diffuse, its OpenGL normal map and its heights (white stands out):

- `rubble*.jpg`: `castle_wall_varriation` (https://polyhaven.com/a/castle_wall_varriation), the faces of walls and towers
- `ashlar*.jpg`: `medieval_blocks_03` (https://polyhaven.com/a/medieval_blocks_03), their dressed stone
- `slate*.jpg`: `roof_slates_02` (https://polyhaven.com/a/roof_slates_02), the roofs

Used by `scenes/map3d/materials/town_wall.tres`, `town_wall_ashlar.tres` and
`town_wall_slate.tres`; the walls, gates and towers themselves are built at run time by
`Map3DWallMasonry`. The palaces (`scenes/models/buildings/palace*.tscn`) wear the ashlar and the
slate too, and the churches' stone (`church_kit/`) is made from the ashlar and the rubble
by `tools/map3d/churches/build_churches.py`.

#!/bin/sh
# Build one pack's 3D map, the whole chain:
#   tools/map3d/build_pack.sh [--map ID]      (default: data/world/maps.csv is_default)
# export_manor_land -> bake_world.py -> bake_march_grid.py -> bake_trees.py -> bake_relief_ao.py -> build_world.gd -> bake_layers.gd (each
# stage records its inputs: bake_inputs.py) -> routes_ashore.gd --settled (no road or trail lies over
# the sea or along in a river as this bake draws it; a course it had to move asks for another bake), into
# the pack's maps.csv map3d_dir (default assets/3D/terrain/<id>) and the world
# scene into scenes/map3d/worlds/<id>.tscn: manifest.json is written
# once the scene saves, then the static layers baked against it (layers/).
# The textures (pack_textures.py, Blender) are shared by every pack and built
# once — see README.
set -e
cd "$(dirname "$0")/../.."
MAP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --map)
      if [ $# -lt 2 ]; then
        echo "usage: $0 [--map ID]" >&2
        exit 2
      fi
      MAP="$2"; shift 2 ;;
    *) echo "usage: $0 [--map ID]" >&2; exit 2 ;;
  esac
done
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ -n "$MAP" ]; then
  "$GODOT" --headless --path . -s tools/map3d/export_manor_land.gd -- --map "$MAP"
  python3 tools/map3d/bake_world.py --map "$MAP"
  python3 tools/map3d/bake_march_grid.py --map "$MAP"
  python3 tools/map3d/bake_trees.py --map "$MAP"
  python3 tools/map3d/bake_relief_ao.py --map "$MAP"
  "$GODOT" --headless --path . -s tools/map3d/build_world.gd -- --map "$MAP"
  "$GODOT" --headless --path . -s tools/map3d/bake_layers.gd -- --map "$MAP"
  python3 tools/map3d/bake_inputs.py --stamp terrain --map "$MAP"
  "$GODOT" --headless --path . -s tools/map_import/routes_ashore.gd -- --map "$MAP" --settled
else
  "$GODOT" --headless --path . -s tools/map3d/export_manor_land.gd
  python3 tools/map3d/bake_world.py
  python3 tools/map3d/bake_march_grid.py
  python3 tools/map3d/bake_trees.py
  python3 tools/map3d/bake_relief_ao.py
  "$GODOT" --headless --path . -s tools/map3d/build_world.gd
  "$GODOT" --headless --path . -s tools/map3d/bake_layers.gd
  python3 tools/map3d/bake_inputs.py --stamp terrain
  "$GODOT" --headless --path . -s tools/map_import/routes_ashore.gd -- --settled
fi
echo "build_pack: done — see the manifest line above (<map3d_dir>/manifest.json)"

"""Install build: the mounted spy on the light horse (README.md beside this file).

Source (git-ignored, read only): assets/3D/model_wip/blender_output/units/spy/spy_rig_05_ride.blend
(the game-budget body `Spy_body` with its own baked maps on ARP rig `rig`, `Horse_light` on `horse_rig_light`;
every rider clip an action on `rig` naming its horse action in act["horse"]). Headless, nothing saved:

  Blender -b -y SOURCE.blend --python tools/units3d/spy_arp/game_export.py -- ROOT [OUT.json]

The work is the commander's exporter (tools/units3d/commander_arp/game_export.py) with no banner; only what differs is set
here. GALLOP and IDLE are the names the courier layer plays (Map3DLayerCouriers).
"""
import importlib.util
import json
from pathlib import Path
import sys

_spec = importlib.util.spec_from_file_location("commander_export", Path(__file__).resolve().parents[1] / "commander_arp/game_export.py")
E = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(E)

E.NAME = "spy"
E.KNIGHT, E.HORSE, E.HORSE_RIG, E.BANNER = "Spy_body", "Horse_light", "horse_rig_light", None
E.GAME = {"GALLOP": "SPY_RUN", "WALK": "SPY_WALK", "IDLE": "SPY_IDLE"}
E.LOOPS, E.RUN, E.REST = set(E.GAME), "GALLOP", ("IDLE", 1)
E.REIN_HAND = {".l": "hand.l", ".r": "hand.r"}     # he rides with a rein in each hand

if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    text = json.dumps(E.install(argv[0]), indent=1, default=str)
    if len(argv) > 1:
        Path(argv[1]).write_text(text)
    print("SPY_EXPORT", text[:3000])

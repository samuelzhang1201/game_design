"""Put re-authored clips of a fresh export into the shipped GLB in place of its own, and nothing else.

    python3 tools/units3d/soldier_arp/hit_transplant.py SHIPPED.glb EXPORT.glb HIT HIT_2

EXPORT.glb is the arm's game_export.py output: it has no PIVOT pair, so installing it whole would mean solving the pivots
again. Every animated node is matched by name and its rest must equal the shipped one. The shipped tables and bytes stay,
the old clips' keys among them, unread (about 0.1 MB an arm; a whole re-export drops them)."""
import importlib.util
from pathlib import Path
import sys

import numpy as np

_spec = importlib.util.spec_from_file_location(
    'death_transplant', Path(__file__).resolve().parents[1] / 'royal_install/death_transplant.py')
_death = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_death)
TOL = 1e-4


def transplant(shipped, export, clips):
    gl, binary = _death.read(shipped)
    egl, ebin = _death.read(export)
    by_name = {n.get('name'): i for i, n in enumerate(gl['nodes'])}
    at = {a['name']: i for i, a in enumerate(gl['animations'])}

    def rest(n):
        return np.concatenate([n.get('translation', [0, 0, 0]), n.get('rotation', [0, 0, 0, 1]), n.get('scale', [1, 1, 1])])
    for clip in clips:
        src = next(a for a in egl['animations'] if a['name'] == clip)
        anim, inputs = {'name': clip, 'channels': [], 'samplers': []}, {}
        for ch in src['channels']:
            node = egl['nodes'][ch['target']['node']]
            mine = by_name[node['name']]
            if np.abs(rest(node) - rest(gl['nodes'][mine])).max() > TOL:
                raise ValueError(f"{node['name']}: rest differs")
            s = src['samplers'][ch['sampler']]
            if s['input'] not in inputs:
                inputs[s['input']] = _death._append(gl, binary, _death.accessor(egl, ebin, s['input']), egl['accessors'][s['input']])
            out = _death._append(gl, binary, _death.accessor(egl, ebin, s['output']), egl['accessors'][s['output']])
            anim['samplers'].append({'input': inputs[s['input']], 'output': out, 'interpolation': s.get('interpolation', 'LINEAR')})
            anim['channels'].append({'sampler': len(anim['samplers']) - 1, 'target': {'node': mine, 'path': ch['target']['path']}})
        gl['animations'][at[clip]] = anim
    gl['buffers'][0]['byteLength'] = len(binary)
    return _death.write(gl, binary)


if __name__ == '__main__':
    path = Path(sys.argv[1])
    path.write_bytes(transplant(path.read_bytes(), Path(sys.argv[2]).read_bytes(), sys.argv[3:]))
    print(f'{path}: {", ".join(sys.argv[3:])} replaced')

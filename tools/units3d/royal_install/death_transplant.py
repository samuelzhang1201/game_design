"""Append the king's DEATH clip to the shipped royal.glb, nothing else (owner 2026-12-02: Blender 里做 DEATH;
royal.glb and its seals may change for this clip only).

    python3 tools/units3d/royal_install/death_transplant.py SHIPPED.glb DEATH.glb

DEATH.glb is death_export.py's export of the same rig. Its channels are matched to the shipped nodes by name (install.py's
BONES renames: the horse's Head is head_h, the king's R_Head is head); every matched node's rest transform must equal the
shipped one, so a channel means the same local motion in both files. The clip's accessors are appended to the BIN and ONE
new animation `DEATH` is added; every original JSON table entry and BIN byte, the other clips, meshes, skins and binds are
kept (install.py's half turn sits on the root node, which no channel targets).
"""
import importlib.util
import json
from pathlib import Path
import sys

import numpy as np

_spec = importlib.util.spec_from_file_location(
    'archer_march_transplant', Path(__file__).resolve().parents[1] / 'archer_arp/march_transplant.py')
_archer = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_archer)
read, write, accessor = _archer.read, _archer.write, _archer.accessor

BONES = {"Head": "head_h", "R_Head": "head"}  # install.py's
TOL = 1e-4


def _append(gl, binary, values, like):
    binary += b'\0' * (-len(binary) % 4)
    data = np.ascontiguousarray(values, '<f4').tobytes()
    gl['bufferViews'].append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': len(data)})
    binary += data
    new = {k: v for k, v in like.items() if k not in ('bufferView', 'byteOffset', 'min', 'max', 'count')}
    new.update({'bufferView': len(gl['bufferViews']) - 1, 'count': int(values.shape[0])})
    if values.shape[1] == 1:
        new.update({'min': [float(values.min())], 'max': [float(values.max())]})
    gl['accessors'].append(new)
    return len(gl['accessors']) - 1


def transplant(shipped, death):
    gl, binary = read(shipped)
    dgl, dbin = read(death)
    if any(a['name'] == 'DEATH' for a in gl['animations']):
        raise ValueError('the shipped GLB already has DEATH')
    named = [a for a in dgl['animations'] if a['name'] == 'DEATH']
    if not named and len(dgl['animations']) != 1:
        raise ValueError('DEATH.glb must hold DEATH or exactly one clip')
    src = (named or dgl['animations'])[0]          # (an ACTIVE_ACTIONS export names its one clip "Animation")
    by_name = {n.get('name'): i for i, n in enumerate(gl['nodes'])}
    rest = lambda n: [n.get('translation', [0, 0, 0]), n.get('rotation', [0, 0, 0, 1]), n.get('scale', [1, 1, 1])]
    anim = {'name': 'DEATH', 'channels': [], 'samplers': []}
    inputs = {}
    for ch in src['channels']:
        dnode = dgl['nodes'][ch['target']['node']]
        name = BONES.get(dnode['name'], dnode['name'])
        if name not in by_name:
            raise ValueError(f'no shipped node {name}')
        snode = gl['nodes'][by_name[name]]
        for a, b in zip(rest(dnode), rest(snode)):
            if np.abs(np.array(a) - np.array(b)).max() > TOL:
                raise ValueError(f'{name}: rest differs ({a} vs {b})')
        sampler = src['samplers'][ch['sampler']]
        if sampler['input'] not in inputs:
            inputs[sampler['input']] = _append(gl, binary, accessor(dgl, dbin, sampler['input']), dgl['accessors'][sampler['input']])
        out = _append(gl, binary, accessor(dgl, dbin, sampler['output']), dgl['accessors'][sampler['output']])
        anim['samplers'].append({'input': inputs[sampler['input']], 'output': out, 'interpolation': sampler.get('interpolation', 'LINEAR')})
        anim['channels'].append({'sampler': len(anim['samplers']) - 1, 'target': {'node': by_name[name], 'path': ch['target']['path']}})
    gl['animations'].append(anim)
    gl['buffers'][0]['byteLength'] = len(binary)
    return gl, binary, len(anim['channels'])


def main():
    shipped, death = map(Path, sys.argv[1:3])
    before = shipped.read_bytes()
    gl, binary, n = transplant(before, death.read_bytes())
    shipped.write_bytes(write(gl, binary))
    print(f'{shipped}: DEATH appended ({n} channels), clips {[a["name"] for a in gl["animations"]]}')


if __name__ == '__main__':
    main()

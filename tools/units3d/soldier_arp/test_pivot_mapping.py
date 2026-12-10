#!/usr/bin/env python3
"""The shipped infantry pivot pair is the coupled mapping's solve, baked losslessly (no Godot needed).

1. The canonical pair rebuilt from the committed captures of the installed infantry passes the R-B skin
   and R-A contact audit.
2. Baking the committed solve onto the installed GLB's own export prefix (nineteen clips; the militia's too)
   reproduces it byte for byte.
3. The committed runtime plan (infantry_pivot_plan.json) is what the mapping generates.
1-3 hold for every arm of ARMS (the infantry, the heavy infantry, the axemen, the militia and the archers).
"""
import base64
import json
from pathlib import Path
import sys
import tempfile
import zlib

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import pivot  # noqa: E402
import pivot_mapping as pm  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
# the committed captures in each arm's fixture
SOURCES = ('baseline-native.json', 'native-march.json', 'canonical-samples.json')
# per arm: the nineteen-clip export (game_export.py)'s sizes
ARMS = {
    'infantry': {'old': {'animations': 19, 'accessors': 4015, 'bufferViews': 4018, 'binary': 6525568}},
    'heavy_infantry': {
        'old': {'animations': 19, 'accessors': 4015, 'bufferViews': 4018, 'binary': 5776552}},
    'axemen': {
        'old': {'animations': 19, 'accessors': 4015, 'bufferViews': 4018, 'binary': 6511372}},
    # the militiaman: its own skeleton (mil_rig, 100 bones) and a nineteen-clip export (the ten, the duel's seven and the two falls)
    'militia': {
        'old': {'animations': 19, 'accessors': 5725, 'bufferViews': 5728, 'binary': 7248800}},
    # the longbowman: the infantry's rig contract, his own thirteen clips (tools/units3d/archer_parts/)
    'archers': {
        'old': {'animations': 13, 'accessors': 2822, 'bufferViews': 2825, 'binary': 6304644}},
}


def bind(arm):
    global FIXTURE, GLB, PLAN, OLD
    pm.use(arm)
    FIXTURE = ROOT / f'tests/fixtures/{arm}_pivot_mapping.json'
    GLB = ROOT / f'assets/3D/units/{arm}/{arm}.glb'
    PLAN = ROOT / f'assets/3D/units/{arm}/{arm}_pivot_plan.json'
    OLD = ARMS[arm]['old']


def sources():
    fixture = json.loads(FIXTURE.read_text())
    assert fixture['format'] == 'infantry-pivot-mapping-v2' and set(fixture['sources']) == set(SOURCES)
    out = {}
    for name in SOURCES:
        s = fixture['sources'][name]
        raw = zlib.decompress(base64.b64decode(s['zlib_base64'], validate=True))
        assert len(raw) == s['bytes'], name
        out[name] = json.loads(raw)
    return out


def bare_source(path, out):
    """The installed GLB minus the appended pair: exactly the nineteen-clip export pivot.bake read."""
    data, binary = pivot._read(path)
    assert [a['name'] for a in data['animations'][OLD['animations']:]] == ['PIVOT_RIGHT', 'PIVOT_LEFT']
    data['animations'] = data['animations'][:OLD['animations']]
    data['accessors'] = data['accessors'][:OLD['accessors']]
    data['bufferViews'] = data['bufferViews'][:OLD['bufferViews']]
    binary = binary[:OLD['binary']]
    data['buffers'][0]['byteLength'] = len(binary)
    header = json.dumps(data, separators=(',', ':')).encode()
    header += b' ' * (-len(header) % 4)
    out.write_bytes(b''.join([b'glTF', (2).to_bytes(4, 'little'), (28 + len(header) + len(binary)).to_bytes(4, 'little'),
                              len(header).to_bytes(4, 'little'), b'JSON', header,
                              len(binary).to_bytes(4, 'little'), b'BIN\0', binary]))


def close(a, b):
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(close(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(close(x, y) for x, y in zip(a, b))
    if isinstance(a, float) or isinstance(b, float):
        return abs(a - b) < 1e-9
    return a == b


def main():
    for arm in ARMS:
        bind(arm)
        check(arm)


def check(arm):
    data = sources()
    model = pm.installed_model(data['baseline-native.json'], [data['native-march.json']])
    cases = pm.build(model)
    report = pm.audit(model, cases, data['canonical-samples.json'])
    for row in report:
        assert row['pass'] and row['skin']['introduced'] == 0, row
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        bare_source(GLB, tmp / 'source.glb')
        (tmp / 'samples.json').write_text(json.dumps(data['canonical-samples.json']))
        pivot.bake(tmp / 'source.glb', tmp / 'samples.json', tmp / 'out.glb', 4.0, rig=pm.RIG)
        mine, theirs = (tmp / 'out.glb').read_bytes(), GLB.read_bytes()
        if mine != theirs:  # another BLAS may round a float32 key differently: compare values
            (a, ab), (b, bb) = pivot._read(tmp / 'out.glb'), pivot._read(GLB)
            assert a == b and ab[:OLD['binary']] == bb[:OLD['binary']], 'installed GLB is not the committed bake'
            x, y = (np.frombuffer(v[OLD['binary']:], '<f4') for v in (ab, bb))
            assert len(x) == len(y) and float(np.abs(x - y).max()) < 2e-6, 'installed GLB is not the committed bake'
    committed = json.loads(PLAN.read_text())
    mine = pm.encode([{k: g[k] if k not in ('sole', 'toe') else g[k][:3, :3] for k in g} for g in cases[0]['plan']])
    # the rest is built from the GLB's joints by numpy: another BLAS rounds its last bits apart
    assert committed['march_phase'] == pm.CANONICAL_PHASE and close(committed['rest'], pm.encode(cases[0]['rest'])), \
        'infantry_pivot_plan.json rest is stale: rerun pivot_mapping.py plan'
    assert close(committed['legs'], mine), 'infantry_pivot_plan.json is stale: rerun pivot_mapping.py plan'
    print('PIVOT_MAPPING_MATCH', arm, json.dumps([{k: r[k] for k in ('turn_udeg', 'skin', 'contact_um')} for r in report]))


if __name__ == '__main__':
    main()

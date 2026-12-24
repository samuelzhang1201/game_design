"""Unit tests for check_house_models.py, the comparison with a source and the reading of
the houses on the map: each holds a wrong verdict the tool would otherwise give on a
good model, or on a broken one.

  python3 -m pytest tools/map3d/test_check_house_models.py
"""
import os

import check_house_models as chm
import numpy as np
import pytest


def _box(lo, hi):
    """A closed box, 12 triangles, glTF's y up."""
    c = np.array([[(lo, hi)[(i >> k) & 1][k] for k in range(3)] for i in range(8)], float)
    quads = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
    return np.array([[c[q[i]] for i in tri] for q in quads for tri in ((0, 1, 2), (0, 2, 3))])


def test_the_footing_is_not_taken_for_a_surface_that_moved():
    house = _box((0, 0, 0), (6, 5, 6))
    footing = _box((-0.2, -18, -0.2), (6.2, 0.45, 6.2))      # its lid lies flat inside the house
    tri = np.concatenate([house, footing])
    stands = chm.standing(tri)
    assert stands[:12].all() and not stands[12:].any()
    _p95, most = chm.moved(tri, stands, house)
    assert most < 1e-9


def test_a_part_the_reduction_lost_is_found():
    house, chimney = _box((0, 0, 0), (6, 5, 6)), _box((1, 5, 1), (2, 9, 2))
    _p95, most = chm.moved(house, np.ones(12, bool), np.concatenate([house, chimney]))
    assert most > chm.MOVED_MAX


def test_a_source_is_turned_scaled_and_stood_on_the_floor():
    house = np.concatenate([_box((-4, 0, -2), (4, 3, 2)), _box((2, 3, -1), (3, 5, 1))])
    # the same house a tenth the size, off its place, turned back by a quarter
    raw = np.stack([-house[:, :, 2], house[:, :, 1], house[:, :, 0]], axis=2) * 0.1 + np.array([0.3, -0.7, 0.2])
    assert chm.stand(raw, house, 90.0) == pytest.approx(house, abs=1e-9)
    assert np.abs(chm.stand(raw, house, -90.0) - house).max() > 1.0


def _built(house):
    return os.path.join(chm.OUT, house, house + ".glb")


def test_a_house_of_several_levels_is_measured_at_its_fullest():
    parts = chm.surfaces(_built("cottage_a"))
    assert [s["material"] for s in parts] == ["hh_roof0_cottage_a", "hh_wall0_cottage_a", "hh_window0_cottage_a"]


def test_a_file_without_pictures_is_measured_with_its_scenes():
    assert set(chm.scene_pictures("cottage_a")) == {0, 1, 2}
    rows = chm.check(_built("cottage_a"), "cottage_a")
    assert [what for what, must, ok, _figures in rows if must and not ok] == []
    assert sum(what == "texels" for what, _must, _ok, _figures in rows) == 2      # the walls and the roof

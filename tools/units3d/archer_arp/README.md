# archer_arp (shared leftovers)

The archers' figure is now `tools/units3d/archer_parts/`. Three files here are shared by the other arms and stay:

- `pivot_import.gd`: the post-import script every unit GLB's `.import` with a PIVOT pair names (re-keys the pair exactly).
- `clip_import.gd`: does the same, then takes out of the clips every channel that stands at its bone's rest in
  all of them. The `.import` of the units exported with a key on every bone name it: the cavalry (107 of 360
  channels are left), the commander (85 of 372), the spy (78 of 348) and the gun crew (71 of 234);
  the militia's too (84 of 106).
- `march_transplant.py` (+ `test_march_transplant.py`): the MARCH channel transplant the cavalry and royal
  pipelines load.

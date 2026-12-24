# archer_arp (shared leftovers)

The archers' figure is now `tools/units3d/archer_parts/`. Two files here are shared by the other arms and stay:

- `pivot_import.gd`: the post-import script every unit GLB's `.import` names, the cavalry's through `cavalry_arp/clip_import.gd` (re-keys the PIVOT pair exactly).
- `march_transplant.py` (+ `test_march_transplant.py`): the MARCH channel transplant the cavalry and royal
  pipelines load.

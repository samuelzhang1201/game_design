# Correcting a generated PBR map by material

Use this whenever a model arrives with a metallic-roughness map somebody else made: a Tripo or other
AI generation, a scan, a marketplace asset. Do it BEFORE the look is judged and before the map is baked
onto a decimated mesh or packed into an atlas, because every later step copies the error.

## The defect

A generated map tends to give every surface the same middling answer. Measured on the Tripo commander
(2026-11-30, per part, area weighted): metallic 0.41 to 0.47 and roughness 0.61 to 0.71 on steel, red
cloth, leather, the feather and the face alike. The owner's words for the result: 衣服的材质错误，太油光
(the clothing's material is wrong, too oily).

Metallic is not a look to tune. It states what the surface IS: a metal reflects with its base colour
and has no diffuse; a dielectric (cloth, leather, skin, wood, feather, paint) has a diffuse colour and a
small colourless reflection. A dielectric at metallic 0.5 draws half its colour as a tinted mirror,
which reads as wet or greasy under any light, and no roughness value repairs it. Scaling the whole
map's metallic down (a global `x 0.45`) only makes the cloth less greasy and the steel less steel.

## Check first: is it the wiring or the data

1. The image's colour space is `Non-Color`. `sRGB` on a data map pushes mid values down and makes
   everything glossier.
2. glTF packing is G = roughness, B = metallic (R = occlusion when present): `Separate Color`, Green to
   `Roughness`, Blue to `Metallic`. A swapped pair gives rough metal and shiny cloth.
3. Nothing else is adding gloss: `Coat Weight` 0, `Specular IOR Level` 0.5, `Sheen Weight` 0 unless set
   on purpose.
4. Then MEASURE the data per part, not by eye: area-weighted mean metallic and roughness of every part
   or material region. If cloth, skin or leather reads metallic above about 0.1, the data is wrong.

## The correction

1. **Classify parts by what they are**, from the model's own structure (a parts export's part id kept
   as a face attribute, material slots, vertex groups). Render the parts in flat distinct colours
   beside the textured model and name each one; colour statistics alone mistake a white feather or a
   grey beard for steel.
2. **Rasterise the classes into the map's UV space** and grow them into the bake's margin, so mip
   levels do not pull the old values back in at island borders.
3. **Set metallic by class**: 0 on every dielectric, untouched (or 1) on metal. Inside a cloth or
   leather part keep the texels that are plainly metal by their base colour: gilt studs and edging
   (warm yellow, bright, saturated) and bare steel fittings (bright, colourless).
4. **Place roughness in the material's own band**, keeping the map's texel-to-texel variation so the
   weave and wear survive: `new = clamp(centre + share x (old - mean of that class), floor, ceiling)`.

| Class | Metallic | Roughness centre | Share of variation kept | Floor .. ceiling |
|---|---|---|---|---|
| Woven cloth, wool, linen, velvet | 0 | 0.88 | 0.35 | 0.75 .. 0.97 |
| Leather (belt, boots, gloves) | 0 | 0.62 | 0.50 | 0.45 .. 0.80 |
| Skin, hair | 0 | 0.60 | 0.40 | 0.45 .. 0.75 |
| Feather, fur | 0 | 0.90 | 0.30 | 0.80 .. 0.97 |
| Raw or painted wood | 0 | 0.65 | 0.40 | 0.50 .. 0.80 |
| Steel plate, mail, gilt, brass | 1 (or as supplied) | as supplied | 1 | as supplied |

5. **Write a NEW map file** beside the old one and point the material at it. Base colour, normal map
   and UVs are not touched, so masks and atlases built on them stay valid.
6. **Report the numbers** per class, before and after, and look at the result under the lighting the
   asset ships in, before against after.

Worked example, with the rasteriser and the class table in about forty lines of numpy and PIL:
`assets/3D/model_wip/blender_output/units/commander/scripts/t1_mr_fix.py` (input from
`t0_dump_uv.py`). Its result: cloth metallic 0.47 to 0, roughness 0.71 to 0.88; leather 0.42 to 0,
0.63 to 0.62; skin 0.41 to 0; feather 0.47 to 0, 0.66 to 0.90; metal untouched.

## Where it sits in a pipeline

- Before a decimation bake (`blender-decimate-quality`): correct the high model's map, then bake the
  corrected map onto the low mesh.
- When the bake is already done: correct the baked map with the LOW mesh's UVs and part ids, as the
  commander was.
- An exporter that scales metallic for the game (`GAME_METAL` in `tools/units3d/*/game_export.py`) acts
  on real metal only once the map is corrected: dielectrics stay at 0 through it.

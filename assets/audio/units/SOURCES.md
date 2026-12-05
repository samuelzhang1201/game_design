# Unit sounds

## Freesound

All Freesound files are CC0 1.0 (public domain) from freesound.org; no attribution required.

| File | Use | Author | Source |
|---|---|---|---|
| 770083__vrymaa__footsteps-knight-team-walk-run-castle-hall.wav | heavy-armour infantry marching | Vrymaa | https://freesound.org/people/Vrymaa/sounds/770083/ |
| 384890__ali_6868__knight-right-footstep-on-gravel-5-with-chainmail.wav | armoured footstep on gravel, chainmail | Ali_6868 | https://freesound.org/people/Ali_6868/sounds/384890/ |
| 868714..868718__benparamoreaudio__bodyhit_1..5.wav (pack "Body impacts", https://freesound.org/people/BenParamoreAudio/packs/46235/) | a duel blow that lands (HIT) | BenParamoreAudio | https://freesound.org/people/BenParamoreAudio/sounds/868714/ (…868718) |

## The game's loops (cut from the originals, which stay git-ignored in `source/`)

| Loop | Cut from | How |
|---|---|---|
| impact_hit_1..5.wav | 868714..868718 (BenParamoreAudio), whole, in id order (owner 2026-11-22: A — Ovani 格挡 + CC0 命中) | mono 44.1 kHz, 0.08–0.10 s, leading silence trimmed (the attack at the first sample), peak -3 dBFS |
| march_armour.wav | 770083 (Vrymaa), the WALK section 4–22 s (the run after 26 s is left out) | mono 44.1 kHz, 17 s, 1 s crossfade tail→head so it loops seamless; the castle hall's echo then taken out (owner 2026-12-04: 有很大很明显回音，请抹去; picked the strongest of three) by `tools/audio/dereverb.py --t60 2.5 --floor-db -40`, run on the committed loop as a circle so it still loops seamless, at its own -22.5 LUFS under a -1 dBFS ceiling |

## Ovani Sound, *Sound FX Starter Pack Vol. 1* (bought by the owner; royalty-free licence, https://ovanisound.com/policies/terms-of-service)

The pack itself stays git-ignored in `assets/audio/Sound FX Starter Pack Vol. 1/`; only the cuts below are committed.

| File | Cut from | How |
|---|---|---|
| march_gallop.wav | `Medieval/Horse Gallop Loop.wav` (owner 2026-10-14: 所有骑兵前进的音效换成Horse Gallop Loop.wav), whole — the pack's own seamless loop | mono 44.1 kHz, 12.1 s, -20 LUFS (+2.5 dB under a limiter, peak -1 dBFS) |
| impact_clash_1.wav | `Medieval/Parry.wav` (owner 2026-11-22: 格挡用 Parry / Shield Block), the clang, faded out 0.9–1.2 s | mono 44.1 kHz, 1.2 s, leading silence trimmed, peak -3 dBFS |
| impact_clash_2.wav | `Medieval/Shield Block.wav`, whole | mono 44.1 kHz, 0.38 s, peak -3 dBFS |
| swing_whoosh.wav | `Medieval/Weapon Whoosh.wav` (owner 2026-11-29: 攻击的声音应用到游戏中), its first 0.24 s with every tone taken out: the pack's clip is a blade's ring (narrow resonances at 1320 / 1795 / 2070 / 2855 / 3855 / 4140 / 4610 Hz, 14x over their neighbours, from its first sample), which several pitched voices at once turned into an electronic tone (owner 2026-11-30: 近战挥击的时候总有奇怪的电子音; notching three of them was not enough: 还有电子音). `tools/audio/detone.py` keeps each short-time spectrum's broad shape (its median over 900 Hz) with a fixed pseudo-random phase, so only the air's swish is left | mono 44.1 kHz, 0.24 s, leading silence trimmed, faded out over the last 0.10 s, peak -3 dBFS |
| volley_shot.wav | `Medieval/Bow Shoot.wav` (owner 2026-11-29: 射箭和箭命中的声音也接进去), faded out 0.4–0.5 s | mono 44.1 kHz, 0.5 s, leading silence trimmed, peak -3 dBFS |
| volley_arrow.wav | `Medieval/Arrow Hit.wav`, faded out 0.3–0.4 s | mono 44.1 kHz, 0.4 s, leading silence trimmed, peak -3 dBFS |
| garrison_equip.wav | `Medieval/Equip.wav` (owner 2026-10-14: 转驻防的时候加入Equip.wav的音效), whole — two light clinks at 0.10 / 0.14 s, the clank at 0.25 s (balance `map3d_unit_settle_hit_s`), a rattle to 0.6 s | mono 44.1 kHz, 0.76 s, -20 LUFS |

The loops play through their `.import` (`edit/loop_mode=2`, QOA); the settle sound does not loop. `unit_sounds.tres` maps each arm to its march loop: infantry, archers and artillery march to the armour, cavalry and the royal piece to the gallop. `settle_sounds.tres` maps an arm to the sound it settles into GARRISON with: the infantry's Equip. The chainmail single step (384890) is kept in `source/` unused. `impact_sounds.tres` maps a duel blow's kind to an `AudioStreamRandomizer` over its cuts (pitch ×1.08, ±1.5 dB): `BLOCK` the two clashes, `HIT` the five thuds (Map3DUnitSound.play_impacts). `SWING` is the one whoosh (same spread), sounded on the striker before the blow (Map3DUnitSound.play_swings). `volley_sounds.tres` maps the arrow rain's `SHOT` (a release) and `ARROW` (a landing) to a randomizer over its cut (Map3DUnitSound.play_points).

# Battle sounds

## Freesound

Every source is CC0 1.0 (public domain) on freesound.org; no attribution is required, and the authors are named here anyway. Each was taken from the sound page's public high-quality preview (`<id>_<user>-hq.mp3`, 128 kbps MP3), which downloads without a login; the originals are not kept.

| File | Use | Author | Source (original name) |
|---|---|---|---|
| parley_horn.wav | the parley's horn, sounded from the crown's line as the champions ride out (GameArt.PARLEY_SOUNDS `HORN`) | Artiom_Constantinov | https://freesound.org/people/Artiom_Constantinov/sounds/856540/ ("medieval viking horn", a real horn recorded with a Sennheiser MKE 600 on a Zoom H6) |
| duel_cheer.wav | the crown's line cheering its champion's win (`CHEER`) | WelvynZPorterSamples | https://freesound.org/people/WelvynZPorterSamples/sounds/621374/ ("Rowdy Group Hype Yell 1 - WITH reverb.wav", a group of men roaring before battle) |
| duel_groan.wav | the crown's line groaning at its champion's fall (`GROAN`) | ShangusBurger (GameSoundCon 2024 walla session) | https://freesound.org/people/ShangusBurger/sounds/763880/ ("CRWDReac_Crowd Sigh In Disappointment_ShaneVincent_GSC24_XY-AKG214-96k.wav", the XY stereo take) |

## How each was cut

Each cut is mono 44.1 kHz 16-bit, faded in over 0.02 s and out at its end, and levelled to -18 LUFS integrated (true peak under -1.5 dBFS), 2 LU over the march loops of `assets/audio/units/`. The calls play once through their `.import` (no loop) from `parley_sounds.tres`.

| File | Cut from the preview | Length | Level |
|---|---|---|---|
| parley_horn.wav | the first blast, 0.2–4.4 s, its own decay kept, faded out over the last 0.8 s | 4.2 s | -18.0 LUFS, peak -11 dBFS |
| duel_cheer.wav | 1.8–8.3 s of the roar, faded out over the last 1.5 s | 6.5 s | -18.0 LUFS, peak -6 dBFS |
| duel_groan.wav | 0.8–6.0 s, the first groan and the murmur after it, faded out over the last 1.5 s | 5.2 s | -18.4 LUFS, peak -1.5 dBFS |

class_name Map3DMarchLag
extends RefCounted
## A column does not march in lock-step: each figure's
## gait starts at its own hashed phase of the clip, and it makes up what it is off
## its place in its own time (Map3DMarchMen). All hashed from the
## regiment's id and the figure's index (String.hash is stable across runs; no
## RNG, no clock) and view-only: the simulation never sees it. Pure.


## A stable 0..1 (never 1) from a key. String.hash alone gives keys that differ
## only in their last character (figure 0, 1, 2 …) CONSECUTIVE hashes, so every
## figure drew the same share; murmur3's fmix32 spreads them over 0..1.
static func _unit(key: String) -> float:
	var h := key.hash() & 0xFFFFFFFF
	h ^= h >> 16
	h = (h * 0x85ebca6b) & 0xFFFFFFFF
	h ^= h >> 13
	h = (h * 0xc2b2ae35) & 0xFFFFFFFF
	h ^= h >> 16
	return float(h) / 4294967296.0


## The same stable 0..1 for any other view-only choice (Map3DClipChain).
static func unit(key: String) -> float:
	return _unit(key)


## Where in its MARCH clip figure `index` of `code` starts, as a share of the clip.
static func phase(code: String, index: int) -> float:
	return _unit("%s|phase|%d" % [code, index])


## The seconds in which a figure makes up what it is off its place: min_s..max_s.
static func tau(code: String, index: int, min_s: float, max_s: float) -> float:
	return min_s + _unit("%s|tau|%d" % [code, index]) * (max_s - min_s)


## A standing figure's playback rate, 1 +/- `spread`: a looped ATTACK / GARRISON
## / STANDBY drifts out of step across a rank.
static func rest_rate(code: String, index: int, spread: float) -> float:
	return 1.0 + (_unit("%s|rest_pace|%d" % [code, index]) * 2.0 - 1.0) * spread


## A figure's stature, 1 +/- `spread`: an
## exact-pace arm stands each figure at it and plays the piece's rate over it
## (Map3DUnitRig.keep_pace), so its cadence is its own and its feet still hold.
static func stature(code: String, index: int, spread: float) -> float:
	return 1.0 + (_unit("%s|stature|%d" % [code, index]) * 2.0 - 1.0) * spread

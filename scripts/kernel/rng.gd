class_name Rng
extends RefCounted

var _rng := RandomNumberGenerator.new()

func _init(start_seed: int = 0) -> void:
	_rng.seed = start_seed

func randi_range(from: int, to: int) -> int:
	return _rng.randi_range(from, to)

func randf() -> float:
	return _rng.randf()

func chance(p: float) -> bool:
	return _rng.randf() < p

## The seed this stream started from — Weather hashes it, so the skies are
## the campaign's own without drawing from the stream.
func seed_value() -> int:
	return int(_rng.seed)

func pick_weighted(weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var roll := _rng.randf() * total
	var acc := 0.0
	for i in weights.size():
		acc += weights[i]
		if roll < acc:
			return i
	return weights.size() - 1

func to_dict() -> Dictionary:
	# Seed and state as exact strings: a JSON number is a double, and a seed
	# above 2^53 would come back changed — and with it every campaign's weather.
	return {"seed": str(int(_rng.seed)), "state": str(_rng.state)}

## A hash of every saved field, read in place (GameState.fingerprints).
func fingerprint() -> int:
	return hash([_rng.seed, _rng.state])

## The same stream at the same point: draws from the clone and from this one
## give the same numbers, and neither moves the other.
func clone() -> Rng:
	var r := Rng.new(int(_rng.seed))
	r._rng.state = _rng.state
	return r

static func from_dict(d: Dictionary) -> Rng:
	# an older save carries the seed as a JSON number
	var seed_in: Variant = d["seed"]
	var r := Rng.new(String(seed_in).to_int() if seed_in is String else int(seed_in))
	r._rng.state = int(d["state"])  # String is auto-converted to int
	return r

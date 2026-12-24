class_name OpeningShotKind
extends RefCounted
## What draws one kind of the opening's shots (OpeningFilm.KIND_*): OpeningMapShot on the
## game's 3D map, OpeningLayerShot from a still cut into layers. The player begins it with
## the kind's own `begin`, which takes what that kind draws on, then shows each moment with
## `frame` and takes it off the screen with `end`.


## The picture `t` seconds into `shot`.
func frame(_shot: OpeningFilm.Shot, _t: float) -> void:
	pass


## Takes the shot off the screen and hands back whatever it was lent.
func end() -> void:
	pass

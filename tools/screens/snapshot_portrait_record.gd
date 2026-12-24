extends "res://tools/screens/snapshot_screen.gd"
## Existing GameRoot record path; use --screen root --speaker CHARACTER.

## --speaker names the record to open here, not a talk to stage.
func _wants_talk() -> bool:
	return false

func _process(delta: float) -> void:
	if _frames != 20:
		super._process(delta)
		return
	assert(_root != null and not _speaker.is_empty(), "Use --screen root --speaker CHARACTER")
	assert(session.kernel.state.characters.has(_speaker), "Unknown character")
	var before: Dictionary = session.kernel.state.to_dict()
	_root.battles.open_character_record(_speaker)
	var dossier := _root.battles.dossier as CharacterDossier
	assert(dossier.inspected_id == _speaker and dossier.visible)
	assert(CharacterPortrait.texture_for(_speaker) != null, "Missing chip")
	assert(CharacterPortrait.full_texture_for(_speaker) != null, "Missing full portrait")
	assert(dossier.get_node("%PortraitBox").get_node("FullArt") is TextureRect)
	assert(dossier.get_node("%BioArt").get_node("FullArt") is TextureRect)
	assert(session.kernel.state.to_dict() == before, "Inspection mutated campaign")
	print("portrait record verified: %s; chip/full loaded; campaign unchanged" % _speaker)
	super._process(delta)

class_name CharacterDossier
extends ConversationScene
## Reuse the original character's dossier without starting an audience or moving.
var inspected_id: String = ""

func _ready() -> void:
	_plate_arms = %PlateArms
	_build_skill_rows()
	_build_dossier_tabs()
	%DossierClose.pressed.connect(hide)

func show_character(id: String) -> void:
	if session.kernel.state == null or not session.kernel.state.characters.has(id): return
	inspected_id = id
	_show_speaker({"portrait_id":id, "speaker":session.kernel.state.characters[id].display_name})
	%AudienceTitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.dossier.title", {"name": session.kernel.state.characters[id].display_name})
	if _tab_index != 0: _select_tab(0)
	show()

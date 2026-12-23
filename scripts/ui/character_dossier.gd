class_name CharacterDossier
extends ConversationScene
## Reuse the original character's dossier without starting an audience or moving.
var inspected_id: String = ""

func _ready() -> void:
	dossier = SpeakerDossier.new(self)
	dossier.build()
	%DossierClose.pressed.connect(hide)

func show_character(id: String) -> void:
	if session.kernel.state == null or not session.kernel.state.characters.has(id): return
	inspected_id = id
	dossier.show_speaker({"portrait_id":id, "speaker":session.kernel.state.characters[id].display_name})
	__word_title()
	if dossier.tab_index != 0: dossier.select_tab(0)
	show()

## The window's title and its pages in the current language (again on a language change).
func reword() -> void:
	dossier.reword()
	if inspected_id != "" and session.kernel.state != null:
		__word_title()

func __word_title() -> void:
	%AudienceTitle.text = Words.say(session.kernel.data, session.kernel.state, "ui.dossier.title", {"name": session.kernel.state.characters[inspected_id].display_name})

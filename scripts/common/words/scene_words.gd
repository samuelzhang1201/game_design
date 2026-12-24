class_name SceneWords
extends RefCounted
## A scene's own texts in the current language (docs/design/I18N.md). A
## `.tscn` keeps its English, which the editor shows; the game reads each
## text from the table under `ui.scene.<scene>.<node>.<property>` (lower
## case, `/` as `.`), written there by tools/words/scene_words.py and checked by
## test_words. GameRoot applies it to every scene root that enters the tree,
## before the screen's own script runs, so a line the script sets still wins.

## The scenes whose texts are the game's.
const SCENES := "res://scenes/"
## The properties a scene's text stands in.
const PROPS: Array[String] = ["text", "tooltip_text", "placeholder_text", "title"]


## The key of a scene text: `scene` is the .tscn's path, `node` the node's path
## from the scene's root ("." for the root), `prop` one of PROPS.
static func key_of(scene: String, node: String, prop: String) -> String:
	return "ui.scene.%s.%s.%s" % [__part(scene.trim_prefix(SCENES).trim_suffix(".tscn")),
		"root" if node == "." else __part(node), prop]


## Sets the texts of the scene `root` instances from the table, where the table
## has their line; a text without one keeps the scene's.
static func apply(root: Node) -> void:
	var scene := root.scene_file_path
	if not scene.begins_with(SCENES):
		return
	__apply_to(root, root, scene)


static func __apply_to(root: Node, node: Node, scene: String) -> void:
	if node == root or node.owner == root:
		var path := "." if node == root else String(root.get_path_to(node))
		for prop: String in PROPS:
			if prop in node:
				var key := key_of(scene, path, prop)
				var said := String(TranslationServer.translate(key))
				if said != key:
					node.set(prop, said)
	for child: Node in node.get_children():
		__apply_to(root, child, scene)


static func __part(path: String) -> String:
	var out := ""
	for c: String in path.to_lower().replace("/", "."):
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "." or c == "_" else "_"
	return out

extends GutTest
## The army is read through ArmySystem.roster / regiment only: the pack's
## regiments table is the split's input, never the live army.

const SourceCode := preload("res://tests/source_code.gd")

const ALLOWED := ["res://scripts/kernel/army_split.gd", "res://scripts/kernel/data_repository.gd",
	"res://scripts/kernel/map_pack_loader.gd"]
const NEEDLES := ["opening_regiments", "repo.regiments", "data.regiments"]


func _scan(dir: String, out: Array) -> void:
	for f: String in DirAccess.get_files_at(dir):
		var path := dir.path_join(f)
		if f.ends_with(".gd") and not path in ALLOWED:
			var text := SourceCode.of(path)
			for n: String in NEEDLES:
				if text.contains(n):
					out.append("%s reads %s" % [path, n])
	for d: String in DirAccess.get_directories_at(dir):
		_scan(dir.path_join(d), out)


func test_no_reader_of_the_pack_regiments() -> void:
	var out: Array = []
	_scan("res://scripts", out)
	_scan("res://tools", out)
	assert_eq(out, [], "\n".join(out))

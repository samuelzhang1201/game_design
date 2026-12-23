"""Unit tests for the build's fingerprints (bake_inputs.py).

  python3 -m pytest tools/map3d/test_bake_inputs.py
"""
import bake_inputs


def test_a_comment_or_a_docstring_changes_nothing_and_code_does():
    a = 'def f(x):\n    """One."""\n    return x  # why\n'
    b = '# about\ndef f(x):\n    """Two,\n    longer."""\n\n    return x\n'
    assert bake_inputs.python_code(a) == bake_inputs.python_code(b)
    assert bake_inputs.python_code(a) != bake_inputs.python_code(a.replace("return x", "return x + 1"))


def test_a_hash_inside_a_string_is_code():
    assert bake_inputs.python_code('c = "#fff"\n') != bake_inputs.python_code('c = "#000"\n')


def test_a_tables_note_changes_nothing_and_its_value_does(tmp_path):
    p = tmp_path / "t.csv"

    def of(text, keep=""):
        p.write_text(text)
        return bake_inputs.fingerprint(str(p), keep)
    a = of("key,value,notes\nhouse_x,1,why\nrelief_y,2,why\n")
    assert of("key,value,notes\nhouse_x,1,because\nrelief_y,2,why\n") == a
    assert of("key,value,notes\nhouse_x,3,why\nrelief_y,2,why\n") != a
    only = of("key,value,notes\nhouse_x,1,why\nrelief_y,2,why\n", "^relief_")
    assert of("key,value,notes\nhouse_x,3,why\nrelief_y,2,why\n", "^relief_") == only


def test_stale_names_what_changed():
    assert bake_inputs.stale({"a": "1", "b": "2"}, {"a": "1", "b": "3", "c": "4"}) == ["b", "c"]
    assert bake_inputs.stale({"a": "1"}, {"a": "1"}) == []


def test_every_stage_names_files_that_exist():
    for stage in bake_inputs.STAGES:
        missing = [k for k, v in bake_inputs.inputs_of(stage, bake_inputs.default_pack()).items() if v == "missing"]
        assert missing == [], "%s reads %s" % (stage, missing)


def test_a_bake_reads_its_scripts_tables_and_the_files_of_its_balance_rows():
    got = bake_inputs.paths_read()
    assert {"tools/map3d/bake_houses.py", "data/screens/map3d/map3d_bake.csv", "data/screens/map3d/balance.csv",
            "data/army/balance.csv"} <= got
    assert not any("{" in p or " " in p for p in got), "plain paths"
    assert "data/council/balance.csv" not in got, "no row of it goes into a bake"

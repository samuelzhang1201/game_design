"""Offline tests for the Tripo job table: names, batch folders, matching and inbox paths."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tripo_jobs as tj


def row(category, obj, images="", recipe="building", status="picked", glb=""):
    return {"category": category, "object": obj, "images": images,
            "recipe": recipe, "status": status, "glb": glb}


class TripoJobsTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def image(self, rel):
        path = self.tmp / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"png")
        return rel

    def test_model_name_round_trips(self):
        r = {"category": "units/no-rigging", "object": "courier"}
        self.assertEqual(tj.model_name(r), "units+no-rigging__courier")
        self.assertEqual(tj.parse_name("units+no-rigging__courier"), ("units/no-rigging", "courier"))

    def test_blender_suffix_is_ignored(self):
        self.assertEqual(tj.parse_name("buildings__cottage_a.001"), ("buildings", "cottage_a"))

    def test_names_of_another_form_do_not_parse(self):
        for name in ("building #12", "RootNode", "a__b__c", "__x", "x__", "a b__c"):
            self.assertIsNone(tj.parse_name(name), name)

    def test_unknown_names_are_unmatched(self):
        rows = [row("buildings", "cottage_a", status="batched")]
        matched, unmatched = tj.match(["building #12", "buildings__cottage_a", "buildings__barn"], rows)
        self.assertEqual(list(matched), ["buildings__cottage_a"])
        self.assertIs(matched["buildings__cottage_a"], rows[0])
        self.assertEqual(unmatched, ["building #12", "buildings__barn"])

    def test_only_batched_rows_match(self):
        rows = [row("buildings", "cottage_a", status="received")]
        self.assertEqual(tj.match(["buildings__cottage_a"], rows), ({}, ["buildings__cottage_a"]))

    def test_prepare_copies_and_marks(self):
        a = self.image("comfy-out/buildings/cottage_a/ref.png")
        views = ";".join(self.image(f"comfy-out/buildings/barn/{v}.png") for v in ("f", "l", "b"))
        rows = [row("buildings", "cottage_a", a), row("buildings", "barn", views),
                row("units", "courier", a, recipe="figure"),
                row("buildings", "mill", a, status="batched")]
        folder = tj.prepare("building", rows, "2026-12-14", repo=self.tmp, batches=self.tmp / "b")
        self.assertEqual(folder, self.tmp / "b" / "building_2026-12-14")
        self.assertEqual(sorted(p.name for p in folder.iterdir()),
                         ["buildings__barn__back.png", "buildings__barn__front.png",
                          "buildings__barn__left.png", "buildings__cottage_a.png"])
        self.assertEqual([r["status"] for r in rows], ["batched", "batched", "picked", "batched"])

    def test_prepare_refuses_missing_image(self):
        a = self.image("comfy-out/buildings/cottage_a/ref.png")
        rows = [row("buildings", "cottage_a", a), row("buildings", "barn", "comfy-out/none.png")]
        with self.assertRaises(ValueError):
            tj.prepare("building", rows, "2026-12-14", repo=self.tmp, batches=self.tmp / "b")
        self.assertFalse((self.tmp / "b").exists())
        self.assertEqual([r["status"] for r in rows], ["picked", "picked"])

    def test_prepare_refuses_duplicate_names(self):
        a = self.image("comfy-out/buildings/cottage_a/ref.png")
        rows = [row("buildings", "cottage_a", a), row("buildings", "cottage_a", a)]
        with self.assertRaises(ValueError):
            tj.prepare("building", rows, "2026-12-14", repo=self.tmp, batches=self.tmp / "b")
        self.assertFalse((self.tmp / "b").exists())
        self.assertEqual([r["status"] for r in rows], ["picked", "picked"])

    def test_prepare_refuses_names_intake_cannot_match(self):
        a = self.image("comfy-out/buildings/cottage_a/ref.png")
        for obj in ("cottage a", "cottage__a"):
            rows = [row("buildings", "cottage_a", a), row("buildings", obj, a)]
            with self.assertRaises(ValueError):
                tj.prepare("building", rows, "2026-12-14", repo=self.tmp, batches=self.tmp / "b")
            self.assertFalse((self.tmp / "b").exists())
            self.assertEqual([r["status"] for r in rows], ["picked", "picked"])

    def test_prepare_refuses_a_name_already_batched(self):
        a = self.image("comfy-out/buildings/cottage_a/ref.png")
        rows = [row("buildings", "cottage_a", a, recipe="figure", status="batched"), row("buildings", "cottage_a", a)]
        with self.assertRaises(ValueError):
            tj.prepare("building", rows, "2026-12-14", repo=self.tmp, batches=self.tmp / "b")
        self.assertEqual(rows[1]["status"], "picked")

    def test_prepare_refuses_an_empty_recipe(self):
        with self.assertRaises(ValueError):
            tj.prepare("building", [row("units", "courier", recipe="figure")], "2026-12-14",
                       repo=self.tmp, batches=self.tmp / "b")

    def test_next_glb_path_never_overwrites(self):
        d = self.tmp / "buildings" / "cottage_a"
        self.assertEqual(tj.next_glb_path("buildings", "cottage_a", inbox=self.tmp),
                         d / "cottage_a_tripo.glb")
        d.mkdir(parents=True)
        (d / "cottage_a_tripo.glb").touch()
        self.assertEqual(tj.next_glb_path("buildings", "cottage_a", inbox=self.tmp).name, "cottage_a_tripo_v2.glb")
        (d / "cottage_a_tripo_v2.glb").touch()
        self.assertEqual(tj.next_glb_path("buildings", "cottage_a", inbox=self.tmp).name, "cottage_a_tripo_v3.glb")

    def test_download_wins_over_bridge(self):
        (self.tmp / "buildings__cottage_a.glb").touch()
        self.assertEqual(tj.download_for("buildings__cottage_a", downloads=self.tmp),
                         self.tmp / "buildings__cottage_a.glb")
        self.assertIsNone(tj.download_for("buildings__barn", downloads=self.tmp))

    def test_receive_marks_the_row(self):
        r = row("buildings", "cottage_a", status="batched")
        tj.receive(r, self.tmp / "inbox" / "cottage_a_tripo.glb", repo=self.tmp)
        self.assertEqual((r["status"], r["glb"]), ("received", "inbox/cottage_a_tripo.glb"))

    def test_table_round_trips(self):
        table = self.tmp / "jobs.csv"
        rows = [row("buildings", "cottage_a", "a.png;b.png"), row("units/no-rigging", "courier", status="batched")]
        tj.save(rows, table)
        self.assertEqual(table.read_text().splitlines()[0], ",".join(tj.COLUMNS))
        self.assertEqual(tj.load(table), rows)

    def test_real_table_parses(self):
        for r in tj.load(tj.TABLE):
            self.assertIn(r["status"], ("picked", "batched", "received"))


if __name__ == "__main__":
    unittest.main()

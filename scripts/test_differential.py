import copy
import json
import unittest
from unittest.mock import patch

import differential as diff


class DifferentialTests(unittest.TestCase):
    def setUp(self):
        data = json.loads((diff.FIXTURES / "kicad-9.0.7.json").read_bytes())
        self.reference = data["broken-drc"]["report"]
        self.groups = data["broken-drc"]["copper_groups"]
        self.actual = copy.deepcopy(self.reference)
        self.actual["violations"][0]["description"] = "Track has unconnected end (SIG)"
        self.actual["unconnected_items"][0]["description"] = "Missing connection on SIG"

    def compare(self, **kwargs):
        return diff.compare("broken-drc", self.reference, self.actual, **kwargs)

    def test_missing_and_extra_do_not_cancel(self):
        self.actual["violations"].clear()
        self.actual["unconnected_items"] *= 2
        case = self.compare()
        self.assertFalse(diff.passed(case))
        self.assertEqual([i["code"] for i in case["missing"]], ["track_dangling"])
        self.assertEqual([i["net"] for i in case["extra"]], ["SIG"])

    def test_identity(self):
        for key, value in (("severity", "error"), ("excluded", True), ("type", "wrong"),
                           ("items", [{"uuid": "wrong"}]), ("description", "Track has unconnected end (OTHER)")):
            with self.subTest(key=key), patch.dict(self.actual["violations"][0], {key: value}):
                case = self.compare()
                self.assertEqual((len(case["missing"]), len(case["extra"])), (1, 1))

    def test_per_net_and_required_pairs(self):
        item = self.actual["unconnected_items"][0]
        pair = tuple(sorted(i["uuid"] for i in item["items"]))
        item["items"].reverse()
        self.assertTrue(diff.passed(self.compare(required_pairs=[pair])))
        item["items"][0]["uuid"] = "other"
        self.assertTrue(diff.passed(self.compare()))
        self.assertFalse(diff.passed(self.compare(required_pairs=[pair])))
        item["description"] = "Missing connection on OTHER"
        self.assertFalse(diff.passed(self.compare()))

    def test_equivalent_open_representatives_must_span_both_groups(self):
        endpoints = self.actual["unconnected_items"][0]["items"]
        endpoints[0]["uuid"] = self.groups[0][0]
        endpoints[1]["uuid"] = self.groups[1][2]
        self.assertTrue(diff.passed(self.compare(copper_groups=self.groups)))
        for wrong in (self.groups[0][3], "unknown"):
            endpoints[1]["uuid"] = wrong
            self.assertFalse(diff.passed(self.compare(copper_groups=self.groups)))

    def test_reject_incomplete_and_wrong_version(self):
        with self.assertRaises(KeyError):
            del self.actual["unconnected_items"]
            self.compare()
        self.reference["kicad_version"] = "9.0.6"
        with self.assertRaises(ValueError):
            self.compare()

    def test_zero_exit_and_clean_candidate_cannot_hide_a_broken_fixture(self):
        self.actual["unconnected_items"] = []
        self.actual["violations"] = []
        case = self.compare()
        self.assertEqual(case["reference"]["outcome"], "findings")
        self.assertEqual(case["candidate"]["outcome"], "clean")
        self.assertFalse(diff.passed(case))

    def test_no_performance_if_one_middle_pair_differs(self):
        def simulate(tool, design, output, *, official, samples):
            samples.append(5)
            name = design.stem + ("-drc" if design.suffix == ".kicad_pcb" else "-erc")
            if not official and name == "broken-drc":
                report = copy.deepcopy(self.actual)
                if len(samples) == 2:
                    report["violations"] *= 2
                return report
            return json.loads(reference.read_bytes())[name]["report"]

        reference = diff.FIXTURES / "kicad-9.0.7.json"
        with patch.object(diff, "identity", return_value={"sha256": diff.sha256(reference)}), \
                patch.object(diff, "run", side_effect=simulate):
            result = diff.portable(reference, reference, "tested")
        self.assertNotIn("performance", result)
        self.assertEqual(len(result["cases"]), 24)
        self.assertEqual([case["round"] for case in result["cases"] if not diff.passed(case)], [2])

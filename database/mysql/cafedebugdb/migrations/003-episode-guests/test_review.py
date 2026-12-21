import unittest
import json
from pathlib import Path

from review import reconcile
from stage import stage


class CreditReviewTests(unittest.TestCase):
    def test_block_unexplained_structured_credit_but_defer_descriptions(self):
        inventory = [
            {"id": 10, "name": "", "photo": "https://example.org/a", "description": ""},
            {"id": 11, "name": None, "photo": None, "description": "Panel discussion"},
        ]
        decisions = {"profiles": {}, "episodes": {}}
        report = reconcile(inventory, decisions)
        self.assertEqual(report["blocked"], [10])
        self.assertEqual(report["deferred"], [11])
        self.assertEqual(report["inventory"], inventory)

        decisions["episodes"]["10"] = {
            "source": inventory[0], "exclude": "Editor verified this is a placeholder", "reviewer": "Test editor"
        }
        self.assertEqual(reconcile(inventory, decisions)["blocked"], [])

    def test_panel_namesakes_and_conflicting_photos_require_explicit_decisions(self):
        decisions = json.loads(Path(__file__).with_name("synthetic.json").read_text())
        inventory = [r["source"].copy() for r in decisions["episodes"].values()]
        report = reconcile(inventory, decisions)
        self.assertEqual(report["blocked"], [])
        self.assertEqual(report["credits"]["14"], ["ana", "bob", "chi"])
        self.assertEqual(report["credits"]["17"], ["ana2"])
        self.assertIsNone(report["profiles"]["ana"]["photo"])
        self.assertEqual(report["photoCandidates"]["ana"], ["https://example.org/a1", "https://example.org/a2"])
        inventory[0]["description"] = "Changed"
        decisions["episodes"]["18"]["guests"] = ["bob", "bob"]
        self.assertEqual(reconcile(inventory, decisions)["blocked"], [14, 18])

    def test_reject_unreviewed_profiles_and_unresolved_sources_before_staging(self):
        decisions = json.loads(Path(__file__).with_name("synthetic.json").read_text())
        inventory = [r["source"].copy() for r in decisions["episodes"].values()]
        decisions["profiles"]["unreviewed"] = {"name": "Missing approval", "photo": None}
        with self.assertRaises(ValueError):
            stage(reconcile(inventory, decisions))
        del decisions["profiles"]["unreviewed"]
        del decisions["episodes"]["15"]
        with self.assertRaises(ValueError):
            stage(reconcile(inventory, decisions))

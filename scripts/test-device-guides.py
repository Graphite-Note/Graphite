#!/usr/bin/env python3
"""Tests of the device passages in scripts/build-device-guides.py. Run: python3 scripts/test-device-guides.py"""
import importlib.util
import os
import unittest

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
specification = importlib.util.spec_from_file_location("guides", os.path.join(SCRIPTS, "build-device-guides.py"))
guides = importlib.util.module_from_spec(specification)
specification.loader.exec_module(guides)


class DevicePassageTests(unittest.TestCase):
    def test_passages_that_follow_each_other_are_all_kept(self):
        """Only the first was kept, so the steps of *Slides in your notes* stopped at "While reading," (2026-12-24)."""
        text = "⟦ipad mac duo: While reading, ⟧⟦ipad duo: hold the heading.⟧⟦mac: drag the heading.⟧⟦ipad mac duo:  Let go.⟧ Next"
        self.assertEqual(guides.choose_spans(text, "ipad"), "While reading, hold the heading. Let go. Next")
        self.assertEqual(guides.choose_spans(text, "mac"), "While reading, drag the heading. Let go. Next")
        self.assertEqual(guides.choose_spans(text, "duo"), "While reading, hold the heading. Let go. Next")
        self.assertEqual(guides.choose_spans(text, "iphone"), " Next")

    def test_iphone_duo_takes_its_own_words_before_the_iphones_and_the_ipads(self):
        self.assertEqual(guides.choose_spans("⟦iphone: a⟧⟦ipad: b⟧⟦duo: c⟧", "duo"), "c")
        self.assertEqual(guides.choose_spans("⟦iphone: a⟧⟦ipad: b⟧", "duo"), "a")
        self.assertEqual(guides.choose_spans("⟦ipad: b⟧⟦mac: d⟧", "duo"), "b")

    def test_an_empty_passage_leaves_the_ipads_words_out_of_iphone_duos_guide(self):
        self.assertEqual(guides.choose_spans("One\n⟦ipad mac: Two⟧⟦duo:⟧\nThree", "duo"), "One\nThree")
        self.assertEqual(guides.choose_spans("One\n⟦ipad mac: Two⟧⟦duo:⟧\nThree", "ipad"), "One\nTwo\nThree")


if __name__ == "__main__":
    unittest.main()

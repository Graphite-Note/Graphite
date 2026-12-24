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

    def test_a_clip_stands_apart_from_the_words_under_it_and_an_upright_one_is_narrow(self):
        """Markdown takes a line right under a frame as part of its HTML."""
        videos = {"address": "https://example.org", "clips": {"first": {"title": "First", "devices": {
            "iphone": {"width": 720, "height": 1688}, "ipad": {"width": 1280, "height": 978}}}}}
        upright = guides.show_videos("⟦video: first⟧\nWords", "iphone", videos)
        self.assertTrue(upright.endswith("</iframe>\n\nWords"))
        self.assertIn('width="240"', upright)
        self.assertIn("aspect-ratio: 720 / 1688", upright)
        wide = guides.show_videos("⟦video: first⟧\n\nWords", "ipad", videos)
        self.assertTrue(wide.endswith("</iframe>\n\nWords"))
        self.assertIn('width="1280"', wide)
        self.assertEqual(guides.show_videos("⟦video: first⟧\nWords", "mac", videos), "Words")


if __name__ == "__main__":
    unittest.main()

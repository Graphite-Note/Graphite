#!/usr/bin/env python3
"""Tests of scripts/guide-videos.py on made-up recordings (coloured pictures drawn by ffmpeg, no sound) and a small made-up
repository with scenes and lessons. Run: python3 scripts/test-guide-videos.py
"""
import contextlib
import importlib.util
import io
import json
import os
import re
import subprocess
import tempfile
import unittest
from unittest import mock

# The tests make commits in a repository of their own. A GIT_DIR or GIT_INDEX_FILE set by the caller would send those commits to another repository.
for variable in [name for name in os.environ if name.startswith("GIT_")]:
    del os.environ[variable]

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
specification = importlib.util.spec_from_file_location("videos", os.path.join(SCRIPTS, "guide-videos.py"))
videos = importlib.util.module_from_spec(specification)
specification.loader.exec_module(videos)

LESSON = """# Lesson 2: Your first note

**You will learn** to make a note.

**Time:** about 5 minutes. **You need:** nothing.

## Make a note

> [!iphone]- iPhone
> Tap **New Note**.

> [!ipad]- iPad
> Tap **New**.
"""


def record(path, start_colour="white", box_x=40, seconds=4, delay=0.0, size="1210x834"):
    """A recording of a white screen on which a dark box appears, `delay` seconds later than in the scene as first played."""
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", f"color={start_colour}:size={size}:rate=60:duration={seconds + delay}",
                    "-vf", f"drawbox=x={box_x}:y=200:w=300:h=200:color=black:t=fill:enable='gte(t,{1.5 + delay})'", "-c:v", "libx264", "-pix_fmt", "yuv420p", path],
                   check=True)


class GuideVideosTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.root = os.path.join(self.folder.name, "repository")
        self.site = os.path.join(self.folder.name, "site")
        self.recording = os.path.join(self.folder.name, "recording.mov")
        self.write("Sources/List.swift", "// one\n")
        self.write("Guide/Built/iPad/Lesson 2.md", LESSON)
        self.write("Guide/Built/iPad/Other.md", "# Other\n\nNo video.\n")
        scene = {"topic": "your-first-note", "title": "Your first note", "notes": ["Lesson 2.md"], "sources": ["Sources/List.swift"],
                 "ipad": {"steps": [{"tap": {"label": "New"}}, {"hold": {"label": "Row"}, "seconds": 1}]}}
        self.write("Guide/Videos/your-first-note.json", json.dumps(scene))
        os.makedirs(self.site)
        original_scenes = videos.scenes
        videos.scenes = lambda root=self.root: original_scenes(root)
        self.addCleanup(setattr, videos, "scenes", original_scenes)

    def write(self, path, text):
        location = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(location), exist_ok=True)
        with open(location, "w", encoding="utf-8") as handle:
            handle.write(text)

    def make(self, commit="a" * 40):
        return videos.make_clip(self.site, "your-first-note", "ipad", self.recording, commit)

    def test_a_recording_becomes_a_silent_clip_with_its_poster_page_and_manifest(self):
        record(self.recording)
        self.assertEqual(self.make(), "new")
        clip = videos.read_manifest(self.site)[0]
        self.assertEqual((clip["width"], clip["height"], clip["commit"]), (1280, 882, "a" * 40))
        self.assertAlmostEqual(clip["seconds"], 4 - videos.DROPPED_START_SECONDS + videos.HELD_END_SECONDS, delta=0.1)
        self.assertEqual(videos.clip_problems(self.site), [])
        self.assertEqual(sorted(os.listdir(os.path.join(self.site, "your-first-note"))), ["ipad.html", "ipad.jpg", "ipad.mp4"])

    def test_an_ipad_recorded_as_its_panel_is_built_is_turned_the_way_the_file_says(self):
        upright = os.path.join(self.folder.name, "upright.mov")
        record(upright, size="834x1210")
        with self.assertRaises(SystemExit):
            videos.make_clip(self.site, "your-first-note", "ipad", upright, "one")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-display_rotation", "90", "-i", upright, "-c", "copy", self.recording], check=True)
        self.assertEqual(self.make("one"), "new")
        _, width, height, _, _, _ = videos.probe(videos.clip_file(self.site, "your-first-note", "ipad", "mp4"))
        self.assertEqual((width, height), (1280, 882))

    def test_only_a_clip_that_shows_something_else_is_replaced(self):
        record(self.recording)
        self.make()
        path = videos.clip_file(self.site, "your-first-note", "ipad", "mp4")
        with open(path, "rb") as handle:
            first = handle.read()
        # The same scene, played a second later on a busy machine.
        record(self.recording, delay=1.0)
        self.assertEqual(self.make("b" * 40), "kept")
        with open(path, "rb") as handle:
            self.assertEqual(handle.read(), first)
        self.assertEqual(videos.read_manifest(self.site)[0]["commit"], "b" * 40)
        # The box somewhere else: the app looks different.
        record(self.recording, box_x=240)
        self.assertEqual(self.make("c" * 40), "changed")
        with open(path, "rb") as handle:
            self.assertNotEqual(handle.read(), first)

    def test_a_movement_caught_differently_is_no_change_and_a_picture_that_stays_is(self):
        note, sheet = bytes([250] * 1000), bytes([90] * 1000)
        sliding = [bytes([step] * 1000) for step in (200, 150)]
        published = [note] * 40 + [sheet] * 40
        self.assertTrue(videos.are_only_movements(videos.unmatched_pictures([note] * 40 + sliding + [sheet] * 40, published)))
        self.assertFalse(videos.are_only_movements(videos.unmatched_pictures([note] * 40 + [sliding[1]] * 8 + [sheet] * 40, published)))

    def test_a_clips_page_has_controls_and_a_poster_and_no_script_or_other_site(self):
        page = videos.page({"topic": "your-first-note", "device": "iphone", "title": "Bold & \"big\"", "seconds": 21.4, "width": 720, "height": 1566})
        # Graphite's frames load no video before a tap, and with "none" WebKit then never fetches it.
        self.assertIn("<video controls muted playsinline preload=\"metadata\"", page)
        # And there it leaves a `poster` over the video that plays.
        self.assertNotIn("poster=", page)
        self.assertIn('background: url("iphone.jpg")', page)
        self.assertIn('src="iphone.mp4"', page)
        self.assertNotIn("<script", page)
        self.assertNotIn("autoplay", page)
        self.assertIsNone(re.search(r"https?://|//", page), "Nothing from another site.")
        self.assertIn("default-src 'none'", page)
        self.assertIn("Bold &amp; &quot;big&quot;, on iPhone", page)

    def test_the_check_finds_addresses_without_a_clip_and_wrong_scenes(self):
        record(self.recording)
        self.make()
        self.assertEqual(videos.address_problems(self.site, self.root), [])
        good, bad = "your-first-note/ipad.html", "your-first-note/mac.html"
        self.write("Guide/Built/iPad/Other.md", "\n".join(f'<iframe src="{videos.PUBLISHED_ADDRESS}{page}"></iframe>\n' for page in (good, bad)))
        problems = videos.address_problems(self.site, self.root)
        self.assertEqual(len(problems), 1)
        self.assertIn(bad, problems[0])
        self.assertEqual(videos.scene_problems(self.root), [])
        self.write("Guide/Videos/wrong.json", json.dumps({"topic": "wrong", "title": "Wrong", "notes": ["Gone.md"], "sources": ["Sources/Gone.swift"],
                                                          "iphone": {"steps": [{"tapp": {"label": "New"}}]}}))
        self.assertEqual(len(videos.scene_problems(self.root)), 3)

    def test_a_clip_with_sound_too_long_or_not_ready_to_stream_is_refused(self):
        record(self.recording)
        self.make()
        path = videos.clip_file(self.site, "your-first-note", "ipad", "mp4")
        # A silent sound track is a sound track.
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "color=white:size=640x400:rate=30:duration=61", "-f", "lavfi", "-i",
                        "anullsrc=duration=61", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", path], check=True)
        problems = " ".join(videos.clip_problems(self.site))
        for text in ("it has a sound track", "61 seconds", "640 pixels wide", "it does not start before it is loaded", "another size or length"):
            self.assertIn(text, problems)

    def test_clips_older_than_what_they_show_are_listed(self):
        def git(*arguments):
            identity = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false"]
            return subprocess.run(["git", "-C", self.root] + identity + list(arguments), check=True, capture_output=True, text=True).stdout.strip()
        git("init", "-q")
        git("add", ".")
        git("commit", "-qm", "First")
        videos.write_manifest(self.site, [{"topic": "your-first-note", "device": "ipad", "commit": git("rev-parse", "HEAD")}])
        self.write("Guide/Built/iPad/Other.md", "# Something no scene shows\n")
        git("commit", "-qam", "Another note")
        self.assertEqual(videos.stale_clips(videos.read_manifest(self.site), self.root), [])
        self.write("Sources/List.swift", "// two\n")
        git("commit", "-qam", "The list")
        self.assertEqual([changed for _, changed in videos.stale_clips(videos.read_manifest(self.site), self.root)], [["Sources/List.swift"]])
        # Run from a Git hook, or by a session that works with an index of its own.
        os.environ["GIT_DIR"] = os.path.join(self.folder.name, "another repository")
        self.addCleanup(os.environ.pop, "GIT_DIR", None)
        self.assertEqual([changed for _, changed in videos.stale_clips(videos.read_manifest(self.site), self.root)], [["Sources/List.swift"]])

    def test_pinning_the_guide_names_the_published_clips_to_record_again(self):
        clips = [{"topic": "your-first-note", "device": "ipad", "commit": "a" * 40}]
        printed = io.StringIO()
        with mock.patch.object(videos, "published_manifest", return_value=clips), contextlib.redirect_stdout(printed):
            videos.print_clips_to_record_again()
        self.assertIn("your-first-note/ipad: the commit aaaaaaaa is not in this repository", printed.getvalue())
        self.assertIn("1 of 1 clips are older than what they show", printed.getvalue())

        without_connection = io.StringIO()
        with mock.patch.object(videos, "published_manifest", side_effect=OSError("no connection")), contextlib.redirect_stdout(without_connection):
            videos.print_clips_to_record_again()
        self.assertIn("were not checked (no connection)", without_connection.getvalue(), "The packs are pinned without a connection too.")

    def dark_share(self, second):
        """How much of the picture above the words is black at a second of the clip."""
        data = videos.run(["ffmpeg", "-loglevel", "error", "-ss", str(second), "-i", videos.clip_file(self.site, "your-first-note", "ipad", "mp4"),
                           "-frames:v", "1", "-vf", "crop=1280:882:0:0,format=gray", "-f", "rawvideo", "-"])
        return sum(value < 30 for value in data) / len(data)

    def test_the_words_stand_under_the_picture_and_a_tap_brings_it_closer(self):
        record(self.recording, box_x=40)
        scene = videos.scenes()["your-first-note"]
        scene["ipad"]["steps"] = [{"wait": 1, "say": "Let's make a note"}, {"tap": {"label": "New"}, "say": "Tap New"}, {"wait": 1}]
        self.write("Guide/Videos/your-first-note.json", json.dumps(scene))
        times = os.path.join(self.folder.name, "times.json")
        with open(times, "w", encoding="utf-8") as handle:
            json.dump({"width": 1210, "height": 834, "steps": [{"step": 0, "seconds": 0}, {"step": 1, "seconds": 1}, {"step": 2, "seconds": 3}],
                       "touches": [{"step": 1, "seconds": 1.9, "x": 190, "y": 300}]}, handle)
        self.assertEqual(videos.make_clip(self.site, "your-first-note", "ipad", self.recording, "a" * 40, times=times), "new")
        clip = videos.read_manifest(self.site)[0]
        self.assertEqual((clip["width"], clip["height"]), (1280, 978), "The picture as it was, and a bar for the words.")
        self.assertEqual(videos.clip_problems(self.site), [])

        # Half as close again: the box takes 1.5 × 1.5 times the room.
        self.assertAlmostEqual(self.dark_share(1.9) / self.dark_share(5), 2.25, delta=0.2)
        words = [videos.run(["ffmpeg", "-loglevel", "error", "-ss", str(second), "-i", videos.clip_file(self.site, "your-first-note", "ipad", "mp4"),
                             "-frames:v", "1", "-vf", "crop=1280:96:0:882,format=gray", "-f", "rawvideo", "-"]) for second in (0.2, 0.5, 2.5)]
        self.assertTrue(videos.shows_the_same(words[0], words[1]), "The same words stay.")
        self.assertFalse(videos.shows_the_same(words[1], words[2]), "The next step has words of its own.")

    def test_a_clip_that_ends_on_a_tap_ends_with_the_whole_screen(self):
        # The simulator writes no more pictures once the screen stands still: this recording stops right after the finger lands.
        record(self.recording, box_x=40, seconds=2)
        scene = videos.scenes()["your-first-note"]
        scene["ipad"]["steps"] = [{"wait": 1, "say": "Let's make a note"}, {"tap": {"label": "New"}, "say": "Tap New"}, {"wait": 1}]
        self.write("Guide/Videos/your-first-note.json", json.dumps(scene))
        times = os.path.join(self.folder.name, "times.json")
        with open(times, "w", encoding="utf-8") as handle:
            json.dump({"width": 1210, "height": 834, "steps": [{"step": 0, "seconds": 0}, {"step": 1, "seconds": 0.9}, {"step": 2, "seconds": 2}],
                       "touches": [{"step": 1, "seconds": 1.8, "x": 190, "y": 300}]}, handle)
        videos.make_clip(self.site, "your-first-note", "ipad", self.recording, "a" * 40, times=times)
        whole = 300 * 200 / (1210 * 834)
        self.assertAlmostEqual(self.dark_share(1.9) / whole, 2.25, delta=0.2)
        self.assertAlmostEqual(self.dark_share(videos.read_manifest(self.site)[0]["seconds"] - 0.3) / whole, 1, delta=0.05)

    def test_the_macs_pointer_is_drawn_where_the_recorder_noted_it(self):
        record(self.recording, box_x=40)
        scene = videos.scenes()["your-first-note"]
        scene["mac"] = {"steps": [{"wait": 1, "say": "Let's make a note"}, {"tap": {"label": "New Note"}}, {"wait": 1}]}
        self.write("Guide/Videos/your-first-note.json", json.dumps(scene))
        times = os.path.join(self.folder.name, "times.json")
        with open(times, "w", encoding="utf-8") as handle:
            json.dump({"width": 1210, "height": 834, "steps": [{"step": 0, "seconds": 0}, {"step": 1, "seconds": 1}, {"step": 2, "seconds": 3}],
                       "touches": [{"step": 1, "seconds": 2, "x": 900, "y": 600}],
                       # A rest is noted once: the pointer stays at the first place until the second's own time.
                       "pointer": [{"step": 0, "seconds": 0, "x": 1000, "y": 300}, {"step": 1, "seconds": 1.95, "x": 900, "y": 600}]}, handle)
        videos.make_clip(self.site, "your-first-note", "mac", self.recording, "a" * 40, times=times)
        self.assertEqual(videos.clip_problems(self.site), [])

        def darkest(second, x, y):
            across = 1280 / 1210
            data = videos.run(["ffmpeg", "-loglevel", "error", "-ss", str(second), "-i", videos.clip_file(self.site, "your-first-note", "mac", "mp4"),
                               "-frames:v", "1", "-vf", f"crop=30:30:{int(x * across)}:{int(y * across)},format=gray", "-f", "rawvideo", "-"])
            return min(data)
        # The clip leaves out the recording's first 0.35 seconds.
        self.assertLess(darkest(1.2, 1000, 300), 60)
        self.assertGreater(darkest(1.2, 900, 600), 150)
        self.assertLess(darkest(3, 900, 600), 60)
        self.assertGreater(darkest(3, 1000, 300), 150)

    def test_words_longer_than_a_line_are_refused(self):
        scene = videos.scenes()["your-first-note"]
        scene["ipad"]["steps"] = [{"tap": {"label": "New"}, "say": "word " * 13}, {"wait": 1, "say": ""}]
        self.write("Guide/Videos/your-first-note.json", json.dumps(scene))
        self.assertEqual(len(videos.scene_problems(self.root)), 2)

    def test_the_guides_list_names_each_clip_with_its_size(self):
        record(self.recording)
        self.make()
        listed = json.loads(videos.guide_list(self.site))
        self.assertEqual(listed, {"address": "https://graphite-note.github.io/GuideVideos",
                                  "clips": {"your-first-note": {"title": "Your first note", "devices": {"ipad": {"width": 1280, "height": 882}}}}})


if __name__ == "__main__":
    unittest.main()

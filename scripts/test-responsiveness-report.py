#!/usr/bin/env python3
"""Tests of scripts/responsiveness-report.py on made-up record files in the recorder's real format.

The fixture follows Sources/GraphiteApple/ResponsivenessLines.swift: a start line, minute lines, hang lines (one with
an ongoing first part), a mark, a half-written last line, and a conditions line. One hang's stack holds a real system
function of this Mac (its address and load address shifted, as in another run of the app), so naming goes through
`atos -p` as it does for a real record. Run: python3 scripts/test-responsiveness-report.py
"""
import ctypes
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = os.path.dirname(os.path.abspath(__file__))
specification = importlib.util.spec_from_file_location("report", os.path.join(SCRIPTS, "responsiveness-report.py"))
report = importlib.util.module_from_spec(specification)
specification.loader.exec_module(report)

GRAPHITE_UUID = "11111111-2222-3333-4444-555555555555"
SHIFT = 0x40000


class Dl_info(ctypes.Structure):
    _fields_ = [("dli_fname", ctypes.c_char_p), ("dli_fbase", ctypes.c_void_p),
                ("dli_sname", ctypes.c_char_p), ("dli_saddr", ctypes.c_void_p)]


def system_function_image():
    """The image and address of a real system function of this process, shifted to look like another run's."""
    library = ctypes.CDLL(None)
    function = ctypes.cast(library.getpid, ctypes.c_void_p).value
    information = Dl_info()
    library.dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(Dl_info)]
    library.dladdr(function, ctypes.byref(information))
    path = information.dli_fname.decode()
    base = information.dli_fbase
    uuid = report.mach_header_uuid(base)
    image = {"name": os.path.basename(path), "path": path, "loadAddress": hex(base + SHIFT), "uuid": uuid}
    return image, function + SHIFT, information.dli_sname.decode()


def hang(date, milliseconds, system_image, system_address, is_ongoing=False, document="pdf"):
    graphite_image = {"name": "Graphite", "path": "/Applications/Graphite.app/Contents/MacOS/Graphite",
                      "loadAddress": "0x100000000", "uuid": GRAPHITE_UUID}
    return {"type": "hang", "date": date, "milliseconds": milliseconds, "isOngoing": is_ongoing,
            "mode": "UITrackingRunLoopMode", "conditions": {"thermalState": "nominal", "lowPowerMode": False,
                                                            "activeProcessorCount": 8, "memoryFootprintMegabytes": 900, "loadAverageOneMinute": 2.5},
            "context": {"values": {"shownFile": document, "document": "Lecture.pdf"}, "recentEvents": ["12:00:01.000 scroll", "12:00:02.000 zoom"]},
            "sampleIntervalMilliseconds": 20, "sampleCount": 10, "runStates": {"running": 6, "waiting": 4},
            "mainThreadProcessorMilliseconds": int(milliseconds * 0.6),
            "stacks": [{"count": 6, "frames": [hex(system_address), "0x100001000", "0x100002000"]},
                       {"count": 4, "frames": ["0x100003000"]}],
            "otherThreads": [{"name": "worker", "runState": "running", "processorMilliseconds": 12, "isMainThread": False,
                              "frames": ["0x100001000"]}],
            "frameNames": {hex(system_address): "unnamed", "0x100001000": "0x100001000 Graphite + 0x1000 (renderPage)",
                           "0x100002000": "0x100002000 Graphite + 0x2000 (layoutPages)", "0x100003000": "0x100003000 Graphite + 0x3000 (idle)"},
            "images": [system_image, graphite_image]}


def write_fixture(folder):
    system_image, system_address, _ = system_function_image()
    responsiveness = os.path.join(folder, "Responsiveness")
    os.makedirs(responsiveness)
    today = "2099-01-02"
    start = {"type": "start", "date": f"{today}T08:00:00.000Z", "version": "1.2", "build": "20261215.1", "system": "Version 27.2",
             "device": "Mac15,3", "thresholds": {"countedMilliseconds": 50, "hangMilliseconds": 250, "sampleIntervalMilliseconds": 20},
             "conditions": {"thermalState": "nominal", "lowPowerMode": False, "activeProcessorCount": 8}, "images": []}
    minute = {"type": "minute", "date": f"{today}T08:01:00.000Z", "counts": {"50-100ms": 5, "100-250ms": 2, "250-500ms": 1, "over1s": 1},
              "modes": {"UITrackingRunLoopMode": 7, "kCFRunLoopDefaultMode": 2}, "documents": {"pdf": 8, "markdown": 1},
              "countedMilliseconds": 2400, "longestMilliseconds": 1300}
    lines = [start, minute,
             hang(f"{today}T08:01:10.000Z", 1300, system_image, system_address),
             hang(f"{today}T08:02:10.000Z", 400, system_image, system_address, document="markdown"),
             hang(f"{today}T08:03:00.000Z", 3000, system_image, system_address, is_ongoing=True),
             {"type": "mark", "date": f"{today}T08:04:00.000Z", "note": "marked", "recentPasses": [{"secondsBefore": 4.5, "milliseconds": 700, "mode": "default"}],
              "context": {"values": {"shownFile": "pdf"}, "recentEvents": []}, "conditions": {}},
             {"type": "conditions", "date": f"{today}T08:05:00.000Z", "conditions": {}}]
    with open(os.path.join(responsiveness, f"Responsiveness-{today}.jsonl"), "w") as file:
        for line in lines:
            file.write(json.dumps(line, sort_keys=True) + "\n")
        file.write('{"type": "hang", "date": "2099-01-02T08:06')  # cut short by a kill: spoils only itself
    with open(os.path.join(folder, "MainThreadStall-2099-01-02T08-00-00.json"), "w") as file:
        file.write("{}")
    return system_function_image()[2]


class ResponsivenessReportTests(unittest.TestCase):
    def run_report(self, extra=()):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        diagnostics = os.path.join(directory.name, "Diagnostics")
        os.makedirs(diagnostics)
        symbol = write_fixture(diagnostics)
        output = os.path.join(directory.name, "out")
        completed = subprocess.run([sys.executable, "-I", os.path.join(SCRIPTS, "responsiveness-report.py"), "--input", diagnostics,
                                    "--output", output, "--days", "100000", *extra], capture_output=True, text=True)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        with open(os.path.join(output, "report.md"), encoding="utf-8") as file:
            return file.read(), symbol

    def test_report_has_every_section(self):
        text, _ = self.run_report()
        for heading in ["### Freezes per day (UTC)", "### By kind of file shown", "### By run loop mode", "### The 15 longest freezes",
                        "### Where the frozen time went", "### Marks", "### Other diagnostic records"]:
            self.assertIn(heading, text)
        self.assertIn("| 2099-01-02 | 5 | 2 | 1 | 0 | 1 |", text)
        self.assertIn("**1300 ms**", text)
        self.assertIn("still going on after 3 s", text)
        self.assertIn("700 ms 4.5 s before", text)
        self.assertIn("MainThreadStall", text)

    def test_longest_first_and_per_document(self):
        text, _ = self.run_report()
        self.assertLess(text.index("**1300 ms**"), text.index("**400 ms**"))
        self.assertIn("| pdf | 8 |", text)

    def test_graphite_frames_keep_the_apps_names_without_a_dsym(self):
        text, _ = self.run_report()
        self.assertIn("★ renderPage [Graphite]", text.replace("0x100001000 Graphite + 0x1000 (renderPage)", "renderPage [Graphite]"))
        self.assertIn("Frames of these images keep the app's own names", text)

    def test_system_frame_is_named_with_the_shifted_address(self):
        text, symbol = self.run_report()
        self.assertIn(symbol.lstrip("_"), text, "the system function the stack holds is named, not left as an address")

    def test_function_totals_add_samples(self):
        text, _ = self.run_report()
        # Two completed hangs, each 6 samples of 20 ms for the first stack's frames.
        self.assertRegex(text, r"\s240 ms\s+renderPage \[Graphite\]")

    def test_ipad_dry_run_prints_the_command_and_touches_nothing(self):
        with tempfile.TemporaryDirectory() as directory:
            output = os.path.join(directory, "out")
            completed = subprocess.run([sys.executable, "-I", os.path.join(SCRIPTS, "responsiveness-report.py"), "--ipad", "UDID-1",
                                        "--dry-run", "--output", output], capture_output=True, text=True)
            self.assertEqual(completed.returncode, 0, completed.stderr)
            self.assertIn("devicectl device copy from --device UDID-1", completed.stdout)
            self.assertIn("--source Library/Diagnostics", completed.stdout)
            self.assertFalse(os.path.exists(output))


if __name__ == "__main__":
    unittest.main()

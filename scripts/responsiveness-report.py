#!/usr/bin/env python3
"""Collect the freeze recorder's files from the Mac and the iPad and write a report of where Graphite froze.

The recorder (Sources/GraphiteApple/ResponsivenessRecorder.swift, turned on per device with
graphite://responsiveness?record=on) writes JSON Lines in Library/Diagnostics/Responsiveness of the app's container,
one file a day; the line kinds are described in ResponsivenessLines.swift. This script:

  1. copies the whole Library/Diagnostics folder (the recorder's files and the other diagnostic records) from the
     Mac's container (--mac) and from an iPad over USB or the network (--ipad <UDID>, with `xcrun devicectl`, read-only),
     or reads folders copied before (--input <folder>);
  2. names the sampled frames: Graphite's own with the build's dSYM (found by UUID with Spotlight, in Xcode's archives
     or in --dsyms <folder>) or a build on disk with the same UUID; the Mac's system frames by loading the same library
     into this script's process (when its UUID matches: same macOS build) and asking `atos -p` about this process, as
     the system libraries exist only in the shared cache; an iPad's system frames with the symbols Xcode keeps in
     ~/Library/Developer/Xcode/iOS DeviceSupport. A frame that cannot be named keeps the name the app wrote (image +
     offset and the nearest exported symbol);
  3. writes <output>/report.md: freezes per day, per kind of file and per run loop mode, the longest freezes with their
     heaviest stacks, the functions the frozen time was spent in, the marks with what came before them, and the other
     diagnostic records (MainThreadStall, PDFStoppedTakingTouches, ...).

Usage:
  python3 scripts/responsiveness-report.py --mac --output <folder> [--days 7]
  python3 scripts/responsiveness-report.py --ipad 00008103-001E31220183A01E --output <folder>
  python3 scripts/responsiveness-report.py --ipad <UDID> --dry-run --output <folder>   (only prints the devicectl command)
  python3 scripts/responsiveness-report.py --input <copied Diagnostics folder> --output <folder> [--dsyms <folder>]
"""
import argparse
import collections
import ctypes
import datetime
import glob
import json
import os
import re
import shlex
import shutil
import subprocess
import sys

BUNDLE_IDENTIFIER = "com.graphite.study"
MAC_DIAGNOSTICS = os.path.expanduser(f"~/Library/Containers/{BUNDLE_IDENTIFIER}/Data/Library/Diagnostics")
DEVICE_SUPPORT = os.path.expanduser("~/Library/Developer/Xcode/iOS DeviceSupport")
XCODE_ARCHIVES = os.path.expanduser("~/Library/Developer/Xcode/Archives")
RANGES = ["50-100ms", "100-250ms", "250-500ms", "500-1000ms", "over1s"]
MODE_NAMES = {
    "kCFRunLoopDefaultMode": "default",
    "UITrackingRunLoopMode": "touch tracking (finger scrolling or dragging)",
    "NSEventTrackingRunLoopMode": "event tracking (mouse drag, menu, resize)",
    "NSModalPanelRunLoopMode": "modal panel",
}
LONGEST_FREEZE_COUNT = 15
FRAMES_SHOWN_PER_STACK = 14


# --- Collecting ---------------------------------------------------------------------------------------------------

def copy_from_mac(destination):
    if not os.path.isdir(MAC_DIAGNOSTICS):
        sys.exit(f"No diagnostics on this Mac at {MAC_DIAGNOSTICS}: has Graphite run since the recorder was turned on?")
    try:
        shutil.copytree(MAC_DIAGNOSTICS, destination, dirs_exist_ok=True)
    except PermissionError:
        sys.exit(f"The system refused to read {MAC_DIAGNOSTICS}: give the app that runs this script access to other apps' "
                 "data (System Settings > Privacy & Security > App Management or Full Disk Access), or copy the folder and use --input.")
    return destination


def ipad_copy_command(device_identifier, destination):
    return ["xcrun", "devicectl", "device", "copy", "from", "--device", device_identifier,
            "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE_IDENTIFIER,
            "--source", "Library/Diagnostics", "--destination", destination]


def copy_from_ipad(device_identifier, destination):
    os.makedirs(destination, exist_ok=True)
    command = ipad_copy_command(device_identifier, destination)
    completed = subprocess.run(command, capture_output=True, text=True)
    if completed.returncode != 0:
        sys.exit("Copying from the iPad failed (is it unlocked and connected?):\n" + completed.stderr)
    return destination


def read_lines(diagnostics_folder, earliest_day):
    lines = []
    for path in sorted(glob.glob(os.path.join(diagnostics_folder, "**", "Responsiveness-*.jsonl"), recursive=True)):
        day = os.path.basename(path)[len("Responsiveness-"):-len(".jsonl")]
        if day < earliest_day:
            continue
        with open(path, encoding="utf-8", errors="replace") as file:
            for text in file:
                text = text.strip()
                if not text:
                    continue
                try:
                    lines.append(json.loads(text))
                except json.JSONDecodeError:
                    pass  # A line cut short by a crash or a kill spoils only itself.
    return lines


def other_records(diagnostics_folder, earliest_day):
    records = []
    for path in sorted(glob.glob(os.path.join(diagnostics_folder, "*.json"))):
        name = os.path.basename(path)
        match = re.match(r"([A-Za-z]+)-(\d{4}-\d{2}-\d{2})", name)
        if match and match.group(2) >= earliest_day:
            records.append((match.group(2), match.group(1), name))
    return records


# --- Naming frames ------------------------------------------------------------------------------------------------

class FrameNamer:
    """Names addresses with atos, one call per image, and remembers which images it could not find symbols for."""

    def __init__(self, extra_dsym_folders, is_ipad):
        self.extra_dsym_folders = extra_dsym_folders
        self.is_ipad = is_ipad
        self.binary_by_uuid = {}
        self.names = {}
        self.images_without_symbols = set()

    def binary_for(self, image):
        uuid = image.get("uuid", "?").upper()
        if uuid in self.binary_by_uuid:
            return self.binary_by_uuid[uuid]
        binary = self._find_dsym_binary(uuid) or self._find_binary_on_disk(image, uuid)
        self.binary_by_uuid[uuid] = binary
        if binary is None:
            self.images_without_symbols.add(image.get("name", "?"))
        return binary

    def _find_dsym_binary(self, uuid):
        found = subprocess.run(["mdfind", f"com_apple_xcode_dsym_uuids == {uuid}"], capture_output=True, text=True).stdout.split("\n")
        candidates = [path for path in found if path.endswith(".dSYM")]
        for folder in self.extra_dsym_folders + [XCODE_ARCHIVES]:
            candidates += glob.glob(os.path.join(folder, "**", "*.dSYM"), recursive=True)
        for dsym in candidates:
            for binary in glob.glob(os.path.join(dsym, "Contents", "Resources", "DWARF", "*")):
                if uuid in image_uuids(binary):
                    return binary
        return None

    def _find_binary_on_disk(self, image, uuid):
        path = image.get("path", "")
        if not path.startswith("/"):
            return None
        candidates = []
        if self.is_ipad:
            for symbols in sorted(glob.glob(os.path.join(DEVICE_SUPPORT, "*", "Symbols")), reverse=True):
                candidates.append(symbols + path)
        else:
            candidates.append(path)
        for candidate in candidates:
            if os.path.exists(candidate) and uuid in image_uuids(candidate):
                return candidate
        return None

    def name_all(self, addresses_by_image):
        for image_key, (image, addresses) in addresses_by_image.items():
            if not self.is_ipad and self._name_in_this_process(image, addresses):
                continue
            binary = self.binary_for(image)
            if binary is None:
                continue
            ordered = sorted(addresses)
            command = ["atos", "-arch", "arm64", "-o", binary, "-l", image["loadAddress"]] + [hex(address) for address in ordered]
            completed = subprocess.run(command, capture_output=True, text=True)
            if completed.returncode != 0:
                self.images_without_symbols.add(image.get("name", "?"))
                continue
            for address, name in zip(ordered, completed.stdout.strip().split("\n")):
                name = name.strip()
                if name and not name.startswith("0x"):
                    self.names[address] = shorten(name)

    def _name_in_this_process(self, image, addresses):
        """A Mac system library: loaded here, its addresses moved to where it sits in this process, named by atos -p."""
        path = image.get("path", "")
        if not path.startswith(("/System/", "/usr/lib/")):
            return False
        current_load_address = loaded_image_address(path, image.get("uuid", "?").upper())
        if current_load_address is None:
            return False
        ordered = sorted(addresses)
        offset = current_load_address - int(image["loadAddress"], 16)
        command = ["atos", "-p", str(os.getpid())] + [hex(address + offset) for address in ordered]
        completed = subprocess.run(command, capture_output=True, text=True)
        if completed.returncode != 0:
            return False
        for address, name in zip(ordered, completed.stdout.strip().split("\n")):
            name = name.strip()
            if name and not name.startswith("0x"):
                self.names[address] = shorten(name)
        return True

    def name(self, address, fallback):
        return self.names.get(address) or shorten(fallback)


def loaded_image_address(path, uuid):
    """Loads a library into this process and returns its load address, if its UUID is the one recorded."""
    try:
        ctypes.CDLL(path)
    except OSError:
        return None
    dyld = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
    dyld._dyld_get_image_name.restype = ctypes.c_char_p
    dyld._dyld_get_image_header.restype = ctypes.c_void_p
    for index in range(dyld._dyld_image_count()):
        name = dyld._dyld_get_image_name(index)
        if name is None or name.decode() != path:
            continue
        header = dyld._dyld_get_image_header(index)
        return header if mach_header_uuid(header) == uuid else None
    return None


def mach_header_uuid(header):
    """The LC_UUID of a 64-bit Mach-O header in this process's memory, upper case with hyphens."""
    magic, _, _, _, command_count, commands_size = (int.from_bytes(ctypes.string_at(header + offset, 4), "little")
                                                    for offset in range(0, 24, 4))
    if magic != 0xFEEDFACF:
        return None
    commands = ctypes.string_at(header + 32, commands_size)
    position = 0
    for _ in range(command_count):
        command = int.from_bytes(commands[position:position + 4], "little")
        size = int.from_bytes(commands[position + 4:position + 8], "little")
        if command == 0x1B:
            raw = commands[position + 8:position + 24].hex().upper()
            return f"{raw[:8]}-{raw[8:12]}-{raw[12:16]}-{raw[16:20]}-{raw[20:]}"
        position += size
    return None


def image_uuids(binary):
    completed = subprocess.run(["dwarfdump", "--uuid", binary], capture_output=True, text=True)
    return completed.stdout.upper()


def shorten(name):
    """Drops atos' `(in Image)` part and Swift's long generic signatures past a point, keeping the file and line."""
    name = re.sub(r" \(in [^)]+\)", "", name)
    return name if len(name) <= 220 else name[:200] + "…" + name[-18:]


def image_for(address, images):
    best = None
    for image in images:
        load_address = int(image["loadAddress"], 16)
        if load_address <= address and (best is None or load_address > int(best["loadAddress"], 16)):
            best = image
    return best


# --- Reading the lines --------------------------------------------------------------------------------------------

def parse_date(text):
    return datetime.datetime.fromisoformat(text.replace("Z", "+00:00"))


def is_graphite_image(image):
    return "/Graphite.app/" in image.get("path", "") or image.get("name") == "Graphite"


def summarize(lines, namer):
    hangs = [line for line in lines if line.get("type") == "hang" and not line.get("isOngoing")]
    ongoing = [line for line in lines if line.get("type") == "hang" and line.get("isOngoing")]
    # Name every sampled address, grouped by image.
    addresses_by_image = {}
    for hang in hangs + ongoing:
        images = hang.get("images", [])
        stack_addresses = [int(frame, 16) for stack in hang.get("stacks", []) for frame in stack["frames"]]
        thread_addresses = [int(frame, 16) for thread in hang.get("otherThreads", []) for frame in thread["frames"]]
        for address in stack_addresses + thread_addresses:
            image = image_for(address, images)
            if image is None:
                continue
            key = image.get("uuid", image["name"]) + image["loadAddress"]
            addresses_by_image.setdefault(key, (image, set()))[1].add(address)
    namer.name_all(addresses_by_image)
    return hangs, ongoing


def frame_lines(frames, hang, namer, limit):
    """The stack's frames, newest first: Graphite's own marked with a star."""
    images = hang.get("images", [])
    names = hang.get("frameNames", {})
    shown = []
    for frame in frames[:limit]:
        address = int(frame, 16)
        image = image_for(address, images) or {}
        marker = "★ " if is_graphite_image(image) else "  "
        shown.append(f"{marker}{namer.name(address, names.get(frame, frame))}")
    if len(frames) > limit:
        shown.append(f"  … {len(frames) - limit} more frames")
    return shown


def function_name(frame_name):
    """A frame's function without its offset or line, so the samples of one function add up. A name the app wrote
    (`0x… Image + 0x… (nearest symbol)`) becomes `nearest symbol [Image]`."""
    written = re.match(r"^0x[0-9a-f]+ (\S+) \+ 0x[0-9a-f]+ \((.*)\)$", frame_name)
    if written:
        return f"{written.group(2)} [{written.group(1)}]"
    name = re.sub(r" \+ \d+$", "", frame_name)
    return re.sub(r" \([^()]*:\d+\)$", "", name)


def function_totals(hangs, namer, graphite_only):
    """Sampled time per function: a function counts once per sample in which it appears (inclusive)."""
    totals = collections.Counter()
    for hang in hangs:
        images = hang.get("images", [])
        interval = hang.get("sampleIntervalMilliseconds", 20)
        for stack in hang.get("stacks", []):
            seen = set()
            for frame in stack["frames"]:
                address = int(frame, 16)
                image = image_for(address, images) or {}
                if graphite_only and not is_graphite_image(image):
                    continue
                name = function_name(namer.name(address, hang.get("frameNames", {}).get(frame, frame)))
                if name not in seen:
                    seen.add(name)
                    totals[name] += stack["count"] * interval
    return totals


# --- Writing the report -------------------------------------------------------------------------------------------

def device_section(device_label, lines, records, namer):
    out = []
    starts = [line for line in lines if line.get("type") == "start"]
    latest = starts[-1] if starts else {}
    out.append(f"## {device_label}")
    out.append("")
    if latest:
        out.append(f"{latest.get('device', '?')}, {latest.get('system', '?')}, Graphite {latest.get('version', '?')} "
                   f"({latest.get('build', '?')}); recording started {len(starts)} time(s) in this period.")
        out.append("")
    hangs, ongoing = summarize(lines, namer)
    out += per_day_table(lines, hangs)
    out += breakdown("By kind of file shown", lines, "documents")
    out += breakdown("By run loop mode", lines, "modes", MODE_NAMES)
    out += longest_freezes(hangs, ongoing, namer)
    out += where_time_went(hangs, namer)
    out += marks_section(lines)
    out += records_section(records)
    if namer.images_without_symbols:
        out.append("Frames of these images keep the app's own names (no dSYM or system symbols found): "
                   + ", ".join(sorted(namer.images_without_symbols)) + ".")
        out.append("")
    return out


def per_day_table(lines, hangs):
    counts = collections.defaultdict(collections.Counter)
    for line in lines:
        if line.get("type") == "minute":
            for range_name, count in line.get("counts", {}).items():
                counts[line["date"][:10]][range_name] += count
    frozen = collections.Counter()
    for hang in hangs:
        frozen[hang["date"][:10]] += hang["milliseconds"]
    if not counts:
        return ["No pass of the main run loop took 50 ms or more in this period.", ""]
    out = ["### Freezes per day (UTC)", "",
           "| Day | 50–100 ms | 100–250 ms | 250–500 ms | 0.5–1 s | over 1 s | frozen in passes ≥ 250 ms |",
           "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for day in sorted(counts):
        cells = [str(counts[day].get(name, 0)) for name in RANGES]
        out.append(f"| {day} | " + " | ".join(cells) + f" | {frozen[day] / 1000:.1f} s |")
    out.append("")
    return out


def breakdown(title, lines, field, display_names=None):
    totals = collections.Counter()
    for line in lines:
        if line.get("type") == "minute":
            totals.update(line.get(field, {}))
    if not totals:
        return []
    out = [f"### {title}", "", "| | passes of 50 ms or more |", "| --- | ---: |"]
    for key, count in totals.most_common():
        out.append(f"| {(display_names or {}).get(key, key)} | {count} |")
    out.append("")
    return out


def longest_freezes(hangs, ongoing, namer):
    if not hangs and not ongoing:
        return []
    out = [f"### The {LONGEST_FREEZE_COUNT} longest freezes", ""]
    for hang in sorted(hangs, key=lambda line: -line["milliseconds"])[:LONGEST_FREEZE_COUNT]:
        out += describe_hang(hang, namer)
    if ongoing:
        out.append(f"{len(ongoing)} freeze(s) were still going on after 3 s when their first part was written; "
                   "a later line with the same start gives the whole length if the app came back.")
        out.append("")
    return out


def describe_hang(hang, namer):
    date = parse_date(hang["date"]).strftime("%Y-%m-%d %H:%M:%S.%f")[:-3]
    milliseconds = hang["milliseconds"]
    values = hang.get("context", {}).get("values", {})
    shown = values.get("shownFile", "?")
    document = f", {values['document']}" if "document" in values else ""
    mode = MODE_NAMES.get(hang.get("mode", ""), hang.get("mode", "?"))
    run_states = hang.get("runStates", {})
    processor = hang.get("mainThreadProcessorMilliseconds")
    worked = f", main thread working {min(100, round(100 * processor / milliseconds))} % of it" if processor is not None else ""
    conditions = hang.get("conditions", {})
    late = f", watch late {hang['watchLateSeconds']} s" if "watchLateSeconds" in hang else ""
    out = [f"**{milliseconds} ms** at {date} UTC: {shown}{document}, {mode}{worked}; samples {dict(run_states)}; "
           f"memory {conditions.get('memoryFootprintMegabytes', '?')} MB, thermal {conditions.get('thermalState', '?')}, "
           f"load {conditions.get('loadAverageOneMinute', '?')}{late}", ""]
    stacks = hang.get("stacks", [])
    if stacks:
        heaviest = stacks[0]
        out.append(f"Heaviest stack, {heaviest['count']} of {hang.get('sampleCount', '?')} samples (★ Graphite's own code):")
        out.append("```")
        out += frame_lines(heaviest["frames"], hang, namer, FRAMES_SHOWN_PER_STACK)
        out.append("```")
    waiting_threads = [thread for thread in hang.get("otherThreads", []) if thread.get("runState") == "running" and not thread.get("isMainThread")]
    if waiting_threads:
        out.append("Threads running while the main thread waited:")
        out.append("```")
        for thread in waiting_threads[:4]:
            out.append(f"[{thread.get('name') or 'unnamed'}]")
            out += frame_lines(thread["frames"], hang, namer, 8)
        out.append("```")
    recent = hang.get("context", {}).get("recentEvents", [])[-3:]
    if recent:
        out.append("Last events: " + "; ".join(event.split(" ", 1)[-1] for event in recent))
    out.append("")
    return out


def where_time_went(hangs, namer):
    if not any(hang.get("stacks") for hang in hangs):
        return []
    out = ["### Where the frozen time went (sampled milliseconds, a function counted once per sample)", "",
           "Graphite's own functions:", "```"]
    for name, milliseconds in function_totals(hangs, namer, graphite_only=True).most_common(20):
        out.append(f"{milliseconds:>7} ms  {name}")
    out += ["```", "", "All functions:", "```"]
    for name, milliseconds in function_totals(hangs, namer, graphite_only=False).most_common(25):
        out.append(f"{milliseconds:>7} ms  {name}")
    out += ["```", ""]
    return out


def marks_section(lines):
    marks = [line for line in lines if line.get("type") == "mark"]
    if not marks:
        return []
    out = ["### Marks", ""]
    for mark in marks:
        passes = ", ".join(f"{run_loop_pass['milliseconds']} ms {run_loop_pass['secondsBefore']} s before"
                           for run_loop_pass in mark.get("recentPasses", [])) or "no pass of 50 ms or more in the 30 s before"
        values = mark.get("context", {}).get("values", {})
        out.append(f"- {mark['date']} ({mark.get('note', '')}), {values.get('shownFile', '?')}: {passes}")
    out.append("")
    return out


def records_section(records):
    if not records:
        return []
    by_kind = collections.Counter(kind for _, kind, _ in records)
    out = ["### Other diagnostic records", "", ", ".join(f"{kind} {count}" for kind, count in by_kind.most_common()), ""]
    for day, kind, name in records:
        if kind not in ("MetricKit", "MainThreadStallEnded"):
            out.append(f"- {name}")
    out.append("")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mac", action="store_true", help="copy the records of Graphite on this Mac")
    parser.add_argument("--ipad", metavar="UDID", help="copy the records of Graphite on this iPad")
    parser.add_argument("--input", action="append", default=[], metavar="FOLDER", help="a Diagnostics folder copied before")
    parser.add_argument("--dsyms", action="append", default=[], metavar="FOLDER", help="another folder to search for dSYMs")
    parser.add_argument("--dry-run", action="store_true",
                        help="with --ipad: print the devicectl command and stop, touching neither the iPad nor the output")
    parser.add_argument("--output", required=True, metavar="FOLDER")
    parser.add_argument("--days", type=int, default=7, help="days back to include (default 7)")
    arguments = parser.parse_args()
    if arguments.dry_run:
        if not arguments.ipad:
            parser.error("--dry-run goes with --ipad")
        print(" ".join(shlex.quote(part) for part in ipad_copy_command(arguments.ipad, os.path.join(arguments.output, "copied", "ipad"))))
        return
    os.makedirs(arguments.output, exist_ok=True)
    sources = []
    if arguments.mac:
        sources.append(("Mac", copy_from_mac(os.path.join(arguments.output, "copied", "mac")), False))
    if arguments.ipad:
        sources.append(("iPad", copy_from_ipad(arguments.ipad, os.path.join(arguments.output, "copied", "ipad")), True))
    for folder in arguments.input:
        sources.append((os.path.basename(os.path.normpath(folder)), folder, False))
    if not sources:
        parser.error("give --mac, --ipad or --input")
    earliest_day = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=arguments.days)).strftime("%Y-%m-%d")
    report = [f"# Graphite freezes since {earliest_day}", "",
              "Recorded by the freeze recorder (passes of the main run loop of 50 ms or more; a freeze is a pass of "
              "250 ms or more, sampled every 20 ms). Times are UTC.", ""]
    for label, folder, is_ipad in sources:
        lines = read_lines(folder, earliest_day)
        is_ipad = is_ipad or any(line.get("device", "").startswith(("iPad", "iPhone")) for line in lines if line.get("type") == "start")
        namer = FrameNamer(arguments.dsyms, is_ipad)
        report += device_section(label, lines, other_records(folder, earliest_day), namer)
    path = os.path.join(arguments.output, "report.md")
    with open(path, "w", encoding="utf-8") as file:
        file.write("\n".join(report) + "\n")
    print(path)


if __name__ == "__main__":
    main()

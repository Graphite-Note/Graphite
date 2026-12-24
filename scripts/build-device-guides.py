#!/usr/bin/env python3
"""Builds the Graphite Guide vault of each device: iPhone, iPad, Mac and iPhone Duo.

A guide is for one device: the iPhone's has no page about Apple Pencil, the Mac's says "click". They are written once and
built from here, so a page that is the same everywhere is kept in one place (Docs/Guide-vault-todo.md, section 13):

- `Guide/Graphite Guide` holds the pages. In them, `⟦ipad: tap⟧⟦mac: click⟧` is text for the devices it names, `devices:
  [ipad, duo]` in a note's properties keeps the whole note to them, and the callouts `> [!iphone]-`, `> [!ipad]-` and
  `> [!mac]-` become plain steps in their own device's guide and are left out of the others.
- `Guide/Devices/<device>` holds the pages written for one device alone, which replace the shared page of the same path.
- `Guide/Built/<device>` is what this script writes, and what Graphite downloads. Never edit it by hand.

iPhone Duo is an iPhone and, opened, a small iPad with Apple Pencil: its guide takes the iPhone's words where both are
written, everything only the iPad has, and the steps of both where they differ. `⟦duo: …⟧`, or the callout `> [!duo]-`
beside the others, says something else for it, and an empty `⟦duo:⟧` says nothing. Tests: `scripts/test-device-guides.py`.

`⟦video: your-first-note⟧` on a line of its own shows that clip of `Guide/videos.json`, in a frame that streams it from GitHub,
where the clip exists for the device, and nothing where it does not.

The pages are plain Markdown: columns, coloured words, icons and covers only on `Start here` and the pages that teach them (`DECORATED_PAGES`).

Usage:
  python3 scripts/build-device-guides.py            build the four guides
  python3 scripts/build-device-guides.py --check    fail when Guide/Built is not what the pages give
"""
import argparse
import json
import os
import re
import sys

REPOSITORY_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGES_FOLDER = os.path.join(REPOSITORY_ROOT, "Guide/Graphite Guide")
DEVICE_PAGES_FOLDER = os.path.join(REPOSITORY_ROOT, "Guide/Devices")
BUILT_FOLDER = os.path.join(REPOSITORY_ROOT, "Guide/Built")
VIDEOS_LIST = os.path.join(REPOSITORY_ROOT, "Guide/videos.json")
DEVICE_FOLDERS = {"iphone": "iPhone", "ipad": "iPad", "mac": "Mac", "duo": "iPhone Duo"}
# The names a device's text can be written under, the first one found taken.
TEXT_NAMES = {"iphone": ["iphone"], "ipad": ["ipad"], "mac": ["mac"], "duo": ["duo", "iphone", "ipad"]}
VIDEO_NAMES = {"iphone": ["iphone"], "ipad": ["ipad"], "mac": ["mac"], "duo": ["duo", "ipad", "iphone"]}
# The folder is called for what the device's guide has in it: no handwriting on an iPhone or a Mac.
RENAMED_FOLDERS = {device: {"3 Handwriting and PDFs": "3 PDFs and recordings"} for device in ("iphone", "mac")}
# Followed on purpose to make a note: `Links and backlinks.md`.
INTENDED_UNRESOLVED_LINKS = {"mushroom soup"}
# What a device's guide must not name, apart from the folded part of Start here that leads to the other guides, the name
# of the settings page and the pages about sharing notes between devices.
WORDS_OF_OTHER_DEVICES = {
    "iphone": re.compile(r"Apple Pencil|\bthe Pencil\b|\biPad\b|\bMac\b|right-click|⌘|⌥|⇧|palm rejection", re.IGNORECASE),
    "ipad": re.compile(r"\biPhone\b|\bMac\b|right-click"),
    "mac": re.compile(r"Apple Pencil|\bthe Pencil\b|\biPad\b|\biPhone\b|touch and hold|\btap(s|ped)?\b", re.IGNORECASE),
    "duo": re.compile(r"\bMac\b|right-click"),
}
# The guide is plain Markdown: headings, lists, tables, links and pictures. Columns, coloured words, icons and covers are
# shown on these pages and nowhere else, so a reader meets them once and the rest reads like a note anyone would write.
DECORATIONS = {"columns": re.compile(r"\[!multi-column\]"), "coloured words": re.compile(r"~=\{"), "an icon": re.compile(r"^icon:", re.MULTILINE),
               "a cover": re.compile(r"^banner:", re.MULTILINE)}
DECORATED_PAGES = {
    "4 Making notes look good/Building a dashboard.md": {"columns", "coloured words", "an icon", "a cover"},
    "4 Making notes look good/Headings and text.md": {"coloured words"},
    "6 Everyday examples/Signals and Sound/": {"columns", "coloured words", "an icon", "a cover"},
    "6 Everyday examples/Solar Boat Team/Solar Boat Team.md": {"an icon"},
    "Start here.md": {"columns", "coloured words", "an icon", "a cover"},
}
SPAN = re.compile(r"⟦([a-z ]+):((?:(?![⟦⟧]).)*)⟧", re.DOTALL)
SPAN_RUN = re.compile(r"(?:⟦[a-z ]+:(?:(?![⟦⟧]).)*⟧)+", re.DOTALL)
# An iPhone's clip as wide as the page would be taller than the screen, with none of the lesson beside it.
UPRIGHT_VIDEO_WIDTH = 240
VIDEO_LINE = re.compile(r"^⟦video: ?([a-z0-9-]+)⟧\n", re.MULTILINE)
DEVICE_CALLOUT = re.compile(r"^> \[!(iphone|ipad|mac|duo)\][-+]?.*$")
LEFT_OUT = "\0"
# A Mac has no touch: its pages say so without every page writing it twice.
MAC_WORDS = [("Touch and hold", "Right-click"), ("touch and hold", "right-click"), ("Tap", "Click"), ("tap", "click")]
CODE = re.compile(r"((`{3,}).*?\2|`[^`\n]*`|\[\[[^\]\n]*\]\])", re.DOTALL)


def files_below(folder):
    """Every file below `folder` with its path inside it."""
    found = {}
    for current, _, names in os.walk(folder):
        for name in names:
            if name != ".DS_Store":
                location = os.path.join(current, name)
                found[os.path.relpath(location, folder)] = location
    return found


def choose_spans(text, device):
    """The text with each run of `⟦device: …⟧` replaced by the parts written for `device`, or by nothing.

    Every part that names the device is kept: parts for `ipad mac` and for `ipad` that follow each other are one sentence."""
    def choice(run):
        parts = [(names.split(), words[1:] if words.startswith(" ") else words) for names, words in SPAN.findall(run.group(0))]
        for name in TEXT_NAMES[device]:
            words_for_name = [words for names, words in parts if name in names]
            if words_for_name:
                return "".join(words_for_name) or LEFT_OUT
        return LEFT_OUT
    chosen = SPAN_RUN.sub(choice, text)
    lines = [line.replace(LEFT_OUT, "") for line in chosen.split("\n") if LEFT_OUT not in line or line.replace(LEFT_OUT, "").strip(" >")]
    return "\n".join(lines)


def say_it_for_a_mac(text):
    """The text with "click" for "tap", outside code and links."""
    pieces, last = [], 0
    for code in CODE.finditer(text):
        pieces += [text[last:code.start()], code.group(0)]
        last = code.end()
    pieces.append(text[last:])
    for index in range(0, len(pieces), 2):
        for touch, mouse in MAC_WORDS:
            pieces[index] = re.sub(rf"\b{touch}(s|ped|ping)?\b", lambda match, mouse=mouse: mouse + {"ped": "ed", "ping": "ing"}.get(
                match.group(1), match.group(1) or ""), pieces[index])
    return "".join(pieces)


def callout_body(lines):
    return "\n".join(re.sub(r"^> ?", "", line) for line in lines).strip("\n")


def labelled(label, body):
    """The iPhone Duo's steps for one of its displays after their label, on the label's line unless they are a list."""
    return f"**{label}:**" + ("\n\n" if re.match(r"(\d+\.|[-*]) ", body) else " ") + body


def choose_device_callouts(text, device):
    """The text with each group of device callouts replaced by the steps for `device`, as plain text."""
    lines, output, index, in_code = text.split("\n"), [], 0, False
    while index < len(lines):
        if lines[index].startswith("```"):
            in_code = not in_code
        if in_code or not DEVICE_CALLOUT.match(lines[index]):
            output.append(lines[index])
            index += 1
            continue
        bodies = {}
        while index < len(lines) and DEVICE_CALLOUT.match(lines[index]):
            name = DEVICE_CALLOUT.match(lines[index]).group(1)
            start = index = index + 1
            while index < len(lines) and lines[index].startswith(">") and not DEVICE_CALLOUT.match(lines[index]):
                index += 1
            bodies[name] = callout_body(lines[start:index])
            if index + 1 < len(lines) and not lines[index] and DEVICE_CALLOUT.match(lines[index + 1]):
                index += 1
        if device in bodies:
            output.append(bodies[device] or LEFT_OUT)
        elif device == "duo" and bodies.get("iphone") and bodies.get("ipad") and bodies["iphone"] != bodies["ipad"]:
            output += [labelled("Closed", bodies["iphone"]), "", labelled("Open", bodies["ipad"])]
        elif device == "duo":
            output.append(bodies.get("iphone") or bodies.get("ipad") or LEFT_OUT)
        else:
            output.append(bodies.get(device) or LEFT_OUT)
    return re.sub(r"\n{3,}", "\n\n", "\n".join(line for line in output if line != LEFT_OUT))


def show_videos(text, device, videos):
    def frame(match):
        clip = videos["clips"].get(match.group(1))
        name = next((name for name in VIDEO_NAMES[device] if clip and name in clip["devices"]), None)
        if name is None:
            return ""
        address = f"{videos['address']}/{match.group(1)}/{name}.html"
        width, height = clip["devices"][name]["width"], clip["devices"][name]["height"]
        shown_width = UPRIGHT_VIDEO_WIDTH if height > width else width
        # The blank line ends the HTML: without it, Markdown takes the line under the frame as part of it.
        return (f'<iframe title="{clip["title"]}" src="{address}" width="{shown_width}" '
                f'style="aspect-ratio: {width} / {height}; border-radius: 12px"></iframe>\n\n')
    return re.sub(r"</iframe>\n{3,}", "</iframe>\n\n", VIDEO_LINE.sub(frame, text))


def page_for(text, device, videos):
    """The page as `device`'s guide has it, or None when it is not in it."""
    keeps_callouts = "keeps-device-callouts: true\n" in text
    text = text.replace("keeps-device-callouts: true\n", "")
    written_for = re.search(r"\A---\n(?:.*\n)*?devices: \[([a-z, ]+)\]\n", text)
    if written_for:
        if device not in [name.strip() for name in written_for.group(1).split(",")]:
            return None
        text = re.sub(r"^devices: \[[a-z, ]+\]\n", "", text, count=1, flags=re.MULTILINE)
    text = choose_spans(show_videos(text, device, videos), device)
    if not keeps_callouts:
        text = choose_device_callouts(text, device)
        if device == "mac":
            text = say_it_for_a_mac(text)
    return re.sub(r"\A---\n---\n", "", text)


def path_for(path, device):
    folder, _, rest = path.partition("/")
    return RENAMED_FOLDERS.get(device, {}).get(folder, folder) + ("/" + rest if rest else "")


def without_code(text):
    return re.sub(r"`[^`\n]*`", "", re.sub(r"(`{3,}).*?\1", "", text, flags=re.DOTALL))


def build(device, videos):
    """Every file of the device's guide: its path and its bytes."""
    sources = files_below(PAGES_FOLDER)
    sources.update(files_below(os.path.join(DEVICE_PAGES_FOLDER, DEVICE_FOLDERS[device])))
    guide, pictures = {}, {}
    for path, location in sources.items():
        with open(location, "rb") as handle:
            contents = handle.read()
        if path.startswith("Attachments/"):
            pictures[path] = contents
        elif path.endswith(".md"):
            page = page_for(contents.decode("utf-8"), device, videos)
            if page is not None:
                guide[path_for(path, device)] = page.encode("utf-8")
        else:
            guide[path_for(path, device)] = contents
    written = "\n".join(contents.decode("utf-8") for path, contents in guide.items() if path.endswith((".md", ".base", ".canvas")))
    # Start here's gallery names no picture: `Examples.base` lists the examples and works out "Cover - <example>.png" from each name.
    gallery = "\n".join(contents.decode("utf-8") for path, contents in guide.items() if path.endswith("/Examples.base"))
    gallery_pictures = {f"Cover - {example}.png" for example in re.findall(r'"([^"]+)"', gallery)}
    guide.update({path: contents for path, contents in pictures.items() if os.path.basename(path) in written or os.path.basename(path) in gallery_pictures})
    return dict(sorted(guide.items()))


def problems_of(device, guide):
    """Marks left in a page, links that find nothing, and decorations on a page that is not about them."""
    problems = []
    known = set()
    for path in guide:
        for name in (path.lower(), os.path.basename(path).lower()):
            known.update([name, name[:-3] if name.endswith(".md") else name])
    for path, contents in guide.items():
        if not path.endswith(".md"):
            continue
        text = contents.decode("utf-8")
        if "⟦" in text or "⟧" in text:
            problems.append(f"{path}: a device mark is left in the page")
        if path.startswith("Templates/"):
            continue
        for link in re.findall(r"\[\[([^\]]+)\]\]", without_code(text)):
            target = re.split(r"[|#]", link.replace("\\|", "|"))[0].strip().lower()
            if target and target not in known and target not in INTENDED_UNRESOLVED_LINKS:
                problems.append(f"{path}: [[{link}]] is not in this guide")
        shown = without_code(text)
        for decoration, mark in DECORATIONS.items():
            if mark.search(shown) and not any(path.startswith(page) and decoration in allowed for page, allowed in DECORATED_PAGES.items()):
                problems.append(f"{path}: {decoration} on a page that does not teach it")
    return problems


def other_devices_named(device, guide):
    named = []
    for path, contents in guide.items():
        if path.endswith(".md") and not path.startswith(("6 Everyday examples/", "8 Files and other apps/")):
            for number, line in enumerate(contents.decode("utf-8").split("\n"), 1):
                if WORDS_OF_OTHER_DEVICES[device].search(line) and "graphite://guide?device=" not in line:
                    named.append(f"{path}:{number}: {line[:170]}")
    return named


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="fail when Guide/Built is not what the pages give")
    parser.add_argument("--other-devices", action="store_true", help="list the lines that name another device")
    arguments = parser.parse_args()
    with open(VIDEOS_LIST, encoding="utf-8") as handle:
        videos = json.load(handle)
    problems = []
    for device, folder_name in DEVICE_FOLDERS.items():
        guide, folder = build(device, videos), os.path.join(BUILT_FOLDER, folder_name)
        problems += [f"{folder_name}: {problem}" for problem in problems_of(device, guide)]
        built = files_below(folder)
        changed = []
        for path, contents in guide.items():
            if path not in built or open(built[path], "rb").read() != contents:
                changed.append(path)
        left_over = sorted(set(built) - set(guide))
        if arguments.check:
            problems += [f"{folder_name}: {path} is not what the pages give; run scripts/build-device-guides.py" for path in changed + left_over]
        else:
            for path in changed:
                location = os.path.join(folder, path)
                os.makedirs(os.path.dirname(location), exist_ok=True)
                with open(location, "wb") as handle:
                    handle.write(guide[path])
            for path in left_over:
                os.remove(built[path])
        pages = sum(path.endswith(".md") for path in guide)
        print(f"{folder_name}: {pages} pages, {len(guide)} files, {sum(map(len, guide.values())) / 1_048_576:.2f} MB, "
              f"{len(changed)} changed, {len(left_over)} removed")
        if arguments.other_devices:
            print("\n".join("  " + line for line in other_devices_named(device, guide)))
    for problem in problems:
        print("  " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

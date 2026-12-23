#!/usr/bin/env python3
"""The clips of the Graphite Guide's short videos and the folder they are published from (Docs/Guide-videos-todo.md).

The folder (`--site`) is a checkout of the videos' repository: `<topic>/<device>.mp4`, its poster `<topic>/<device>.jpg`, its
page `<topic>/<device>.html` and `videos.json`, which lists every clip with its device, length, size and the Graphite commit
it was recorded on. The scenes are in Guide/Videos, one JSON file for a topic; the guide's notes are in Guide/Graphite Guide.

Usage:
  python3 scripts/guide-videos.py make-clip --site <folder> --topic <topic> --device <ipad|iphone|mac> --recording <file>
                                            --commit <commit> [--contact-sheet <file>]
      makes the clip, poster and page from a recording of the simulator's screen, and says "kept" when the clip of before
      shows the same, frame by frame: only a clip that changed is replaced
  python3 scripts/guide-videos.py pages --site <folder>
      writes every clip's page again
  python3 scripts/guide-videos.py stale --site <folder>
      lists the clips recorded before the last change to the source files their scene shows: candidates for a new recording
  python3 scripts/guide-videos.py check [--site <folder>]
      fails when a scene file is wrong, a video address in the guide names no clip or no page, or a clip breaks its limits;
      without a folder, only the scenes are checked, and the guide may hold no video address
  python3 scripts/guide-videos.py embeds --site <folder> --patch <file>
      writes the patch that puts every clip first in its device's callout of its lesson; the notes stay as they are
"""
import argparse
import difflib
import html
import itertools
import json
import os
import re
import subprocess
import sys
import tempfile

REPOSITORY_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCENES_FOLDER = "Guide/Videos"
GUIDE_FOLDER = "Guide/Graphite Guide"
PUBLISHED_ADDRESS = "https://graphite-note.github.io/GuideVideos/"
DEVICE_NAMES = {"iphone": "iPhone", "ipad": "iPad", "mac": "Mac"}
CLIP_WIDTHS = {"iphone": 720, "ipad": 1280, "mac": 1280}
# How tall a clip's frame is in a note, in points: the whole clip in the note's column, controls included.
FRAME_HEIGHTS = {"iphone": 560, "ipad": 470, "mac": 470}
FRAMES_PER_SECOND = 30
MAXIMUM_SECONDS = 60
MAXIMUM_BYTES = 2 * 1_048_576
# The recording's first moment, before the scene moves, can hold a blank or an earlier picture.
DROPPED_START_SECONDS = 0.35
# The simulator writes a picture only when the screen changes, so a recording ends with the last change: it is held this long.
HELD_END_SECONDS = 2
# x264's quality, from the best tried to the last: the first that keeps the clip within its limit is taken.
QUALITIES = (23, 26, 29, 32, 35)

# Comparing two recordings: small grey pictures, a few a second. A picture counts as seen in the other clip when one near
# its time differs in no more than a few pixels, so a scene played a little slower on a busy Mac is still the same.
COMPARED_FRAMES_PER_SECOND = 4
COMPARED_WIDTH = 160
COMPARED_SHIFT_SECONDS = 2.5
DIFFERENT_GREY_LEVELS = 40
MAXIMUM_DIFFERENT_PIXELS = 40
# Two recordings of one scene differ while a screen slides in or the keyboard rises: a second at most in those compared
# on 2026-12-23, and 9 percent in all. A picture that stays longer than that and is not in the other clip is a change.
MAXIMUM_UNMATCHED_IN_A_ROW = 5
MAXIMUM_UNMATCHED_SHARE = 0.12


def run(command, **options):
    return subprocess.run(command, check=True, capture_output=True, **options).stdout


# Scenes and clips -------------------------------------------------------------------------------------------------------

def scenes(root=REPOSITORY_ROOT):
    """{topic: scene} of every scene file."""
    folder = os.path.join(root, SCENES_FOLDER)
    found = {}
    for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        if name.endswith(".json"):
            with open(os.path.join(folder, name), encoding="utf-8") as handle:
                found[name[:-len(".json")]] = json.load(handle)
    return found


def manifest_path(site):
    return os.path.join(site, "videos.json")


def read_manifest(site):
    if not os.path.exists(manifest_path(site)):
        return []
    with open(manifest_path(site), encoding="utf-8") as handle:
        return json.load(handle)["clips"]


def write_manifest(site, clips):
    order = {"iphone": 0, "ipad": 1, "mac": 2}
    clips = sorted(clips, key=lambda clip: (clip["topic"], order[clip["device"]]))
    with open(manifest_path(site), "w", encoding="utf-8") as handle:
        json.dump({"address": PUBLISHED_ADDRESS, "clips": clips}, handle, indent=2, ensure_ascii=False)
        handle.write("\n")


def clip_file(site, topic, device, file_extension):
    return os.path.join(site, topic, f"{device}.{file_extension}")


def probe(path):
    """(seconds, width, height, codec, frames a second, whether it has a sound track) of a video file, as it is shown."""
    answer = json.loads(run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path]))
    video = next(stream for stream in answer["streams"] if stream["codec_type"] == "video")
    numerator, denominator = (int(part) for part in video["avg_frame_rate"].split("/"))
    rate = numerator / denominator if denominator else 0
    has_sound = any(stream["codec_type"] == "audio" for stream in answer["streams"])
    width, height = video["width"], video["height"]
    if any(abs(data.get("rotation", 0)) % 180 == 90 for data in video.get("side_data_list", [])):
        width, height = height, width
    return float(answer["format"]["duration"]), width, height, video["codec_name"], rate, has_sound


def starts_before_it_is_loaded(path):
    """Whether the file's index (`moov`) comes before its pictures (`mdat`), so it plays while it loads."""
    with open(path, "rb") as handle:
        while True:
            header = handle.read(8)
            if len(header) < 8:
                return False
            size, kind = int.from_bytes(header[:4], "big"), header[4:]
            if kind == b"moov":
                return True
            if kind == b"mdat":
                return False
            consumed = 8
            if size == 1:
                size, consumed = int.from_bytes(handle.read(8), "big"), 16
            if size < consumed:
                return False
            handle.seek(size - consumed, os.SEEK_CUR)


# Making a clip ----------------------------------------------------------------------------------------------------------

def encode(recording, device, output):
    """The recording as a silent H.264 clip within the limits."""
    _, width, height, _, _, _ = probe(recording)
    # An iPad in landscape is recorded as its panel is built, with a note in the file that turns it (ffmpeg follows it).
    if device == "ipad" and height > width:
        raise SystemExit(f"{recording}: the iPad was not on its side")
    filters = (f"fps={FRAMES_PER_SECOND},trim=start={DROPPED_START_SECONDS},setpts=PTS-STARTPTS,tpad=stop_mode=clone:stop_duration={HELD_END_SECONDS},"
               f"scale={CLIP_WIDTHS[device]}:-2:flags=lanczos,format=yuv420p")
    for quality in QUALITIES:
        run(["ffmpeg", "-loglevel", "error", "-y", "-i", recording, "-an", "-vf", filters, "-c:v", "libx264", "-preset", "slow",
             "-crf", str(quality), "-profile:v", "high", "-g", str(FRAMES_PER_SECOND * 2), "-map_metadata", "-1", "-movflags", "+faststart", output])
        if os.path.getsize(output) <= MAXIMUM_BYTES:
            return
    raise SystemExit(f"{output}: {os.path.getsize(output)} bytes at the lowest quality; make the scene shorter")


def write_poster(clip, seconds, output):
    run(["ffmpeg", "-loglevel", "error", "-y", "-ss", f"{seconds:.2f}", "-i", clip, "-frames:v", "1", "-q:v", "5", output])


def write_contact_sheet(clip, output):
    """A picture a second, four or eight in a row, to look a clip through."""
    seconds, width, height, _, _, _ = probe(clip)
    columns, picture_width = (8, 200) if height > width else (4, 420)
    rows = max(1, -(-int(seconds + 1) // columns))
    run(["ffmpeg", "-loglevel", "error", "-y", "-i", clip, "-vf", f"fps=1,scale={picture_width}:-2,tile={columns}x{rows}:padding=6:color=gray",
         "-frames:v", "1", "-q:v", "4", output])


def small_grey_frames(path):
    _, width, height, _, _, _ = probe(path)
    compared_height = max(2, round(height * COMPARED_WIDTH / width / 2) * 2)
    data = run(["ffmpeg", "-loglevel", "error", "-i", path, "-vf", f"fps={COMPARED_FRAMES_PER_SECOND},scale={COMPARED_WIDTH}:{compared_height}:flags=area,format=gray",
                "-f", "rawvideo", "-"])
    size = COMPARED_WIDTH * compared_height
    return [data[start:start + size] for start in range(0, len(data) - size + 1, size)]


def shows_the_same(first_frame, second_frame):
    if first_frame == second_frame:
        return True
    different = sum(1 for first, second in zip(first_frame, second_frame) if abs(first - second) > DIFFERENT_GREY_LEVELS)
    return different <= MAXIMUM_DIFFERENT_PIXELS


def unmatched_pictures(frames, others):
    """For each of `frames`, whether no picture of `others` near the same time shows it."""
    if not frames or not others or len(frames[0]) != len(others[0]):
        return [True] * max(len(frames), 1)
    reach = round(COMPARED_SHIFT_SECONDS * COMPARED_FRAMES_PER_SECOND)
    unmatched = []
    for index, frame in enumerate(frames):
        nearby = sorted(range(max(0, index - reach), min(len(others), index + reach + 1)), key=lambda other: abs(other - index))
        unmatched.append(not any(shows_the_same(frame, others[other]) for other in nearby))
    return unmatched


def are_only_movements(unmatched):
    """Whether the pictures the other clip does not have are few and never many in a row, as those caught in a movement are."""
    longest = max(sum(1 for _ in group) if is_unmatched else 0 for is_unmatched, group in itertools.groupby(unmatched))
    return longest <= MAXIMUM_UNMATCHED_IN_A_ROW and sum(unmatched) / len(unmatched) <= MAXIMUM_UNMATCHED_SHARE


def clips_show_the_same(first_path, second_path):
    """Whether every picture of each clip is in the other, near the same time, but for those caught in a movement."""
    first, second = small_grey_frames(first_path), small_grey_frames(second_path)
    return are_only_movements(unmatched_pictures(first, second)) and are_only_movements(unmatched_pictures(second, first))


def make_clip(site, topic, device, recording, commit, contact_sheet=None):
    """Makes the clip and says whether it is new, changed or kept."""
    scene = scenes().get(topic)
    if scene is None:
        raise SystemExit(f"{SCENES_FOLDER}/{topic}.json is not there")
    os.makedirs(os.path.join(site, topic), exist_ok=True)
    published = clip_file(site, topic, device, "mp4")
    clips = [clip for clip in read_manifest(site) if (clip["topic"], clip["device"]) != (topic, device)]
    earlier = next((clip for clip in read_manifest(site) if (clip["topic"], clip["device"]) == (topic, device)), None)
    with tempfile.TemporaryDirectory(dir=site) as folder:
        made = os.path.join(folder, "clip.mp4")
        encode(recording, device, made)
        if contact_sheet:
            write_contact_sheet(made, contact_sheet)
        outcome = "new" if earlier is None or not os.path.exists(published) else "changed"
        if outcome == "changed" and clips_show_the_same(made, published):
            outcome = "kept"
        else:
            os.replace(made, published)
    if outcome == "kept":
        # The clip still shows the app at this commit, so it is no candidate for another recording.
        clips.append(dict(earlier, commit=commit))
    else:
        seconds, width, height, _, _, _ = probe(published)
        write_poster(published, min(scene.get("posterSeconds", 1.0), seconds / 2), clip_file(site, topic, device, "jpg"))
        clips.append({"topic": topic, "device": device, "title": scene["title"], "seconds": round(seconds, 1), "bytes": os.path.getsize(published),
                      "width": width, "height": height, "commit": commit})
    write_manifest(site, clips)
    write_page(site, clips[-1])
    print(f"{topic}/{device}.mp4: {outcome}, {clips[-1]['seconds']} s, {clips[-1]['bytes'] // 1024} KB")
    return outcome


# A clip's page ----------------------------------------------------------------------------------------------------------

def page(clip):
    """The page a note shows in a frame: the clip with the system's controls and its poster, nothing else. It has no script, and
    its policy lets it load only its own clip and poster, from its own site. Graphite's frames load nothing of a clip before the
    tap on Play. WebKit then never loads one with `preload="none"`, and keeps a `poster` over the playing video, so the poster
    is the video's background."""
    title = html.escape(f"{clip['title']}, on {DEVICE_NAMES[clip['device']]}")
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; media-src 'self'; style-src 'unsafe-inline'">
<title>{title}</title>
<style>
:root {{ color-scheme: light dark; }}
html, body {{ height: 100%; margin: 0; background: Canvas; }}
video {{ display: block; width: 100%; height: 100%; object-fit: contain; background: url("{clip['device']}.jpg") center / contain no-repeat; }}
</style>
</head>
<body>
<video controls muted playsinline preload="metadata" width="{clip['width']}" height="{clip['height']}" aria-label="{title}, a silent video of {round(clip['seconds'])} seconds">
<source src="{clip['device']}.mp4" type="video/mp4">
</video>
</body>
</html>
"""


def write_page(site, clip):
    with open(clip_file(site, clip["topic"], clip["device"], "html"), "w", encoding="utf-8") as handle:
        handle.write(page(clip))


# Checks -----------------------------------------------------------------------------------------------------------------

STEP_ACTIONS = {"tap", "doubleTap", "hold", "drag", "type", "key", "wait", "waitFor", "draw", "open", "cursorAfter"}
STEP_DETAILS = {"seconds", "restSeconds"}


def scene_problems(root=REPOSITORY_ROOT):
    """What is wrong with the scene files: a source file or a lesson that is gone, a step with no action or an unknown one."""
    problems = []
    for topic, scene in scenes(root).items():
        def problem(text, topic=topic):
            problems.append(f"{SCENES_FOLDER}/{topic}.json: {text}")
        if scene.get("topic") != topic:
            problem(f"its topic is {scene.get('topic')}")
        for key in ("title", "sources", "notes"):
            if not scene.get(key):
                problem(f"it has no {key}")
        for path in scene.get("sources", []):
            if not os.path.exists(os.path.join(root, path)):
                problem(f"it shows {path}, which does not exist")
        for note in scene.get("notes", []):
            if not os.path.exists(os.path.join(root, GUIDE_FOLDER, note)):
                problem(f"it belongs to {note}, which the guide does not have")
        if not any(device in scene for device in DEVICE_NAMES):
            problem("it has no steps for any device")
        for device in DEVICE_NAMES:
            for step in scene.get(device, {}).get("preparation", []) + scene.get(device, {}).get("steps", []):
                if len(STEP_ACTIONS & set(step)) != 1 or set(step) - STEP_ACTIONS - STEP_DETAILS:
                    problem(f"{device}: a step needs one action, and has {sorted(step)}")
    return problems


def clip_problems(site):
    """What is wrong with the clips: a file missing, a limit broken, a sound track, a page that differs from the one made."""
    problems = []
    for clip in read_manifest(site):
        name = f"{clip['topic']}/{clip['device']}"
        missing = [extension for extension in ("mp4", "jpg", "html") if not os.path.exists(clip_file(site, clip["topic"], clip["device"], extension))]
        if missing:
            problems.append(f"{name}: no {', '.join(missing)}")
            continue
        path = clip_file(site, clip["topic"], clip["device"], "mp4")
        seconds, width, _, codec, rate, has_sound = probe(path)
        size = os.path.getsize(path)
        checks = [(size == clip["bytes"] and abs(seconds - clip["seconds"]) < 0.1, "videos.json gives another size or length"),
                  (size <= MAXIMUM_BYTES, f"{size} bytes"), (seconds <= MAXIMUM_SECONDS, f"{seconds:.0f} seconds"), (codec == "h264", codec),
                  (not has_sound, "it has a sound track"), (abs(rate - FRAMES_PER_SECOND) < 0.1, f"{rate:.1f} frames a second"),
                  (width == CLIP_WIDTHS[clip["device"]], f"{width} pixels wide"), (starts_before_it_is_loaded(path), "it does not start before it is loaded")]
        problems += [f"{name}.mp4: {text}" for is_right, text in checks if not is_right]
        with open(clip_file(site, clip["topic"], clip["device"], "html"), encoding="utf-8") as handle:
            if handle.read() != page(clip):
                problems.append(f"{name}.html is not the page made for the clip")
    return problems


def guide_notes(root=REPOSITORY_ROOT):
    """(path in the vault, text) of every note of the guide."""
    vault = os.path.join(root, GUIDE_FOLDER)
    for folder, _, names in os.walk(vault):
        for name in sorted(names):
            if name.endswith(".md"):
                path = os.path.join(folder, name)
                with open(path, encoding="utf-8") as handle:
                    yield os.path.relpath(path, vault), handle.read()


def address_problems(site=None, root=REPOSITORY_ROOT):
    """Every address of the videos in the guide that names no clip with its page."""
    pages = {f"{clip['topic']}/{clip['device']}.html" for clip in read_manifest(site)
             if os.path.exists(clip_file(site, clip["topic"], clip["device"], "html"))} if site else set()
    problems = []
    for note, text in guide_notes(root):
        for address in re.findall(re.escape(PUBLISHED_ADDRESS) + r"[^\s\"'<>)]*", text):
            if address[len(PUBLISHED_ADDRESS):] not in pages:
                problems.append(f"{GUIDE_FOLDER}/{note}: {address} is no clip's page" + ("" if site else " (no --site given to look in)"))
    return problems


def environment_without_git():
    """The environment without Git's own variables: a GIT_DIR set by the caller would win over the folder a command names."""
    return {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}


def stale_clips(site, root=REPOSITORY_ROOT):
    """(clip, changed files) for each clip whose scene, or a source file its scene shows, changed after its commit."""
    all_scenes = scenes(root)
    stale = []
    for clip in read_manifest(site):
        paths = all_scenes.get(clip["topic"], {}).get("sources", []) + [f"{SCENES_FOLDER}/{clip['topic']}.json"]
        answer = subprocess.run(["git", "-C", root, "diff", "--name-only", clip["commit"], "HEAD", "--"] + paths, env=environment_without_git(),
                                capture_output=True, text=True, check=False)
        changed = answer.stdout.split("\n")[:-1] if answer.returncode == 0 else [f"the commit {clip['commit'][:8]} is not in this repository"]
        if changed:
            stale.append((clip, changed))
    return stale


# The guide's lessons ----------------------------------------------------------------------------------------------------

def frame_lines(clip):
    """The lines a clip takes in its device's callout: the frame, and one line that says what it is and that the steps follow."""
    device_name = DEVICE_NAMES[clip["device"]]
    title = html.escape(f"{clip['title']}, on {device_name}")
    return [f'> <iframe src="{PUBLISHED_ADDRESS}{clip["topic"]}/{clip["device"]}.html" title="{title}" width="100%" height="{FRAME_HEIGHTS[clip["device"]]}"></iframe>',
            ">", f"> *A silent video, {round(clip['seconds'])} seconds. The steps follow in writing.*"]


def with_clips(text, clips):
    """A lesson's text with each clip first in the first callout of its device. A note without a callout for a device gets one
    for each clip after its introduction: after the line that says how long the lesson takes, or before the first section."""
    lines = text.split("\n")
    without_callout = []
    for clip in clips:
        header = next((index for index, line in enumerate(lines) if re.match(rf"> \[!{clip['device']}\]", line)), None)
        if header is None:
            without_callout.append(clip)
        else:
            lines[header + 1:header + 1] = frame_lines(clip) + [">"]
    if without_callout:
        place = next((index + 1 for index, line in enumerate(lines) if line.startswith("**Time:**")), None)
        if place is None:
            place = next(index for index, line in enumerate(lines) if line.startswith("## ")) - 1
        block = []
        for clip in without_callout:
            block += ["", f"> [!{clip['device']}]- Watch it on {DEVICE_NAMES[clip['device']]}"] + frame_lines(clip)
        lines[place:place] = block
    return "\n".join(lines)


def embeds_patch(site, root=REPOSITORY_ROOT):
    clips = read_manifest(site)
    all_scenes = scenes(root)
    patch = []
    for note, text in guide_notes(root):
        # The iPhone, the iPad and the Mac in the lessons' order.
        own = [clip for device in DEVICE_NAMES for clip in clips if clip["device"] == device and note in all_scenes.get(clip["topic"], {}).get("notes", [])]
        if not own or PUBLISHED_ADDRESS in text:
            continue
        path = f"{GUIDE_FOLDER}/{note}"
        # A name with spaces ends with a tab, as `git diff` writes it, so `git apply` reads it whole.
        patch += difflib.unified_diff(text.splitlines(keepends=True), with_clips(text, own).splitlines(keepends=True), f"a/{path}\t", f"b/{path}\t")
    return "".join(patch)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    make = commands.add_parser("make-clip")
    for name in ("--site", "--topic", "--recording", "--commit"):
        make.add_argument(name, required=True)
    make.add_argument("--device", required=True, choices=sorted(DEVICE_NAMES))
    make.add_argument("--contact-sheet")
    for name in ("pages", "stale"):
        commands.add_parser(name).add_argument("--site", required=True)
    commands.add_parser("check").add_argument("--site")
    embeds = commands.add_parser("embeds")
    embeds.add_argument("--site", required=True)
    embeds.add_argument("--patch", required=True)
    arguments = parser.parse_args()

    if arguments.command == "make-clip":
        make_clip(arguments.site, arguments.topic, arguments.device, arguments.recording, arguments.commit, arguments.contact_sheet)
    elif arguments.command == "pages":
        for clip in read_manifest(arguments.site):
            write_page(arguments.site, clip)
    elif arguments.command == "stale":
        stale = stale_clips(arguments.site)
        for clip, changed in stale:
            print(f"{clip['topic']}/{clip['device']}: {', '.join(changed)}")
        print(f"{len(stale)} of {len(read_manifest(arguments.site))} clips are older than what they show")
    elif arguments.command == "check":
        problems = scene_problems() + address_problems(arguments.site) + (clip_problems(arguments.site) if arguments.site else [])
        print("\n".join(problems + [f"Guide videos: {len(scenes())} scenes, {len(problems)} problems"]))
        return 1 if problems else 0
    else:
        with open(arguments.patch, "w", encoding="utf-8") as handle:
            handle.write(embeds_patch(arguments.site))
    return 0


if __name__ == "__main__":
    sys.exit(main())

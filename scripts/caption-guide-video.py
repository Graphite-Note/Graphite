#!/usr/bin/env python3
"""Draws a scene's words and zooms onto its recording, for scripts/guide-videos.py (Docs/Guide-videos-todo.md).

The words are the `say` of the scene's steps (`Guide/Videos/<topic>.json`): each stands in a bar under the picture from the
moment its step starts until the next words. When that step is a tap, the picture moves in slowly on the place the finger
lands, and out again after it. Both come from the times the recorder wrote (`GuideVideoTimes`). The result has the
recording's length, or longer when the last zoom still moves out, and no sound; it is made to be encoded again, so it is large.

It needs ffmpeg and Pillow, which macOS's own /usr/bin/python3 has.

Usage:
  /usr/bin/python3 scripts/caption-guide-video.py <recording> <times.json> <scene.json> <ipad|iphone|mac> <width> <output>
"""
import json
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

FRAMES_PER_SECOND = 30
FONT, FONT_INDEX = "/System/Library/Fonts/Avenir Next.ttc", 2  # Demi Bold
BAR_COLOR, WORDS_COLOR = (28, 43, 74), (255, 255, 255)
# The bar's height, the size of its letters and how many lines it has, the first two as parts of the clip's width: a phone's
# clip is shown small, so its words are large and take two lines.
BARS = {"iphone": (0.17, 0.056, 2), "ipad": (0.075, 0.032, 1), "mac": (0.075, 0.032, 1)}
CLOSER = {"iphone": 1.3, "ipad": 1.5, "mac": 1.5}
ZOOM_SECONDS = 0.7
STAY_AFTER_TOUCH_SECONDS = 0.7
# The recorder starts its clock this long after the recording's first picture.
CLOCK_DELAY_SECONDS = 0.15
TOUCHING_ACTIONS = ("tap", "doubleTap", "hold")


def even(number):
    return int(round(number / 2)) * 2


def words_at(steps, times):
    """[(second, words)] in the recording."""
    return [(moment["seconds"] + CLOCK_DELAY_SECONDS, steps[moment["step"]]["say"]) for moment in times["steps"] if steps[moment["step"]].get("say")]


def views(steps, times, device):
    """[(second, x, y, how close)]: where the picture starts to move to, from the whole screen at first."""
    middle = (times["width"] / 2, times["height"] / 2)
    found = [(0, *middle, 1)]
    for moment in times["steps"]:
        step = steps[moment["step"]]
        landings = [touch for touch in times["touches"] if touch["step"] == moment["step"]]
        closer = step.get("closer", CLOSER[device])
        if not step.get("say") or not landings or not any(action in step for action in TOUCHING_ACTIONS) or closer <= 1:
            continue
        start = moment["seconds"] + CLOCK_DELAY_SECONDS
        # The next tap comes before the picture is out again: it goes straight there.
        if len(found) > 1 and found[-1][0] + ZOOM_SECONDS > start:
            found.pop()
        found.append((start, landings[0]["x"], landings[0]["y"], closer))
        found.append((landings[-1]["seconds"] + CLOCK_DELAY_SECONDS + STAY_AFTER_TOUCH_SECONDS, *middle, 1))
    return found


def view_at(second, moves):
    view = moves[0][1:]
    for start, *place in moves:
        if second < start:
            break
        share = min((second - start) / ZOOM_SECONDS, 1)
        share = share * share * (3 - 2 * share)
        view = tuple(old + (new - old) * share for old, new in zip(view, place))
    return view


def shown_box(view, times, picture):
    """The part of the picture a view shows, kept inside it."""
    x, y, closer = view
    width, height = times["width"] / closer, times["height"] / closer
    left, top = min(max(x - width / 2, 0), times["width"] - width), min(max(y - height / 2, 0), times["height"] - height)
    across, down = picture.width / times["width"], picture.height / times["height"]
    return (left * across, top * down, min((left + width) * across, picture.width), min((top + height) * down, picture.height))


def lines_of(words, font, width, maximum):
    """The words in as few lines as they fit in, the lines about as long as each other; None when they need more."""
    if font.getlength(words) <= width:
        return [words]
    parts = words.split(" ")
    splits = [(" ".join(parts[:index]), " ".join(parts[index:])) for index in range(1, len(parts))]
    fitting = [split for split in splits if max(map(font.getlength, split)) <= width]
    if maximum < 2 or not fitting:
        return None
    return list(min(fitting, key=lambda split: max(map(font.getlength, split))))


def bar(words, width, height, letter_size, maximum_lines):
    picture = Image.new("RGB", (width, height), BAR_COLOR)
    size = letter_size
    font = ImageFont.truetype(FONT, size, index=FONT_INDEX)
    while (lines := lines_of(words, font, width * 0.94, maximum_lines)) is None:
        size -= 1
        font = ImageFont.truetype(FONT, size, index=FONT_INDEX)
    for index, line in enumerate(lines):
        ImageDraw.Draw(picture).text((width / 2, height / 2 + (index - (len(lines) - 1) / 2) * size * 1.25), line, font=font, fill=WORDS_COLOR, anchor="mm")
    return picture


def recording_frames(path, end):
    """(picture, how many frames it stays) of the recording. A simulator writes pictures only while the screen changes, and
    ffmpeg's own filling of the pauses drops some: each is read, and stays from its own time until the next one's.
    The last one stays until `end`: a screen that stands still after the last tap writes no more, and the zoom still has to move out."""
    listed = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries",
                                        "frame=pts_time:stream=width,height:stream_side_data=rotation",
                                        "-of", "json", path], capture_output=True, check=True).stdout)
    stream = listed["streams"][0]
    width, height = stream["width"], stream["height"]
    if any(abs(data.get("rotation", 0)) % 180 == 90 for data in stream.get("side_data_list", [])):
        width, height = height, width
    times = [float(frame["pts_time"]) for frame in listed["frames"]]
    process = subprocess.Popen(["ffmpeg", "-loglevel", "fatal", "-i", path, "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                               stdin=subprocess.DEVNULL, stdout=subprocess.PIPE)
    shown = 0
    for index, _ in enumerate(times):
        data = process.stdout.read(width * height * 3)
        if len(data) < width * height * 3:
            break
        until = times[index + 1] if index + 1 < len(times) else max(times[index] + 1 / FRAMES_PER_SECOND, end)
        count = max(0, int(until * FRAMES_PER_SECOND + 0.5) - shown)
        if count:
            shown += count
            yield Image.frombytes("RGB", (width, height), data), count
    process.stdout.close()
    process.wait()


def main():
    recording, times_path, scene_path, device, width, output = sys.argv[1:7]
    with open(times_path, encoding="utf-8") as handle:
        times = json.load(handle)
    with open(scene_path, encoding="utf-8") as handle:
        steps = json.load(handle)[device]["steps"]
    width = even(float(width))
    height = even(width * times["height"] / times["width"])
    bar_share, letter_share, maximum_lines = BARS[device]
    bar_height = even(width * bar_share)
    moves = views(steps, times, device)
    said = [(second, bar(words, width, bar_height, round(width * letter_share), maximum_lines).tobytes()) for second, words in words_at(steps, times)]
    # Before the first words the bar already says them: a clip whose bar appears late looks like a mistake.
    empty = said[0][1] if said else bar("", width, bar_height, 20, 1).tobytes()
    encoder = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height + bar_height}",
                                "-r", str(FRAMES_PER_SECOND), "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-colorspace", "bt709",
                                "-color_primaries", "bt709", "-color_trc", "bt709", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "10",
                                "-pix_fmt", "yuv420p", output], stdin=subprocess.PIPE)
    frame = 0
    for picture, count in recording_frames(recording, moves[-1][0] + ZOOM_SECONDS):
        drawn_view, drawn = None, b""
        for _ in range(count):
            second = frame / FRAMES_PER_SECOND
            view = view_at(second, moves)
            if view != drawn_view:
                drawn_view, drawn = view, picture.resize((width, height), Image.BICUBIC, box=shown_box(view, times, picture)).tobytes()
            encoder.stdin.write(drawn)
            encoder.stdin.write(next((words for start, words in reversed(said) if second >= start), empty))
            frame += 1
    encoder.stdin.close()
    return encoder.wait()


if __name__ == "__main__":
    sys.exit(main())

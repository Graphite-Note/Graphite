#!/usr/bin/env python3
"""Draws a scene's words and zooms onto its recording, for scripts/guide-videos.py (Docs/Guide-videos-todo.md).

The words are the `say` of the scene's steps (`Guide/Videos/<topic>.json`): each stands in a bar under the picture from the
moment its step starts until the next words. When that step is a tap, the picture moves in slowly on the place the finger
lands, and out again after it. On the Mac the pointer is drawn too, with a dot under it for a click, since the pictures of the
app's window have none. All come from the times the recorder wrote (`GuideVideoTimes`). The result has the
recording's length, or longer when the last zoom still moves out, and no sound; it is made to be encoded again, so it is large.

It needs ffmpeg and Pillow, which macOS's own /usr/bin/python3 has.

Usage:
  /usr/bin/python3 scripts/caption-guide-video.py <recording> <times.json> <scene.json> <ipad|iphone|mac> <width> <output>
"""
import bisect
import itertools
import json
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

FRAMES_PER_SECOND = 30
FONT, FONT_INDEX = "/System/Library/Fonts/Avenir Next.ttc", 2  # Demi Bold
KEYS_FONT = "/System/Library/Fonts/SFNS.ttf"
BAR_COLOR, WORDS_COLOR = (28, 43, 74), (255, 255, 255)
# The bar's height, the size of its letters and how many lines it has, the first two as parts of the clip's width: a phone's
# clip is shown small, so its words are large and take two lines.
BARS = {"iphone": (0.17, 0.056, 2), "ipad": (0.075, 0.032, 1), "mac": (0.075, 0.032, 1)}
CLOSER = {"iphone": 1.3, "ipad": 1.5, "mac": 1.5}
ZOOM_SECONDS = 0.7
STAY_AFTER_TOUCH_SECONDS = 0.7
# The recorder starts its clock this long after the simulator's first picture; the Mac's pictures have the clock's own times.
CLOCK_DELAY_SECONDS = {"iphone": 0.15, "ipad": 0.15, "mac": 0}
# The Mac's pointer: macOS's arrow from its tip, in points, drawn a little larger than life, and the dot of a click.
ARROW = ((0, 0), (0, 16.6), (3.9, 13.1), (6.3, 18.7), (9.1, 17.5), (6.7, 12.1), (11.8, 11.7))
ARROW_SCALE = 1.35
CLICK_COLOR, CLICK_RADIUS = (41, 102, 242), 15
CLICK_SECONDS = 0.55
# Shapes are drawn this many times larger and made smaller, for smooth edges.
SMOOTHING = 4
TOUCHING_ACTIONS = ("tap", "doubleTap", "hold")


def even(number):
    return int(round(number / 2)) * 2


def words_at(steps, times, device):
    """[(second, words)] in the recording."""
    return [(moment["seconds"] + CLOCK_DELAY_SECONDS[device], steps[moment["step"]]["say"]) for moment in times["steps"] if steps[moment["step"]].get("say")]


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
        start = moment["seconds"] + CLOCK_DELAY_SECONDS[device]
        # The next tap comes before the picture is out again: it goes straight there.
        if len(found) > 1 and found[-1][0] + ZOOM_SECONDS > start:
            found.pop()
        found.append((start, landings[0]["x"], landings[0]["y"], closer))
        found.append((landings[-1]["seconds"] + CLOCK_DELAY_SECONDS[device] + STAY_AFTER_TOUCH_SECONDS, *middle, 1))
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


def pointer_at(second, times):
    """Where the Mac's pointer is, between the places the recorder noted; None on a touch screen."""
    places = times.get("pointer")
    if not places:
        return None
    index = bisect.bisect_right([place["seconds"] for place in places], second)
    if index in (0, len(places)):
        nearest = places[min(index, len(places) - 1)]
        return nearest["x"], nearest["y"]
    before, after = places[index - 1], places[index]
    # A pointer that rests is noted once, so the way to a place much later starts at its own time, not before.
    pause = after["seconds"] - before["seconds"]
    share = (second - before["seconds"]) / pause if 0 < pause < 0.1 else 0
    return before["x"] + (after["x"] - before["x"]) * share, before["y"] + (after["y"] - before["y"]) * share


def click_at(second, times):
    """How far the last click's dot is, from 0 to 1; None when there is none."""
    ages = [second - touch["seconds"] for touch in times["touches"] if 0 <= second - touch["seconds"] < CLICK_SECONDS]
    return min(ages) / CLICK_SECONDS if ages else None


def draw_pointer(drawn, place, click, box, pixels_a_point):
    """The pointer, and the dot of a click under its tip, on the part of the window's picture that `box` shows. The window's
    picture has `pixels_a_point`."""
    shown = drawn.width / (box[2] - box[0])
    size = shown * pixels_a_point  # Pixels of the clip for a point of the window.
    tip = (place[0] * pixels_a_point - box[0]) * shown, (place[1] * pixels_a_point - box[1]) * shown
    reach = int(34 * size)
    left, top = int(tip[0]) - reach, int(tip[1]) - reach
    layer = Image.new("RGBA", (2 * reach * SMOOTHING, 2 * reach * SMOOTHING), (0, 0, 0, 0))
    drawing = ImageDraw.Draw(layer)
    middle = ((tip[0] - left) * SMOOTHING, (tip[1] - top) * SMOOTHING)
    if click is not None:
        radius = CLICK_RADIUS * (0.85 + 0.6 * click) * size * SMOOTHING
        strength = 1 - max(click - 0.35, 0) / 0.65
        drawing.ellipse([middle[0] - radius, middle[1] - radius, middle[0] + radius, middle[1] + radius],
                        fill=CLICK_COLOR + (int(107 * strength),), outline=(255, 255, 255, int(242 * strength)), width=int(2 * size * SMOOTHING))
    arrow = [(middle[0] + x * ARROW_SCALE * size * SMOOTHING, middle[1] + y * ARROW_SCALE * size * SMOOTHING) for x, y in ARROW]
    drawing.line(arrow + arrow[:2], fill=(255, 255, 255, 255), width=int(3 * size * SMOOTHING), joint="curve")
    drawing.polygon(arrow, fill=(0, 0, 0, 255))
    layer = layer.resize((2 * reach, 2 * reach), Image.LANCZOS)
    drawn.paste(layer, (left, top), layer)


class WordsFont:
    """The bar's font, with the Mac's keys (⌘ ⇧ ⌃ ⌥) from the system's, as Avenir Next has no signs for them."""

    KEYS = "⌘⇧⌃⌥"

    def __init__(self, size):
        self.letters = ImageFont.truetype(FONT, size, index=FONT_INDEX)
        self.keys = ImageFont.truetype(KEYS_FONT, round(size * 0.92))
        self.keys.set_variation_by_name("Semibold")

    def runs(self, words):
        """The words in pieces of one font each."""
        pieces = [("".join(piece), are_keys) for are_keys, piece in itertools.groupby(words, key=lambda letter: letter in self.KEYS)]
        return [(piece, self.keys if are_keys else self.letters) for piece, are_keys in pieces]

    def getlength(self, words):
        return sum(font.getlength(piece) for piece, font in self.runs(words))

    def draw(self, picture, center, words):
        x, y = center[0] - self.getlength(words) / 2, center[1]
        for piece, font in self.runs(words):
            ImageDraw.Draw(picture).text((x, y), piece, font=font, fill=WORDS_COLOR, anchor="lm")
            x += font.getlength(piece)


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
    font = WordsFont(size)
    while (lines := lines_of(words, font, width * 0.94, maximum_lines)) is None:
        size -= 1
        font = WordsFont(size)
    for index, line in enumerate(lines):
        font.draw(picture, (width / 2, height / 2 + (index - (len(lines) - 1) / 2) * size * 1.25), line)
    return picture


def recording_frames(path, end):
    """(picture, how many frames it stays) of the recording. A simulator writes pictures only while the screen changes, and
    ffmpeg's own filling of the pauses drops some: each is read, and stays from its own time until the next one's.
    The last one stays until `end`: a screen that stands still after the last tap writes no more, and the zoom still has to move out
    and the last words still have to be read."""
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
    spoken = words_at(steps, times, device)
    said = [(second, bar(words, width, bar_height, round(width * letter_share), maximum_lines).tobytes()) for second, words in spoken]
    # Before the first words the bar already says them: a clip whose bar appears late looks like a mistake.
    empty = said[0][1] if said else bar("", width, bar_height, 20, 1).tobytes()
    encoder = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height + bar_height}",
                                "-r", str(FRAMES_PER_SECOND), "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-colorspace", "bt709",
                                "-color_primaries", "bt709", "-color_trc", "bt709", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "10",
                                "-pix_fmt", "yuv420p", output], stdin=subprocess.PIPE)
    frame = 0
    for picture, count in recording_frames(recording, max(moves[-1][0] + ZOOM_SECONDS, spoken[-1][0] + 0.5 if spoken else 0)):
        drawn_view, drawn_pointer, shown, drawn = None, None, None, b""
        for _ in range(count):
            second = frame / FRAMES_PER_SECOND
            view, place, click = view_at(second, moves), pointer_at(second, times), click_at(second, times)
            box = shown_box(view, times, picture)
            if view != drawn_view:
                shown = picture.resize((width, height), Image.BICUBIC, box=box)
                drawn_view, drawn_pointer, drawn = view, None, shown.tobytes()
            if place and (place, click) != drawn_pointer:
                with_pointer = shown.copy()
                draw_pointer(with_pointer, place, click, box, picture.width / times["width"])
                drawn_pointer, drawn = (place, click), with_pointer.tobytes()
            encoder.stdin.write(drawn)
            encoder.stdin.write(next((words for start, words in reversed(said) if second >= start), empty))
            frame += 1
    encoder.stdin.close()
    return encoder.wait()


if __name__ == "__main__":
    sys.exit(main())

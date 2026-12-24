#!/usr/bin/env python3
"""Make the generated files of the Graphite Guide vault, Guide/Graphite Guide (Docs/Guide-vault-todo.md).

The guide's notes are written by hand; this script makes the files that are better made than written, so they can be
made again the same way:

- the pictures of the everyday examples: dishes seen from above for the recipes, book covers for the reading list, a
  banner for the trip and the travel journal's landscapes, drawn as flat shapes (no photo, no person);
- the covers of Start here and of Signals and Sound (`banner`), the examples' pictures in Start here's gallery,
  and the Solar Boat Team's picture icon (`icon`), an SVG;
- the slides of the example course, a PDF with an outline, drawn with the release vault's PDF writer;
- copies of files Graphite's own writers made for the release test vault (Tests/ReleaseVault): a drawing of every Pencil
  tool, a circuit drawing and a Cornell notebook, so they open for editing stroke by stroke;
- the pack list of the guides (`Sources/GraphiteUI/GuideVaultPackFiles.swift`), with `--pack-revision <commit>`: every
  file of each device's guide (`Guide/Built`, made by scripts/build-device-guides.py), its name, size and SHA-256 at that
  commit, for the in-app Guide's download, and the earlier files: each path
  and SHA-256 that a revision pinned before had and this one does not, so the Guide can tell its own unchanged files in
  a reader's copy from the reader's edits when it brings the copy up to date (Docs/Guide-vault-todo.md, section 7).

The screenshots of the app in `Attachments/Screenshots/` are taken from the simulators and the Mac app, not drawn here.

The output is the same on every run: nothing depends on when it runs.

With `--pack-revision` it also lists the lessons' clips that are older than what they show, to be recorded again with the
packs (scripts/guide-videos.py).

Usage:
  python3 scripts/make-guide-vault.py
  python3 scripts/make-guide-vault.py --pack-revision <commit on main that holds the vault>
  python3 scripts/make-guide-vault.py --pack-checkout    the guides as they are now, to test them before they are committed
"""
import argparse
import hashlib
import importlib.util
import math
import os
import re
import shutil
import subprocess
import sys

REPOSITORY_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GUIDE_FOLDER = "Guide/Graphite Guide"
VAULT_ROOT = os.path.join(REPOSITORY_ROOT, GUIDE_FOLDER)
RELEASE_VAULT = os.path.join(REPOSITORY_ROOT, "Tests", "ReleaseVault")
PACK_DEFINITION = os.path.join(REPOSITORY_ROOT, "Sources", "GraphiteUI", "GuideVaultPackFiles.swift")
PACK_EARLIER_FILES = os.path.join(REPOSITORY_ROOT, "Sources", "GraphiteUI", "GuideVaultPackEarlierFiles.swift")
# Where the list was until 2026-12-22, for the revisions pinned before.
EARLIER_PACK_DEFINITION = os.path.join(REPOSITORY_ROOT, "Sources", "GraphiteUI", "GuideVaultPack.swift")
BUILT_FOLDER = "Guide/Built"
DEVICE_FOLDERS = {"iPhone": "iPhone", "iPad": "iPad", "mac": "Mac", "iPhoneDuo": "iPhone Duo"}
MAXIMUM_VAULT_BYTES = 5 * 1_048_576


def load_script(name):
    """Another script of this folder as a module: their names hold hyphens, which `import` does not take."""
    specification = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(REPOSITORY_ROOT, "scripts", f"{name}.py"))
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


def load_release_vault_script():
    """The release vault's script, for its PNG and PDF writers, pointed at this vault."""
    module = load_script("make-release-vault")
    module.VAULT_ROOT = VAULT_ROOT
    return module


RELEASE = load_release_vault_script()


def write_file(relative_path, contents):
    location = os.path.join(VAULT_ROOT, relative_path)
    os.makedirs(os.path.dirname(location), exist_ok=True)
    with open(location, "wb") as handle:
        handle.write(contents)


# Flat pictures ----------------------------------------------------------------------------------------------------------

class FlatPicture:
    """Shapes painted in order over a background, each pixel sampled four times so edges are smooth."""

    def __init__(self, width, height, background):
        self.width = width
        self.height = height
        self.background = background
        self.shapes = []

    def ellipse(self, center_x, center_y, radius_x, radius_y, color):
        self.shapes.append((lambda x, y: ((x - center_x) / radius_x) ** 2 + ((y - center_y) / radius_y) ** 2 <= 1, color,
                            (center_x - radius_x, center_y - radius_y, center_x + radius_x, center_y + radius_y)))
        return self

    def circle(self, center_x, center_y, radius, color):
        return self.ellipse(center_x, center_y, radius, radius, color)

    def rectangle(self, left, top, right, bottom, color, corner_radius=0):
        def inside(x, y):
            if not (left <= x <= right and top <= y <= bottom):
                return False
            nearest_x = min(max(x, left + corner_radius), right - corner_radius)
            nearest_y = min(max(y, top + corner_radius), bottom - corner_radius)
            return (x - nearest_x) ** 2 + (y - nearest_y) ** 2 <= corner_radius ** 2
        self.shapes.append((inside, color, (left, top, right, bottom)))
        return self

    def polygon(self, points, color):
        def inside(x, y):
            crossings = False
            for index in range(len(points)):
                (first_x, first_y), (second_x, second_y) = points[index], points[index - 1]
                if (first_y > y) != (second_y > y) and x < (second_x - first_x) * (y - first_y) / (second_y - first_y) + first_x:
                    crossings = not crossings
            return crossings
        xs, ys = [point[0] for point in points], [point[1] for point in points]
        self.shapes.append((inside, color, (min(xs), min(ys), max(xs), max(ys))))
        return self

    def color_at(self, column, row):
        totals = [0, 0, 0]
        for offset_x, offset_y in ((0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)):
            x, y = column + offset_x, row + offset_y
            color = self.background(x, y) if callable(self.background) else self.background
            for inside, shape_color, (left, top, right, bottom) in self.shapes:
                if left <= x <= right and top <= y <= bottom and inside(x, y):
                    color = shape_color
            for channel in range(3):
                totals[channel] += color[channel]
        return tuple(total // 4 for total in totals)

    def png(self):
        return RELEASE.png_data(self.width, self.height, self.color_at)


TABLE = (232, 222, 206)
PLATE = (250, 249, 245)
PLATE_RIM = (226, 223, 214)


def plate(picture, center_x, center_y, radius):
    return picture.circle(center_x, center_y, radius, PLATE_RIM).circle(center_x, center_y, radius * 0.86, PLATE)


def tomato_soup():
    picture = plate(FlatPicture(480, 320, TABLE), 240, 160, 140)
    picture.circle(240, 160, 104, (196, 64, 44)).circle(240, 160, 96, (214, 82, 52))
    for x, y in ((210, 130), (262, 150), (236, 190), (280, 186), (200, 172)):
        picture.ellipse(x, y, 9, 4, (92, 140, 64))
    picture.ellipse(248, 168, 30, 14, (247, 240, 226))
    return picture.rectangle(400, 120, 420, 300, (180, 184, 190), 8).ellipse(410, 110, 22, 30, (180, 184, 190))


def lemon_cake():
    picture = plate(FlatPicture(480, 320, TABLE), 240, 160, 140)
    picture.polygon([(240, 160), (350, 110), (350, 214)], (236, 205, 120))
    picture.polygon([(240, 160), (350, 110), (350, 122), (250, 165)], (250, 246, 230))
    for x, y in ((150, 120), (170, 210), (130, 170)):
        picture.circle(x, y, 26, (246, 214, 64)).circle(x, y, 20, (250, 232, 120))
    return picture.ellipse(318, 150, 8, 5, (110, 160, 80))


def mushroom_risotto():
    picture = plate(FlatPicture(480, 320, TABLE), 240, 160, 140)
    picture.ellipse(240, 160, 100, 92, (238, 226, 190))
    for x, y in ((205, 135), (268, 140), (230, 192), (282, 190), (196, 182), (250, 116)):
        picture.ellipse(x, y, 18, 12, (150, 112, 82)).ellipse(x, y + 4, 7, 9, (214, 196, 170))
    for x, y in ((226, 158), (258, 170), (214, 112), (290, 162)):
        picture.ellipse(x, y, 6, 3, (98, 150, 72))
    return picture


def pancakes():
    picture = plate(FlatPicture(480, 320, TABLE), 240, 160, 140)
    for offset in (14, 7, 0):
        picture.circle(240 - offset, 160 - offset, 96, (204, 146, 76)).circle(240 - offset, 160 - offset, 88, (226, 176, 102))
    picture.ellipse(232, 150, 46, 30, (150, 82, 30))
    for x, y in ((196, 110), (284, 120), (270, 210), (190, 196)):
        picture.circle(x, y, 10, (70, 70, 150))
    return picture.rectangle(214, 136, 246, 160, (250, 236, 170), 4)


def book_cover(base, accent, motif):
    picture = FlatPicture(240, 360, base)
    picture.rectangle(0, 0, 16, 360, tuple(max(channel - 40, 0) for channel in base))
    picture.rectangle(40, 40, 210, 52, accent).rectangle(40, 300, 170, 310, accent)
    if motif == "waves":
        for index in range(4):
            picture.ellipse(125, 150 + index * 28, 80 - index * 10, 10, accent)
    elif motif == "sun":
        picture.circle(125, 170, 56, accent).circle(125, 170, 40, base).circle(125, 170, 24, accent)
    elif motif == "mountain":
        picture.polygon([(40, 250), (110, 120), (180, 250)], accent).polygon([(110, 250), (160, 160), (210, 250)], tuple((channel + 255) // 2 for channel in accent))
    else:
        for row in range(3):
            for column in range(3):
                picture.rectangle(56 + column * 48, 110 + row * 48, 92 + column * 48, 146 + row * 48, accent, 6)
    return picture


def trip_banner():
    def sky(x, y):
        return RELEASE.mix((126, 186, 230), (252, 222, 178), y / 260)
    picture = FlatPicture(900, 260, sky)
    picture.circle(720, 70, 40, (255, 236, 160))
    picture.polygon([(0, 260), (0, 170), (180, 120), (380, 180), (560, 130), (760, 170), (900, 140), (900, 260)], (218, 160, 120))
    for index, (left, height, color) in enumerate(((60, 70, (240, 214, 170)), (140, 90, (236, 236, 228)), (230, 60, (246, 196, 120)),
                                                    (420, 80, (240, 220, 200)), (500, 64, (230, 232, 236)), (640, 96, (248, 214, 150)))):
        top = 260 - height
        picture.rectangle(left, top, left + 70, 260, color).polygon([(left - 6, top), (left + 35, top - 26), (left + 76, top)], (196, 92, 62))
        for window in range(2):
            picture.rectangle(left + 12 + window * 30, top + 18, left + 26 + window * 30, top + 36, (90, 120, 160))
    picture.rectangle(300, 214, 400, 250, (246, 204, 64), 8).rectangle(312, 222, 332, 236, (120, 160, 200)).rectangle(344, 222, 364, 236, (120, 160, 200))
    return picture.circle(320, 252, 6, (60, 60, 60)).circle(380, 252, 6, (60, 60, 60))


# The travel journal's photos: made-up places drawn as flat landscapes, two per trip so a note's pictures can be swiped.

TRAVEL_WIDTH, TRAVEL_HEIGHT = 800, 560


def vertical(top_color, bottom_color, height=TRAVEL_HEIGHT):
    return lambda x, y: RELEASE.mix(top_color, bottom_color, min(max(y / height, 0), 1))


def alpine_lake(evening):
    sky = vertical((246, 170, 120), (250, 214, 180)) if evening else vertical((120, 180, 236), (214, 234, 250))
    picture = FlatPicture(TRAVEL_WIDTH, TRAVEL_HEIGHT, sky)
    picture.circle(620, 120, 46, (255, 226, 150) if evening else (255, 246, 200))
    picture.polygon([(0, 360), (170, 140), (300, 300), (430, 110), (620, 330), (800, 200), (800, 400), (0, 400)], (110, 124, 150))
    picture.polygon([(170, 140), (215, 196), (130, 196)], (250, 250, 252)).polygon([(430, 110), (480, 172), (380, 172)], (250, 250, 252))
    picture.polygon([(0, 380), (800, 360), (800, 400), (0, 400)], (70, 120, 80))
    picture.rectangle(0, 400, 800, 560, (70, 140, 170) if not evening else (150, 120, 150))
    for left in (60, 120, 690, 740):
        picture.polygon([(left, 400), (left + 22, 330), (left + 44, 400)], (40, 90, 60))
    if evening:
        picture.rectangle(330, 440, 450, 452, (90, 70, 60), 4).polygon([(340, 440), (390, 400), (390, 440)], (246, 240, 230))
    return picture


def coast(boats):
    picture = FlatPicture(TRAVEL_WIDTH, TRAVEL_HEIGHT, vertical((140, 200, 240), (220, 238, 250)))
    picture.circle(150, 110, 40, (255, 240, 180))
    picture.rectangle(0, 300, 800, 560, (40, 130, 180))
    picture.polygon([(480, 300), (560, 210), (680, 190), (800, 230), (800, 560), (600, 560)], (220, 196, 150))
    picture.polygon([(0, 470), (800, 440), (800, 560), (0, 560)], (240, 220, 170))
    if boats:
        for left in (140, 300):
            picture.polygon([(left, 360), (left + 90, 360), (left + 76, 384), (left + 14, 384)], (250, 250, 250))
            picture.polygon([(left + 44, 356), (left + 44, 290), (left + 84, 356)], (230, 90, 70))
    else:
        picture.rectangle(640, 150, 660, 210, (250, 250, 250)).polygon([(632, 150), (650, 128), (668, 150)], (200, 70, 60))
        picture.circle(220, 500, 30, (236, 90, 80)).rectangle(218, 470, 222, 540, (120, 90, 60))
    return picture


def old_town(night):
    sky = vertical((40, 50, 100), (110, 90, 150)) if night else vertical((150, 196, 236), (236, 232, 220))
    picture = FlatPicture(TRAVEL_WIDTH, TRAVEL_HEIGHT, sky)
    if night:
        picture.circle(640, 100, 30, (250, 246, 220))
    colors = ((232, 190, 140), (214, 120, 100), (240, 220, 170), (180, 150, 200), (236, 200, 120), (200, 220, 200))
    for index, color in enumerate(colors):
        left = index * 134
        top = 210 + (index % 3) * 40
        picture.rectangle(left, top, left + 130, 470, color).polygon([(left - 4, top), (left + 65, top - 50), (left + 134, top)], (170, 80, 60))
        for row in range(2):
            for column in range(2):
                window = (255, 214, 120) if night else (90, 120, 160)
                picture.rectangle(left + 20 + column * 56, top + 40 + row * 80, left + 54 + column * 56, top + 90 + row * 80, window)
    picture.rectangle(0, 470, 800, 560, (150, 140, 130))
    return picture


# The dashboards' covers: wide, so the reading view can crop them to any window, and mostly flat, so they stay small.

COVER_WIDTH, COVER_HEIGHT = 1200, 300


def left_to_right(colors):
    """A background that runs through `colors` from the left edge to the right one."""
    def background(x, y):
        position = min(max(x / COVER_WIDTH, 0), 1) * (len(colors) - 1)
        index = min(int(position), len(colors) - 2)
        return RELEASE.mix(colors[index], colors[index + 1], position - index)
    return background


def wave(picture, middle, amplitude, wavelength, half_thickness, color, phase=0.0):
    """A sine curve drawn as a band across the whole picture."""
    def inside(x, y):
        return abs(y - (middle + amplitude * math.sin(2 * math.pi * x / wavelength + phase))) <= half_thickness
    picture.shapes.append((inside, color, (0, middle - amplitude - half_thickness, picture.width, middle + amplitude + half_thickness)))
    return picture


def signals_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(36, 52, 112), (98, 62, 140), (214, 96, 104)]))
    wave(picture, 150, 46, 300, 5, (236, 226, 250))
    wave(picture, 150, 22, 150, 3, (180, 168, 222), phase=1.3)
    for index in range(9):
        picture.circle(90 + index * 128, 236, 6, (236, 226, 250))
    return picture


def solar_boat_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(250, 206, 150), (150, 196, 222), (70, 128, 186)]))
    picture.circle(250, 118, 54, (255, 238, 176))
    picture.rectangle(0, 214, COVER_WIDTH, COVER_HEIGHT, (40, 96, 150))
    wave(picture, 214, 6, 120, 5, (40, 96, 150))
    wave(picture, 256, 5, 160, 3, (90, 150, 196), phase=0.8)
    picture.polygon([(620, 196), (840, 196), (812, 222), (648, 222)], (246, 246, 242))
    picture.rectangle(668, 168, 792, 196, (30, 46, 80), 4)
    for panel in range(4):
        picture.rectangle(674 + panel * 30, 172, 700 + panel * 30, 192, (64, 112, 190), 2)
    return picture


def balcony_garden_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(246, 236, 214), (214, 232, 196), (150, 196, 150)]))
    picture.rectangle(0, 250, COVER_WIDTH, COVER_HEIGHT, (196, 176, 150))
    for left, leaf_color, fruit_color in ((180, (84, 146, 84), (220, 70, 56)), (520, (64, 128, 76), None), (860, (96, 156, 92), (236, 186, 60))):
        for offset_x, offset_y in ((-30, -10), (30, -10), (0, -44), (-24, -74), (24, -74)):
            picture.ellipse(left + 60 + offset_x, 170 + offset_y, 26, 16, leaf_color)
        if fruit_color:
            picture.circle(left + 40, 186, 11, fruit_color).circle(left + 84, 150, 10, fruit_color)
        picture.polygon([(left, 206), (left + 120, 206), (left + 106, 266), (left + 14, 266)], (196, 108, 72))
        picture.rectangle(left - 6, 198, left + 126, 212, (176, 92, 60), 3)
    return picture


def campus_courier_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(236, 228, 214), (246, 240, 228), (214, 202, 184)]))
    ink, rule, photo = (48, 44, 40), (150, 140, 128), (120, 142, 168)
    for left, tilt in ((330, 0), (640, 0)):
        page_left = left + tilt
        picture.rectangle(page_left, 38, page_left + 250, 300, (252, 250, 245))
        picture.rectangle(page_left + 20, 58, page_left + 230, 82, ink, 3)
        picture.rectangle(page_left + 20, 92, page_left + 230, 95, rule)
        picture.rectangle(page_left + 20, 108, page_left + 120, 190, photo, 3)
        for line in range(7):
            picture.rectangle(page_left + 132, 110 + line * 12, page_left + 230, 115 + line * 12, rule, 2)
        for column in range(3):
            for line in range(7):
                picture.rectangle(page_left + 20 + column * 72, 206 + line * 12, page_left + 82 + column * 72, 211 + line * 12, rule, 2)
    # A camera for the photographers, a page of notes for the writers.
    picture.rectangle(168, 132, 210, 150, (214, 96, 72), 4).rectangle(130, 144, 270, 236, (214, 96, 72), 12)
    picture.circle(200, 190, 34, (252, 236, 220)).circle(200, 190, 22, (60, 56, 52)).circle(192, 182, 6, (200, 196, 190))
    picture.rectangle(940, 110, 1060, 250, (70, 96, 140), 10)
    for line in range(5):
        picture.rectangle(960, 134 + line * 22, 1040, 142 + line * 22, (226, 232, 242), 3)
    return picture


def guide_cover():
    """A page of a notebook with writing, and three linked notes: the start page's cover."""
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(30, 58, 104), (52, 104, 158), (112, 170, 200)]))
    wave(picture, 262, 10, 420, 26, (40, 84, 138))
    paper, ink, accent = (252, 250, 244), (44, 70, 120), (232, 146, 66)
    picture.rectangle(410, 44, 640, 300, paper, 10)
    picture.rectangle(434, 66, 560, 80, ink, 5)
    for line in range(6):
        picture.rectangle(434, 104 + line * 30, 616, 106 + line * 30, (206, 214, 226))
    wave(picture, 122, 9, 34, 2, ink)
    picture.shapes[-1] = clipped(picture.shapes[-1], 434, 590)
    wave(picture, 182, 9, 28, 2, accent)
    picture.shapes[-1] = clipped(picture.shapes[-1], 434, 540)
    # A pencil resting at the end of the written line.
    picture.polygon([(546, 184), (560, 160), (572, 170)], (240, 214, 176)).polygon([(560, 160), (672, 40), (684, 50), (572, 170)], accent)
    picture.polygon([(672, 40), (686, 26), (698, 36), (684, 50)], (238, 232, 224))
    for first, second in (((760, 96), (868, 168)), ((868, 168), (756, 226)), ((760, 96), (756, 226))):
        line_x, line_y = second[0] - first[0], second[1] - first[1]
        length = math.hypot(line_x, line_y)
        across_x, across_y = -line_y / length * 2.5, line_x / length * 2.5
        picture.polygon([(first[0] + across_x, first[1] + across_y), (second[0] + across_x, second[1] + across_y),
                         (second[0] - across_x, second[1] - across_y), (first[0] - across_x, first[1] - across_y)], (214, 230, 240))
    picture.circle(760, 96, 22, (250, 206, 110)).circle(868, 168, 28, (240, 130, 110)).circle(756, 226, 18, (150, 214, 176))
    return picture


def clipped(shape, left, right):
    """`shape` between two columns only."""
    inside, color, (_, top, _, bottom) = shape
    return (inside, color, (left, top, right, bottom))


def recipes_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(238, 226, 206), (232, 214, 190), (222, 198, 170)]))
    for center_x, food, topping in ((350, (240, 206, 96), (252, 246, 224)), (600, (214, 84, 56), (250, 236, 220)), (850, (206, 152, 92), (92, 142, 82))):
        picture.circle(center_x, 150, 112, PLATE_RIM).circle(center_x, 150, 102, PLATE).circle(center_x, 150, 74, food)
        for offset_x, offset_y in ((-26, -20), (24, -28), (4, 26), (-34, 24), (36, 16)):
            picture.circle(center_x + offset_x, 150 + offset_y, 9, topping)
    for left in (468, 718):
        picture.rectangle(left, 62, left + 12, 238, (176, 178, 184), 6)
    return picture


def travels_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(252, 214, 170), (246, 178, 150), (176, 150, 190)]))
    picture.circle(690, 118, 44, (255, 242, 206))
    picture.polygon([(180, 230), (400, 70), (600, 230)], (120, 116, 156)).polygon([(420, 230), (560, 120), (740, 230)], (96, 98, 142))
    picture.polygon([(352, 105), (400, 70), (444, 105), (420, 116), (400, 102), (376, 118)], (250, 246, 244))
    picture.rectangle(0, 226, COVER_WIDTH, COVER_HEIGHT, (74, 112, 156))
    wave(picture, 226, 5, 130, 4, (74, 112, 156))
    wave(picture, 262, 4, 170, 2, (140, 176, 206), phase=0.6)
    picture.polygon([(770, 238), (872, 238), (852, 258), (788, 258)], (250, 246, 240))
    picture.polygon([(818, 138), (818, 230), (872, 230)], (232, 104, 84)).polygon([(812, 156), (812, 230), (778, 230)], (250, 246, 240))
    return picture


def bakery_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(250, 232, 214), (246, 214, 196), (236, 190, 176)]))
    picture.rectangle(0, 238, COVER_WIDTH, COVER_HEIGHT, (168, 112, 80))
    crust, crumb = (196, 128, 66), (236, 186, 116)
    for center_x in (360, 850):
        picture.ellipse(center_x, 196, 104, 52, crust)
        for offset in (-48, 0, 48):
            picture.polygon([(center_x + offset - 16, 166), (center_x + offset - 4, 160), (center_x + offset + 16, 206), (center_x + offset + 4, 212)], crumb)
    # A cake on its stand between the loaves.
    picture.rectangle(590, 206, 614, 238, (244, 244, 240)).rectangle(492, 196, 712, 208, (244, 244, 240), 6)
    picture.rectangle(520, 122, 684, 196, (250, 240, 226), 8).rectangle(520, 152, 684, 166, (214, 96, 104))
    picture.rectangle(520, 112, 684, 134, (232, 130, 140), 10)
    for berry in range(4):
        picture.circle(546 + berry * 38, 106, 11, (196, 48, 62))
    return picture


def budget_cover():
    picture = FlatPicture(COVER_WIDTH, COVER_HEIGHT, left_to_right([(214, 236, 224), (170, 214, 200), (112, 170, 166)]))
    picture.rectangle(0, 256, COVER_WIDTH, COVER_HEIGHT, (64, 116, 116))
    for position, (height, color) in enumerate(((72, (96, 156, 150)), (104, (240, 184, 84)), (88, (96, 156, 150)), (142, (232, 116, 92)), (176, (44, 92, 100)))):
        picture.rectangle(346 + position * 70, 256 - height, 394 + position * 70, 256, color, 6)
    for coin in range(5):
        picture.ellipse(800, 246 - coin * 20, 58, 17, (206, 150, 52)).ellipse(800, 240 - coin * 20, 58, 17, (250, 208, 104))
    return picture


SOLAR_BOAT_ICON = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
  <circle cx="44" cy="18" r="10" fill="#f5b83d"/>
  <rect x="14" y="26" width="30" height="10" rx="2" fill="#24406e"/>
  <rect x="17" y="28" width="7" height="6" fill="#4f86d0"/>
  <rect x="26" y="28" width="7" height="6" fill="#4f86d0"/>
  <rect x="35" y="28" width="7" height="6" fill="#4f86d0"/>
  <polygon points="6,38 58,38 50,48 14,48" fill="#e8eef4" stroke="#24406e" stroke-width="2"/>
  <path d="M4 54 Q 12 50 20 54 T 36 54 T 52 54 T 60 54" fill="none" stroke="#3a7dc0" stroke-width="3" stroke-linecap="round"/>
</svg>
"""


PICTURES = {
    "Attachments/Tomato soup.png": tomato_soup,
    "Attachments/Lemon cake.png": lemon_cake,
    "Attachments/Mushroom risotto.png": mushroom_risotto,
    "Attachments/Pancakes.png": pancakes,
    "Attachments/Cover - The Quiet Harbour.png": lambda: book_cover((38, 70, 110), (230, 214, 170), "waves"),
    "Attachments/Cover - A Year of Bread.png": lambda: book_cover((196, 120, 60), (252, 240, 214), "sun"),
    "Attachments/Cover - Maps of Small Places.png": lambda: book_cover((54, 110, 84), (232, 236, 220), "mountain"),
    "Attachments/Cover - The Patient Gardener.png": lambda: book_cover((120, 60, 96), (246, 214, 230), "squares"),
    "Attachments/Lisbon weekend.png": trip_banner,
    "Attachments/Travels - Lake Varn, morning.png": lambda: alpine_lake(False),
    "Attachments/Travels - Lake Varn, evening.png": lambda: alpine_lake(True),
    "Attachments/Travels - Salt Bay, harbour.png": lambda: coast(True),
    "Attachments/Travels - Salt Bay, lighthouse.png": lambda: coast(False),
    "Attachments/Travels - Old Brennick, by day.png": lambda: old_town(False),
    "Attachments/Travels - Old Brennick, by night.png": lambda: old_town(True),
    "Attachments/Cover - Signals and Sound.png": signals_cover,
    "Attachments/Cover - Solar Boat Team.png": solar_boat_cover,
    "Attachments/Cover - Balcony Garden.png": balcony_garden_cover,
    "Attachments/Cover - Campus Courier.png": campus_courier_cover,
    "Attachments/Cover - Graphite Guide.png": guide_cover,
    "Attachments/Cover - Recipes.png": recipes_cover,
    "Attachments/Cover - Travel journal.png": travels_cover,
    "Attachments/Cover - Crumb and Co.png": bakery_cover,
    "Attachments/Cover - Budget 2026.png": budget_cover,
}


# The course's slides ----------------------------------------------------------------------------------------------------

COURSE_SLIDES = [
    ("Everyday Electronics, week 1", ["Voltage pushes, current flows, resistance holds back.", "Ohm's law: V = I x R.",
                                      "Power is what you pay for: P = V x I.", "Today: a torch, a phone charger, a kettle."]),
    ("Voltage, current, resistance", ["Voltage is measured in volts (V).", "Current is measured in amperes (A).",
                                      "Resistance is measured in ohms.", "Double the voltage, double the current."]),
    ("Series and parallel", ["In series, resistances add up.", "In parallel, the current takes every path.",
                             "Lamps in a house are in parallel.", "One broken bulb leaves the others on."]),
    ("Capacitors", ["A capacitor stores charge between two plates.", "It is measured in farads (F).",
                    "With a resistor it fills in about R x C seconds.", "That is the RC time constant."]),
    ("Exercise", ["A kettle draws 8.7 A from 230 V.", "What is its power?", "How long to use 1 kWh?",
                  "Bring your answer to week 2."]),
]


def write_course_slides():
    pages = []
    for slide_number, (slide_title, bullets) in enumerate(COURSE_SLIDES, start=1):
        lines = [(30, 60, 520, slide_title)] + [(20, 80, 430 - index * 52, "- " + bullet) for index, bullet in enumerate(bullets)]
        lines.append((10, 690, 30, f"Everyday Electronics - slide {slide_number}"))
        pages.append((792, 612, RELEASE.text_page_content(lines), ""))
    RELEASE.write_pdf("6 Everyday examples/Everyday Electronics/Week 1 slides.pdf", "Everyday Electronics, week 1", pages,
                      outline_titles=[title for title, _ in COURSE_SLIDES])


# Files made by Graphite's own writers ----------------------------------------------------------------------------------

COPIED_FROM_RELEASE_VAULT = {
    "Drawings/Every tool.png": "Attachments/Every Pencil tool.png",
    "Drawings/Circuit drawing.png": "Attachments/Circuit drawing.png",
    "Notebooks/Papers/Cornell.pdf": "6 Everyday examples/Everyday Electronics/Week 1 notebook.pdf",
}


def copy_graphite_files():
    for source, destination in COPIED_FROM_RELEASE_VAULT.items():
        location = os.path.join(VAULT_ROOT, destination)
        os.makedirs(os.path.dirname(location), exist_ok=True)
        shutil.copyfile(os.path.join(RELEASE_VAULT, source), location)


# The pack list ----------------------------------------------------------------------------------------------------------

def files_at(revision, folder):
    """Every file of `folder` at `revision`, hidden settings included: its path in the folder and its bytes."""
    listing = subprocess.run(["git", "-C", REPOSITORY_ROOT, "ls-tree", "-r", "-z", "--name-only", revision, "--", folder],
                             capture_output=True, check=True).stdout.decode("utf-8").split("\0")
    paths = sorted(path for path in listing if path)
    requests = "".join(f"{revision}:{path}\n" for path in paths).encode("utf-8")
    contents = subprocess.run(["git", "-C", REPOSITORY_ROOT, "cat-file", "--batch"], input=requests, capture_output=True, check=True).stdout
    files, position = [], 0
    for path in paths:
        header_end = contents.index(b"\n", position)
        byte_count = int(contents[position:header_end].split()[-1])
        files.append((path[len(folder) + 1:], contents[header_end + 1:header_end + 1 + byte_count]))
        position = header_end + 2 + byte_count
    return files


def files_in_checkout(folder):
    files = []
    for current, _, names in os.walk(os.path.join(REPOSITORY_ROOT, folder)):
        for name in names:
            location = os.path.join(current, name)
            if name != ".DS_Store":
                with open(location, "rb") as handle:
                    files.append((os.path.relpath(location, os.path.join(REPOSITORY_ROOT, folder)), handle.read()))
    return sorted(files)


def pinned_revisions():
    """Every revision the pack was pinned at in the history of the checkout, the one written now included."""
    definitions = [os.path.relpath(path, REPOSITORY_ROOT) for path in (PACK_DEFINITION, EARLIER_PACK_DEFINITION)]
    history = subprocess.run(["git", "-C", REPOSITORY_ROOT, "log", "--format=", "-p", "--"] + definitions, capture_output=True, check=True, text=True).stdout
    current = open(PACK_DEFINITION, encoding="utf-8").read()
    return set(re.findall(r'static let revision = "([0-9a-f]{40})"', history + current))


def earlier_files(revision, current_guides):
    """(name, contents) of each path and version that a guide pinned earlier had and the same device's guide does not have now."""
    current = {device: {(name, hashlib.sha256(contents).hexdigest()) for name, contents in files} for device, files in current_guides.items()}
    earlier = {}
    for earlier_revision in sorted(pinned_revisions() - {revision}):
        resolves = subprocess.run(["git", "-C", REPOSITORY_ROOT, "cat-file", "-e", earlier_revision + "^{commit}"], capture_output=True).returncode == 0
        if not resolves:
            continue
        guides = {device: files_at(earlier_revision, f"{BUILT_FOLDER}/{folder}") for device, folder in DEVICE_FOLDERS.items()}
        if not any(guides.values()):
            # The one guide for every device, until 2026-12-23: any device's copy can be of it.
            guides = dict.fromkeys(DEVICE_FOLDERS, files_at(earlier_revision, GUIDE_FOLDER))
        for device, files in guides.items():
            for name, contents in files:
                key = (name, hashlib.sha256(contents).hexdigest())
                if key not in current[device]:
                    earlier[key] = contents
    return sorted((name, contents) for (name, _), contents in earlier.items())


def pack_lines(files, indentation):
    return "".join(f'{indentation}AddOnFile(name: "{name}", byteCount: {len(contents)},\n{indentation}          sha256: "{hashlib.sha256(contents).hexdigest()}"),\n'
                   for name, contents in files)


def earlier_lines(files, indentation):
    """Each path once, with a line for every version it had: a path has many, and the list grows with each pin."""
    versions = {}
    for name, contents in files:
        versions.setdefault(name, []).append(f'{indentation}    ({len(contents)}, "{hashlib.sha256(contents).hexdigest()}")')
    return "".join(f'{indentation}GuideVaultEarlierFile(name: "{name}", versions: [\n' + ",\n".join(lines) + "]),\n" for name, lines in versions.items())


def write_list(path, list_name, element, lines, revision=None):
    definition = open(path, encoding="utf-8").read()
    if revision:
        definition = re.sub(r'static let revision = "[0-9a-f]{40}"', f'static let revision = "{revision}"', definition)
    definition = re.sub(rf"(static let {list_name}: \[{element}\] = \[\n)(?:.*?\n)??(    \]\n)",
                        lambda match: match.group(1) + lines + match.group(2), definition, count=1, flags=re.DOTALL)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(definition)


def write_pack_list(revision, from_checkout):
    guides = {device: files_in_checkout(f"{BUILT_FOLDER}/{folder}") if from_checkout else files_at(revision, f"{BUILT_FOLDER}/{folder}")
              for device, folder in DEVICE_FOLDERS.items()}
    devices_by_file = {}
    for device, files in guides.items():
        for file in files:
            devices_by_file.setdefault(file, []).append(device)
    groups = {}
    for file, devices in sorted(devices_by_file.items()):
        groups.setdefault(tuple(devices), []).append(file)
    earlier = earlier_files(revision, guides)
    group_lines = "".join(f"        GuideVaultFileGroup(devices: [{', '.join('.' + device for device in devices)}], files: [\n"
                          + pack_lines(files, " " * 12) + "        ]),\n" for devices, files in sorted(groups.items(), key=lambda group: -len(group[0])))
    write_list(PACK_DEFINITION, "fileGroups", "GuideVaultFileGroup", group_lines, revision)
    write_list(PACK_EARLIER_FILES, "filesPinnedBefore", "GuideVaultEarlierFile", earlier_lines(earlier, " " * 8))
    for device, files in guides.items():
        print(f"{DEVICE_FOLDERS[device]}: {len(files)} files, {sum(len(contents) for _, contents in files) / 1_048_576:.2f} MB")
    print(f"{os.path.relpath(PACK_DEFINITION, REPOSITORY_ROOT)}: {len(devices_by_file)} different files "
          f"{'in the checkout' if from_checkout else 'at ' + revision[:10]}, {len(earlier)} earlier versions")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--pack-revision", metavar="COMMIT", help="write the pack list of the vault as it is at this commit, and nothing else")
    parser.add_argument("--pack-checkout", action="store_true", help="write the pack list of the guides in the checkout, keeping the revision")
    arguments = parser.parse_args()
    if arguments.pack_checkout:
        write_pack_list(re.search(r'static let revision = "([0-9a-f]{40})"', open(PACK_DEFINITION, encoding="utf-8").read()).group(1), from_checkout=True)
        return 0
    if arguments.pack_revision:
        revision = subprocess.run(["git", "-C", REPOSITORY_ROOT, "rev-parse", arguments.pack_revision], capture_output=True, check=True,
                                  text=True).stdout.strip()
        write_pack_list(revision, from_checkout=False)
        load_script("guide-videos").print_clips_to_record_again()
        return 0
    for relative_path, make_picture in PICTURES.items():
        write_file(relative_path, make_picture().png())
    write_file("Attachments/Solar boat.svg", SOLAR_BOAT_ICON.encode("utf-8"))
    write_course_slides()
    copy_graphite_files()
    total_bytes = sum(os.path.getsize(os.path.join(folder, name)) for folder, _, names in os.walk(VAULT_ROOT) for name in names)
    print(f"{GUIDE_FOLDER}: {total_bytes / 1_048_576:.2f} MB")
    return 0 if total_bytes < MAXIMUM_VAULT_BYTES else 1


if __name__ == "__main__":
    sys.exit(main())

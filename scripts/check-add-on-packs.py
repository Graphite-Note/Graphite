#!/usr/bin/env python3
"""Check that every add-on pack the app downloads matches the files at its pinned revision.

An add-on pack (`AddOnPack`) lists each file's name, size and SHA-256 and the commit it is
downloaded from. This script reads each pack definition in Sources, takes the files from that
commit with `git show`, and fails when a file is missing or its size or hash differ, so a
build can never ask for files that do not exist or no longer match.

The welcome tour's iPad and iPhone pictures also come with the app (Docs/App-size-todo.md, section 2),
as an On-Demand Resources tag among the app target's initial install tags; the Mac downloads its own, so
that they can be removed. The script checks that Graphite.xcodeproj takes exactly the iPad and iPhone
files, each for iOS only and with the pack's tag, no Mac file, and the tag known to the project and named
in ON_DEMAND_RESOURCES_INITIAL_INSTALL_TAGS.

The Graphite Guide vaults (`GuideVaultPack`), one for each device, are a download only, so only their files at their
revision are checked, each in the folder of every device it is listed for.

Usage:
  python3 scripts/check-add-on-packs.py
"""
import hashlib
import os
import re
import subprocess
import sys
import urllib.parse

REPOSITORY_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACK_DEFINITIONS = ["Sources/GraphiteUI/WelcomeTourScreenshotPack.swift", "Sources/GraphiteUI/GuideVaultPackFiles.swift"]
GUIDE_FOLDER = "Guide/Built"
GUIDE_DEVICE_FOLDERS = {"iPhone": "iPhone", "iPad": "iPad", "mac": "Mac", "iPhoneDuo": "iPhone Duo"}
FILE_PATTERN = re.compile(r'AddOnFile\(name: "([^"]+)", byteCount: (\d+),\s*sha256: "([0-9a-f]{64})"\)')
PROJECT_PATH = "Graphite.xcodeproj/project.pbxproj"
BUILD_FILE_PATTERN = re.compile(r'/\* (\S+\.jpg) in Resources \*/ = \{isa = PBXBuildFile; [^\n]*?platformFilters = \((\w+), \);(?: settings = \{ASSET_TAGS = \((\w+), \); \};)? \};')


def check_project_resources(definition_path):
    """The iOS pack's files in the app target, in its tag; the Mac's are downloaded and not in the project."""
    text = open(os.path.join(REPOSITORY_ROOT, definition_path), encoding="utf-8").read()
    tag = re.search(r'static let onDemandResourcesTag = "(\w+)"', text).group(1)
    project = open(os.path.join(REPOSITORY_ROOT, PROJECT_PATH), encoding="utf-8").read()
    in_project = {name: (platform, file_tag) for name, platform, file_tag in BUILD_FILE_PATTERN.findall(project)}
    touch_section, mac_section = text.split("private static let macFiles", 1)
    expected = {name: ("ios", tag) for name, _, _ in FILE_PATTERN.findall(touch_section)}
    mac_names = {name for name, _, _ in FILE_PATTERN.findall(mac_section)}
    problems = [f"{name} is in the project as {in_project.get(name)}, not as {platform} {tag_name}"
                for name, (platform, tag_name) in sorted(expected.items()) if in_project.get(name) != (platform, tag_name)]
    problems += [f"{name} is a resource of the project but the Mac downloads it, so it can be removed"
                 for name in sorted(set(in_project) & mac_names)]
    problems += [f"{name} is a resource of the project but not a file of the pack"
                 for name in sorted(set(in_project) - set(expected) - mac_names)]
    if not re.search(r"knownAssetTags = \(\s*" + tag + r",\s*\);", project):
        problems.append(f"the project does not know the tag {tag}")
    if project.count(f'"ON_DEMAND_RESOURCES_INITIAL_INSTALL_TAGS[sdk=iphone*]" = {tag};') != 2:
        problems.append(f"{tag} is not an initial install tag of the app target's Debug and Release configurations")
    print(f"{PROJECT_PATH}: {len(expected)} files of the pack as resources, tag {tag}, {len(problems)} problems")
    return problems


def check_files(revision, files):
    """What is wrong with (path, byte count, SHA-256) of each file at `revision`, all read from one git process."""
    requests = "".join(f"{revision}:{path}\n" for path, _, _ in files).encode("utf-8")
    output = subprocess.run(["git", "-C", REPOSITORY_ROOT, "cat-file", "--batch"], input=requests, capture_output=True, check=True).stdout
    problems, position = [], 0
    for path, byte_count, sha256 in files:
        header_end = output.index(b"\n", position)
        header = output[position:header_end]
        position = header_end + 1
        if header.endswith(b" missing"):
            problems.append(f"{path} is not in {revision[:10]}")
            continue
        length = int(header.split()[-1])
        contents = output[position:position + length]
        position += length + 1
        if length != int(byte_count) or hashlib.sha256(contents).hexdigest() != sha256:
            problems.append(f"{path} at {revision[:10]} does not match its size or SHA-256")
    return problems


def check_guides(definition_path):
    text = open(os.path.join(REPOSITORY_ROOT, definition_path), encoding="utf-8").read()
    revision = re.search(r'static let revision = "([0-9a-f]{40})"', text).group(1)
    files = []
    for devices, group in re.findall(r"GuideVaultFileGroup\(devices: \[([^\]]+)\], files: \[\n(.*?)\n        \]\)", text, flags=re.DOTALL):
        for device in re.findall(r"\w+", devices):
            files += [(f"{GUIDE_FOLDER}/{GUIDE_DEVICE_FOLDERS[device]}/{name}", byte_count, sha256) for name, byte_count, sha256 in FILE_PATTERN.findall(group)]
    problems = check_files(revision, files)
    if not files:
        problems.append(f"{definition_path} lists no file")
    print(f"{definition_path}: {len(files)} files of {len(GUIDE_DEVICE_FOLDERS)} guides at {revision[:10]}, {len(problems)} problems")
    return problems


def check(definition_path):
    text = open(os.path.join(REPOSITORY_ROOT, definition_path), encoding="utf-8").read()
    revision = re.search(r'static let revision = "([0-9a-f]{40})"', text).group(1)
    # The address's folder, with its spaces as the repository names them (`Guide/Graphite%20Guide`).
    folder = urllib.parse.unquote(re.search(r'/\\\(revision\)/([^"]+)"\)', text).group(1))
    files = FILE_PATTERN.findall(text)
    problems = check_files(revision, [(f"{folder}/{name}", byte_count, sha256) for name, byte_count, sha256 in files])
    print(f"{definition_path}: {len(files)} files at {revision[:10]}, {len(problems)} problems")
    return problems


def main():
    problems = check(PACK_DEFINITIONS[0]) + check_guides(PACK_DEFINITIONS[1])
    problems += check_project_resources(PACK_DEFINITIONS[0])
    for problem in problems:
        print("  " + problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())

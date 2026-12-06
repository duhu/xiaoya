#!/usr/bin/env python3
"""Assemble a relocatable GStreamer runtime for the standalone UxPlay helper."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess


PLUGINS = """
    app audioconvert audioresample audioparsers autodetect coreelements
    applemedia imagefreeze jpeg level libav opengl osxaudio osxvideo
    playback typefindfunctions videoconvertscale videofilter videoparsersbad volume
""".split()
SYSTEM_PREFIXES = ("/usr/lib/", "/System/Library/")


def run(*command):
    return subprocess.check_output(command, text=True)


def dependency_paths(binary):
    for architecture in ("arm64", "x86_64"):
        lines = run("otool", "-arch", architecture, "-L", binary).splitlines()[1:]
        for line in lines:
            path = line.strip().split(" (compatibility version", 1)[0]
            if not path.startswith(SYSTEM_PREFIXES):
                yield path


def rpaths(binary):
    for architecture in ("arm64", "x86_64"):
        commands = run("otool", "-arch", architecture, "-l", binary).splitlines()
        for i, line in enumerate(commands):
            if line.strip() == "cmd LC_RPATH":
                yield commands[i + 2].strip().removeprefix("path ").rsplit(" (offset", 1)[0]


def unique_file(directory, pattern):
    matches = sorted(directory.glob(pattern))
    if len(matches) != 1:
        raise ValueError(f"Expected one match for {pattern!r} in {directory}, got {matches}")
    return matches[0]


def assemble(uxplay, runtime, libplist, contents):
    library_directory = Path("Frameworks/AirPlay")
    scanner = unique_file(runtime, "*/Payload/libexec/gstreamer-1.0/gst-plugin-scanner")
    files = {
        Path("Helpers/uxplay"): uxplay,
        Path("Helpers/gst-plugin-scanner"): scanner,
    }
    for plugin in PLUGINS:
        name = f"libgst{plugin}.dylib"
        files[library_directory / "plugins" / name] = unique_file(
            runtime, f"*/Payload/lib/gstreamer-1.0/{name}"
        )

    # Resolve each architecture's direct dependencies. The SDK's symlinks are
    # dereferenced while copying so the app never points into the build tree.
    pending = list(files)
    rewrites = {}
    while pending:
        destination = pending.pop()
        binary = files[destination]
        changes = {}
        for path in sorted(set(dependency_paths(binary))):
            name = Path(path).name
            if name == destination.name:
                continue  # LC_ID_DYLIB is also listed by otool -L.
            dependency = library_directory / name
            if dependency not in files:
                files[dependency] = (
                    libplist if name == libplist.name
                    else unique_file(runtime, f"*/Payload/lib/{name}")
                )
                pending.append(dependency)
            changes[path] = "@loader_path/" + os.path.relpath(dependency, destination.parent)
        rewrites[destination] = changes

    for destination, source in files.items():
        target = contents / destination
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        options = []
        if target.suffix == ".dylib":
            options.extend(("-id", "@rpath/" + target.name))
        for path in sorted(set(rpaths(target))):
            options.extend(("-delete_rpath", path))
        for old, new in rewrites[destination].items():
            if old != new:
                options.extend(("-change", old, new))
        if options:
            subprocess.run(["install_name_tool", *options, target], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("uxplay", type=Path)
    parser.add_argument("runtime", type=Path, help="expanded GStreamer universal runtime pkg")
    parser.add_argument("libplist", type=Path, help="versioned universal libplist dylib")
    parser.add_argument("contents", type=Path, help="new staging folder for the app Contents")
    args = parser.parse_args()
    args.contents.mkdir(parents=True)
    assemble(args.uxplay, args.runtime, args.libplist, args.contents)


if __name__ == "__main__":
    main()

import configparser
from pathlib import Path
import re
import sys


# Match SVG paint attributes and CSS declarations, not IDs or paint-server URLs.
PAINT = re.compile(
    rb"(\b(?:fill|stroke|color|stop-color|flood-color|lighting-color)\s*[:=]\s*['\"]?)"
    rb"#([0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{4}|[0-9a-f]{3})(?![\w-])",
    re.IGNORECASE,
)


def grayscale(match):
    prefix, color = match.groups()
    if len(color) in (3, 4):
        color = b"".join(bytes([digit]) * 2 for digit in color)
    red, green, blue = bytes.fromhex(color[:6].decode())
    gray = (2126 * red + 7152 * green + 722 * blue + 5000) // 10000
    return prefix + b"#" + f"{gray:02x}".encode() * 3 + color[6:]


def main(source, output, netbird, *scalable_icons):
    parent = configparser.ConfigParser(interpolation=None)
    parent.optionxform = str
    parent.read(source / "index.theme")
    directories = [
        name for name in parent["Icon Theme"]["Directories"].split(",")
        if name.endswith("/apps") and (source / name).is_dir()
    ]
    theme = configparser.ConfigParser(interpolation=None)
    theme.optionxform = str
    theme["Icon Theme"] = {
        "Name": output.name,
        "Comment": "Grayscale Papirus application icons",
        "Inherits": "Papirus-Dark",
        "Directories": ",".join([*directories, "scalable/apps", "256x256/apps"]),
    }
    for directory in directories:
        theme[directory] = dict(parent[directory])
        destination = output / directory
        destination.mkdir(parents=True)
        icons = sorted((source / directory).glob("*.svg"))
        for icon in icons:
            if not icon.is_symlink():
                (destination / icon.name).write_bytes(PAINT.sub(grayscale, icon.read_bytes()))
        for icon in icons:
            if not icon.is_symlink():
                continue
            target = icon.resolve()
            # Cross-category aliases still inherit from Papirus-Dark.
            if target.parent == icon.parent and (destination / target.name).is_file():
                (destination / icon.name).symlink_to(target.name)
        for name, fallback in (("zen", "zen-browser"), ("scrcpy", "guiscrcpy")):
            alias = destination / f"{name}.svg"
            target = destination / f"{fallback}.svg"
            if not alias.exists() and target.is_file():
                alias.symlink_to(target.name)

    theme["scalable/apps"] = {
        "Size": "48", "Type": "Scalable", "MinSize": "8", "MaxSize": "512",
        "Context": "Applications",
    }
    theme["256x256/apps"] = {"Size": "256", "Type": "Fixed", "Context": "Applications"}
    scalable = output / "scalable/apps"
    scalable.mkdir(parents=True, exist_ok=True)
    for icon in scalable_icons:
        (scalable / icon.name).write_bytes(PAINT.sub(grayscale, icon.read_bytes()))
    raster = output / "256x256/apps"
    raster.mkdir(parents=True, exist_ok=True)
    (raster / netbird.name).write_bytes(netbird.read_bytes())

    with (output / "index.theme").open("w") as manifest:
        theme.write(manifest)


if __name__ == "__main__":
    main(*map(Path, sys.argv[1:]))

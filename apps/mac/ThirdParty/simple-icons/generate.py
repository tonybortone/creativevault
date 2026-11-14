"""Writes BrandGlyphs.swift from an unpacked simple-icons npm package.

    python3 generate.py <package folder> <output .swift> <version>
"""
import json
import os
import re
import sys

BRANDS = ["x", "substack", "threads", "instagram", "youtube", "tiktok", "pinterest", "dribbble",
          "behance", "reddit", "facebook", "vimeo", "medium", "bluesky", "mastodon"]


def main(package, out, version):
    data = json.load(open(os.path.join(package, "data", "simple-icons.json")))
    icons = data if isinstance(data, list) else data.get("icons", data)

    def slug(icon):
        return icon.get("slug") or re.sub(r"[^a-z0-9]", "", icon["title"].lower()
                                          .replace("+", "plus").replace(".", "dot").replace("&", "and"))

    by_slug = {slug(icon): icon for icon in icons}
    lines = [
        "// Generated from Simple Icons %s (CC0 1.0), https://simpleicons.org, npm package" % version,
        "// `simple-icons@%s`. Paths are 24 by 24. Do not edit by hand; see ThirdParty/simple-icons." % version,
        "// The brands are trademarks of their owners and are shown only to name where a save came from.",
        "",
        "public enum BrandGlyphs {",
        "    /// Simple Icons version the paths and colours come from.",
        "    public static let version = \"%s\"" % version,
        "",
        "    /// Brand colour (hex, no #) and SVG path, by `SourceBrand` raw value.",
        "    public static let all: [String: (hex: String, path: String)] = [",
    ]
    for name in BRANDS:
        svg = open(os.path.join(package, "icons", name + ".svg")).read()
        path = re.search(r'<path d="([^"]+)"', svg).group(1)
        assert '"' not in path and "\\" not in path
        lines.append('        "%s": ("%s", "%s"),' % (name, by_slug[name]["hex"], path))
    lines += ["    ]", "}"]
    with open(out, "w") as file:
        file.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:4])

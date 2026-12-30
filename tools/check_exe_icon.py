#!/usr/bin/env python3
"""Checks that an exported .exe carries our icon.ico (used by the Windows build).

Usage: python3 tools/check_exe_icon.py Mafia.exe icon.ico
Exit code 0 when every image of the .ico is inside the .exe, 1 otherwise.
"""
import struct
import sys

import pefile


def ico_images(path):
    data = open(path, "rb").read()
    count = struct.unpack_from("<H", data, 4)[0]
    out = []
    for i in range(count):
        size, offset = struct.unpack_from("<II", data, 6 + 16 * i + 8)
        out.append(data[offset:offset + size])
    return out


def exe_icons(path):
    pe = pefile.PE(path, fast_load=True)
    pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_RESOURCE"]])
    out = []
    for entry in getattr(pe, "DIRECTORY_ENTRY_RESOURCE", None).entries:
        if entry.id != pefile.RESOURCE_TYPE["RT_ICON"]:
            continue
        for sub in entry.directory.entries:
            for lang in sub.directory.entries:
                d = lang.data.struct
                out.append(pe.get_data(d.OffsetToData, d.Size))
    return out


def main():
    exe, ico = sys.argv[1], sys.argv[2]
    have = exe_icons(exe)
    want = ico_images(ico)
    missing = [w for w in want if w not in have]
    if missing:
        print("%s: %d of %d icon images missing" % (exe, len(missing), len(want)))
        print("  .ico image sizes: %s" % [len(w) for w in want])
        print("  .exe icon sizes:  %s" % [len(h) for h in have])
        return 1
    print("%s: icon OK (%d images)" % (exe, len(want)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

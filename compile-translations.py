#!/usr/bin/env python3
"""Compile every contents/locale/*/LC_MESSAGES/*.po into a matching .mo.

Dependency-free (no gettext/msgfmt needed). Implements the GNU MO format.
Run from the repo root:  python3 compile-translations.py
"""
import os
import struct
import sys

LOCALE_ROOT = os.path.join(
    os.path.dirname(os.path.abspath(__file__)),
    "nvidia-stats-plasmoid", "contents", "locale",
)

ESCAPES = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\", "0": "\0"}


def unescape(s):
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s):
            out.append(ESCAPES.get(s[i + 1], s[i + 1]))
            i += 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def parse_po(path):
    """Return {msgid: msgstr} for non-empty translations (plus the "" header)."""
    entries = {}
    msgid = msgstr = None
    target = None  # which buffer the continuation strings extend
    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("msgid "):
                if msgid is not None:
                    entries[msgid] = msgstr or ""
                msgid = unescape(line[6:].strip().strip('"'))
                msgstr = None
                target = "id"
            elif line.startswith("msgstr "):
                msgstr = unescape(line[7:].strip().strip('"'))
                target = "str"
            elif line.startswith('"'):
                frag = unescape(line.strip().strip('"'))
                if target == "id":
                    msgid += frag
                elif target == "str":
                    msgstr += frag
        if msgid is not None:
            entries[msgid] = msgstr or ""
    return entries


def write_mo(entries, path):
    # Keep the header ("") plus any entry that actually has a translation.
    items = {k: v for k, v in entries.items() if k == "" or v}
    keys = sorted(items.keys(), key=lambda k: k.encode("utf-8"))

    offsets, ids, strs = [], b"", b""
    for k in keys:
        kb = k.encode("utf-8")
        vb = items[k].encode("utf-8")
        offsets.append((len(kb), len(ids), len(vb), len(strs)))
        ids += kb + b"\0"
        strs += vb + b"\0"

    n = len(keys)
    keystart = 7 * 4 + 16 * n
    valuestart = keystart + len(ids)
    koffsets, voffsets = [], []
    for klen, koff, vlen, voff in offsets:
        koffsets += [klen, keystart + koff]
        voffsets += [vlen, valuestart + voff]

    out = struct.pack("Iiiiiii", 0x950412DE, 0, n, 7 * 4, 7 * 4 + 8 * n, 0, 0)
    out += struct.pack("i" * len(koffsets), *koffsets)
    out += struct.pack("i" * len(voffsets), *voffsets)
    out += ids + strs
    with open(path, "wb") as fh:
        fh.write(out)
    return n


def main():
    if not os.path.isdir(LOCALE_ROOT):
        print("No locale dir:", LOCALE_ROOT, file=sys.stderr)
        return 1
    total = 0
    for lang in sorted(os.listdir(LOCALE_ROOT)):
        mdir = os.path.join(LOCALE_ROOT, lang, "LC_MESSAGES")
        if not os.path.isdir(mdir):
            continue
        for fn in os.listdir(mdir):
            if not fn.endswith(".po"):
                continue
            po = os.path.join(mdir, fn)
            mo = po[:-3] + ".mo"
            entries = parse_po(po)
            translated = sum(1 for k, v in entries.items() if k and v)
            n = write_mo(entries, mo)
            print(f"  {lang:8s} {translated:3d} translated  -> {os.path.relpath(mo, os.path.dirname(LOCALE_ROOT))}")
            total += 1
    print(f"Compiled {total} catalog(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())

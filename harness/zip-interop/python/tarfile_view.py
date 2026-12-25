"""CPython tarfile's view of a tar (gzip or not): one JSON object on stdout.

usage: python -I tarfile_view.py ARCHIVE.tar.gz
"""
import json
import sys
import tarfile


def kind(m):
    if m.isfile():
        return "file"
    if m.isdir():
        return "directory"
    if m.issym():
        return "symlink"
    if m.islnk():
        return "hardlink"
    return "other"


with tarfile.open(sys.argv[1]) as t:
    entries = []
    for m in t.getmembers():
        entries.append({
            "name": m.name,
            "mode": m.mode,
            "mtime": m.mtime,
            "isdir": m.isdir(),
            "size": m.size,
            "type": kind(m),
            "linkname": m.linkname,
        })
    print(json.dumps({"python": sys.version.split()[0], "entries": entries}))

"""Write a pax tar with a file, a symlink, a hard link, a FIFO and a
symlink whose target is longer than the 100-octet ustar field.

usage: python -I tar_links.py OUT.tar
"""
import io
import sys
import tarfile

LONG = "../shared/" + "very-long-directory-name/" * 5 + "app.conf"

ENTRIES = [
    ("etc/app.conf", tarfile.REGTYPE, b"port = 8080\n", ""),
    ("etc/current.conf", tarfile.SYMTYPE, b"", "app.conf"),
    ("etc/app.conf.bak", tarfile.LNKTYPE, b"", "etc/app.conf"),
    ("run/app.fifo", tarfile.FIFOTYPE, b"", ""),
    ("etc/shared.conf", tarfile.SYMTYPE, b"", LONG),
]

with tarfile.open(sys.argv[1], "w", format=tarfile.PAX_FORMAT) as t:
    for name, kind, data, link in ENTRIES:
        info = tarfile.TarInfo(name)
        info.type = kind
        info.size = len(data)
        info.linkname = link
        info.mtime = 1766655000
        t.addfile(info, io.BytesIO(data) if data else None)

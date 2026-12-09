"""CPython zipfile's view of a zip: one JSON object on stdout.

usage: python -I zipfile_view.py ARCHIVE.zip
"""
import json
import sys
import zipfile
import zlib

METHODS = {zipfile.ZIP_STORED: "ZIP_STORED", zipfile.ZIP_DEFLATED: "ZIP_DEFLATED"}

with zipfile.ZipFile(sys.argv[1]) as z:
    entries = []
    for info in z.infolist():
        data = z.read(info)
        entries.append({
            "filename": info.filename,
            "compress_type": METHODS.get(info.compress_type, str(info.compress_type)),
            "file_size": info.file_size,
            "compress_size": info.compress_size,
            "CRC": info.CRC,
            "date_time": list(info.date_time),
            "utf8_flag": bool(info.flag_bits & 0x800),
            "read_crc32": zlib.crc32(data),
        })
    print(json.dumps({
        "python": sys.version.split()[0],
        "testzip": z.testzip(),
        "entries": entries,
    }))

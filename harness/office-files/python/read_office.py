"""Print what openpyxl and python-docx read from the demo's files.

    uv run --no-project --with openpyxl --with python-docx python -I read_office.py report.xlsx report.docx
"""
import sys

import docx
import openpyxl

xlsx, docx_path = sys.argv[1], sys.argv[2]

print("openpyxl %s, python-docx %s" % (openpyxl.__version__, docx.__version__ if hasattr(docx, "__version__") else "?"))
wb = openpyxl.load_workbook(xlsx)
for ws in wb.worksheets:
    print("sheet %r state=%s dims=%s" % (ws.title, ws.sheet_state, ws.dimensions))
    widths = {k: round(v.width, 2) for k, v in sorted(ws.column_dimensions.items()) if v.customWidth}
    print("  column widths %s" % widths)
    print("  merged %s" % [str(r) for r in ws.merged_cells.ranges])
    for row in ws.iter_rows():
        for c in row:
            if c.value is None:
                continue
            print("  %s %s %r fmt=%r%s" % (c.coordinate, type(c.value).__name__, c.value,
                                           c.number_format, " bold" if c.font.b else ""))
print("core title=%r creator=%r" % (wb.properties.title, wb.properties.creator))

d = docx.Document(docx_path)
print("docx core title=%r author=%r" % (d.core_properties.title, d.core_properties.author))
for p in d.paragraphs:
    runs = ["%s%s" % (r.text, "[b]" if r.bold else "[i]" if r.italic else "") for r in p.runs if r.bold or r.italic]
    print("  %-14s %r%s" % (p.style.name, p.text, (" runs " + " ".join(runs)) if runs else ""))
for t in d.tables:
    print("  table %s, %d rows: %s" % (t.style.name if t.style else None, len(t.rows),
                                      [[c.text for c in r.cells] for r in t.rows]))

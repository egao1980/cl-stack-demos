"""Record rich 15.0.0's rendering of the demo table (uv run --with rich==15.0.0 python gen_rich_tables.py).

Writes rich-tables.txt: per box and width a header line "== <box> <width>",
then the table lines as rich prints them with no colour.
"""
import io
from rich import box
from rich.console import Console
from rich.table import Table

ROWS = [
    ("cache-protocol", "0.3.0", "cachetools 8.0.5, functools.lru_cache", "52/52"),
    ("markdown-protocol", "0.3.0", "CommonMark 0.31.2 spec, cmark-gfm", "675/675"),
    ("tui-protocol", "0.3.0", "tqdm 4.70.1 format_meter, rich 15.0.0 Table", "406/406"),
]

with open("rich-tables.txt", "w", encoding="utf-8") as out:
    for name, style in (("rounded", box.ROUNDED), ("ascii", box.ASCII)):
        for width in (80, 40):
            buf = io.StringIO()
            console = Console(file=buf, width=width, color_system=None, legacy_windows=False)
            table = Table(title="Parity", box=style)
            table.add_column("Library")
            table.add_column("Version", justify="right")
            table.add_column("Python reference", overflow="fold")
            table.add_column("Agree", justify="right")
            for row in ROWS:
                table.add_row(*row)
            console.print(table)
            out.write(f"== {name} {width}\n")
            out.write(buf.getvalue())

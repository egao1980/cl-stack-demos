"""A small batch job: order lines like 'widget,3,2.50' in, a grand total out."""

BATCH = ["widget,3,2.50", "gadget,1,19.99", "gizmo,two,4.00", "doohickey,10,0.35"]


def parse_record(line):
    """Parse 'name,quantity,price' into a dict."""
    name, quantity, price = line.split(",")
    return {"name": name, "quantity": int(quantity), "total": int(quantity) * float(price)}


def process(lines):
    """Parse every line and return the grand total."""
    total = 0.0
    for number, line in enumerate(lines, 1):
        record = parse_record(line)
        total += record["total"]
    return round(total, 2)

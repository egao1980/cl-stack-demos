"""Evaluate XPath expressions with lxml (libxml2), one result line each.

usage: lxml_check.py CATALOG.xml EXPR...
Prefixes b, dc, p as in the Lisp demo; variables since=2000, lang='en'.
"""
import sys
from lxml import etree

NS = {"b": "urn:books", "dc": "http://purl.org/dc/elements/1.1/", "p": "urn:price"}


def show(v):
    if isinstance(v, bool):
        return "boolean: " + ("true" if v else "false")
    if isinstance(v, float):
        return "number: " + repr(v)
    if isinstance(v, list):
        return "nodes: " + " | ".join(
            (n.text or "") if hasattr(n, "text") else str(n) for n in v)
    return "string: " + str(v)


doc = etree.parse(sys.argv[1])
print("lxml", ".".join(map(str, etree.LXML_VERSION)),
      "libxml2", ".".join(map(str, etree.LIBXML_VERSION)))
for expr in sys.argv[2:]:
    print(show(doc.xpath(expr, namespaces=NS, since=2000, lang="en")))

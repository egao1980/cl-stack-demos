"""dnspython side of the dns demo (run by src/python.lisp through uv).

  decode HEX...                 print Message.to_text() of each wire message
  make ID NAME TYPE             build a query with dns.message.make_query: hex, then to_text()
  resolve PORT NAME:TYPE...     resolve through 127.0.0.1:PORT; one line per question
"""
import sys

import dns.message
import dns.rdatatype
import dns.resolver
import dns.version


def decode(hexes):
    for h in hexes:
        print(dns.message.from_wire(bytes.fromhex(h)).to_text())
        print("---")


def make(qid, name, rdtype):
    q = dns.message.make_query(name, rdtype, use_edns=0, payload=1232)
    q.id = int(qid)
    print(q.to_wire().hex())
    print(q.to_text())


def resolve(port, questions):
    r = dns.resolver.Resolver(configure=False)
    r.nameservers = ["127.0.0.1"]
    r.port = int(port)
    r.timeout = r.lifetime = 5
    for item in questions:
        name, rdtype = item.rsplit(":", 1)
        try:
            ans = r.resolve(name, rdtype, search=False)
            print(f"{name} {rdtype}: " + " | ".join(rd.to_text() for rd in ans))
        except dns.resolver.NXDOMAIN:
            print(f"{name} {rdtype}: NXDOMAIN")
        except dns.resolver.NoAnswer:
            print(f"{name} {rdtype}: NoAnswer")


def main(argv):
    mode = argv[1]
    if mode == "version":
        print(f"dnspython {dns.version.version}")
    elif mode == "decode":
        decode(argv[2:])
    elif mode == "make":
        make(*argv[2:5])
    elif mode == "resolve":
        resolve(argv[2], argv[3:])
    else:
        sys.exit(f"unknown mode {mode}")


if __name__ == "__main__":
    main(sys.argv)

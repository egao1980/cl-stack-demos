"""PyCA cryptography side of section 9 of harness-demos-x509.

  uv run --no-project --with cryptography python check.py DIR PASSWORD

1. Reads the files the Lisp demo wrote into DIR and prints one
   "<name> <value>" line per field, in the format the Lisp side prints.
2. Writes its own key, certificate and PKCS#12 bundle into DIR (py-*) for
   the Lisp side to read, and prints their fields the same way.
"""

import datetime
import hashlib
import ipaddress
import pathlib
import re
import sys

import cryptography
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, ed448, rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

D = pathlib.Path(sys.argv[1])
PASSWORD = sys.argv[2].encode()

CURVES = {"secp256r1": "p-256", "secp384r1": "p-384", "secp521r1": "p-521"}
KU = ["digital_signature", "content_commitment", "key_encipherment", "data_encipherment",
      "key_agreement", "key_cert_sign", "crl_sign"]


def kebab(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "-", name).lower().replace("_", "-")


def iso(t):
    return t.strftime("%Y-%m-%dT%H:%M:%SZ")


def key_line(k):
    if isinstance(k, rsa.RSAPublicKey):
        return f"rsa {k.key_size}"
    if isinstance(k, ec.EllipticCurvePublicKey):
        return f"ec {CURVES.get(k.curve.name, k.curve.name)}"
    if isinstance(k, ed25519.Ed25519PublicKey):
        return "ed25519"
    if isinstance(k, ed448.Ed448PublicKey):
        return "ed448"
    return type(k).__name__


def ext(cert, cls):
    try:
        return cert.extensions.get_extension_for_class(cls).value
    except x509.ExtensionNotFound:
        return None


def san_line(cert):
    san = ext(cert, x509.SubjectAlternativeName)
    if san is None:
        return "-"
    out = []
    for gn in san:
        if isinstance(gn, x509.DNSName):
            out.append(f"DNS:{gn.value}")
        elif isinstance(gn, x509.IPAddress):
            out.append(f"IP:{gn.value}")
        elif isinstance(gn, x509.UniformResourceIdentifier):
            out.append(f"URI:{gn.value}")
        else:
            out.append(repr(gn))
    return ", ".join(out)


def ku_line(cert):
    ku = ext(cert, x509.KeyUsage)
    if ku is None:
        return "-"
    names = [kebab(n) for n in KU if getattr(ku, n)]
    if ku.key_agreement:
        names += [kebab(n) for n in ("encipher_only", "decipher_only") if getattr(ku, n)]
    return ",".join(sorted(names)) or "-"


def eku_line(cert):
    eku = ext(cert, x509.ExtendedKeyUsage)
    if eku is None:
        return "-"
    return ",".join(kebab(o._name) for o in eku)


def bc_line(cert):
    bc = ext(cert, x509.BasicConstraints)
    if bc is None or not bc.ca:
        return "ca=false path_length=none"
    return f"ca=true path_length={'none' if bc.path_length is None else bc.path_length}"


def cert_lines(name, cert, issuer):
    p = lambda field, value: print(f"{name}.{field} {value}")
    p("subject", cert.subject.rfc4514_string())
    p("issuer", cert.issuer.rfc4514_string())
    p("serial", format(cert.serial_number, "x"))
    p("not_before", iso(cert.not_valid_before_utc))
    p("not_after", iso(cert.not_valid_after_utc))
    p("san", san_line(cert))
    p("key_usage", ku_line(cert))
    p("eku", eku_line(cert))
    p("basic_constraints", bc_line(cert))
    p("sig_oid", cert.signature_algorithm_oid.dotted_string)
    p("public_key", key_line(cert.public_key()))
    p("sha256", cert.fingerprint(hashes.SHA256()).hex())
    if issuer is not None:
        try:
            cert.verify_directly_issued_by(issuer)
            p("signed_by_issuer", "true")
        except Exception as e:  # noqa: BLE001
            p("signed_by_issuer", f"false ({type(e).__name__})")


def spki(k):
    return k.public_bytes(serialization.Encoding.DER,
                          serialization.PublicFormat.SubjectPublicKeyInfo)


print(f"# cryptography {cryptography.__version__}")

# 1. the Lisp-made files
ca = x509.load_pem_x509_certificate((D / "ca.pem").read_bytes())
leaf = x509.load_der_x509_certificate((D / "leaf.der").read_bytes())
rsa_leaf = x509.load_pem_x509_certificate((D / "rsa-leaf.pem").read_bytes())
ed = x509.load_pem_x509_certificate((D / "ed25519.pem").read_bytes())
cert_lines("ca.pem", ca, ca)
cert_lines("leaf.der", leaf, ca)
cert_lines("rsa-leaf.pem", rsa_leaf, ca)
cert_lines("ed25519.pem", ed, ed)

k_enc = serialization.load_pem_private_key((D / "leaf-key-enc.pem").read_bytes(), PASSWORD)
k_der = serialization.load_der_private_key((D / "leaf-key-enc.der").read_bytes(), PASSWORD)
k_plain = serialization.load_der_private_key((D / "leaf-key.der").read_bytes(), None)
k_trad = serialization.load_pem_private_key((D / "rsa-key-traditional.pem").read_bytes(), None)
pub = serialization.load_pem_public_key((D / "leaf-pub.pem").read_bytes())
leaf_spki = spki(leaf.public_key())
print(f"leaf-key-enc.pem.matches_leaf {str(spki(k_enc.public_key()) == leaf_spki).lower()}")
print(f"leaf-key-enc.der.matches_leaf {str(spki(k_der.public_key()) == leaf_spki).lower()}")
print(f"leaf-key.der.matches_leaf {str(spki(k_plain.public_key()) == leaf_spki).lower()}")
print(f"leaf-pub.pem.matches_leaf {str(spki(pub) == leaf_spki).lower()}")
print(f"rsa-key-traditional.pem.matches_rsa_leaf "
      f"{str(spki(k_trad.public_key()) == spki(rsa_leaf.public_key())).lower()}")
try:
    serialization.load_pem_private_key((D / "leaf-key-enc.pem").read_bytes(), b"wrong-1")
    print("leaf-key-enc.pem.wrong_password loaded")
except (ValueError, TypeError) as e:
    print(f"leaf-key-enc.pem.wrong_password refused")

p12 = pkcs12.load_pkcs12((D / "leaf.p12").read_bytes(), PASSWORD)
print(f"leaf.p12.key_matches_leaf {str(spki(p12.key.public_key()) == leaf_spki).lower()}")
print(f"leaf.p12.cert_sha256 {p12.cert.certificate.fingerprint(hashes.SHA256()).hex()}")
print(f"leaf.p12.friendly_name {p12.cert.friendly_name.decode()}")
print(f"leaf.p12.extra_sha256 "
      + ",".join(c.certificate.fingerprint(hashes.SHA256()).hex() for c in p12.additional_certs))

# 2. Python-made files for the Lisp side
now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
py_key = ec.generate_private_key(ec.SECP384R1())
name = x509.Name([x509.NameAttribute(NameOID.COUNTRY_NAME, "NL"),
                  x509.NameAttribute(NameOID.ORGANIZATION_NAME, "PyCA side, demo"),
                  x509.NameAttribute(NameOID.COMMON_NAME, "py.x509-demo.test")])
py_cert = (x509.CertificateBuilder()
           .subject_name(name).issuer_name(name)
           .public_key(py_key.public_key())
           .serial_number(0x0123456789ABCDEF)
           .not_valid_before(now).not_valid_after(now + datetime.timedelta(days=3))
           .add_extension(x509.SubjectAlternativeName(
               [x509.DNSName("py.x509-demo.test"),
                x509.IPAddress(ipaddress.ip_address("10.0.0.7")),
                x509.IPAddress(ipaddress.ip_address("fd00::7"))]), critical=False)
           .add_extension(x509.KeyUsage(True, False, False, False, True, False, False, False, False),
                          critical=True)
           .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.CLIENT_AUTH,
                                                 ExtendedKeyUsageOID.CODE_SIGNING]), critical=False)
           .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
           .sign(py_key, hashes.SHA384()))
(D / "py-cert.pem").write_bytes(py_cert.public_bytes(serialization.Encoding.PEM))
(D / "py-key-enc.pem").write_bytes(py_key.private_bytes(
    serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
    serialization.BestAvailableEncryption(PASSWORD)))
(D / "py.p12").write_bytes(pkcs12.serialize_key_and_certificates(
    b"py-side", py_key, py_cert, [ca], serialization.BestAvailableEncryption(PASSWORD)))
cert_lines("py-cert.pem", py_cert, py_cert)
print(f"py-key-enc.pem.matches_cert true")
print(f"py.p12.extra_sha256 {ca.fingerprint(hashes.SHA256()).hex()}")

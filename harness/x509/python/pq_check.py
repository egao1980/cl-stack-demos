"""PyCA cryptography side of section 11 of harness-demos-x509 (post-quantum).

  uv run --no-project --with cryptography python pq_check.py DIR

Reads the ML-KEM / ML-DSA files the Lisp demo wrote into DIR, then writes an
ML-KEM-1024 ciphertext (to the Lisp public key) and an ML-DSA-87 signature
for the Lisp side to check.
"""

import pathlib
import sys

import cryptography
from cryptography import x509
from cryptography.hazmat.primitives import serialization as S
from cryptography.hazmat.primitives.asymmetric import mldsa

D = pathlib.Path(sys.argv[1])
print(f"cryptography {cryptography.__version__}")

kem = S.load_pem_private_key((D / "lisp-mlkem768-key.pem").read_bytes(), None)
secret = kem.decapsulate((D / "lisp-mlkem768.ct").read_bytes())
print(f"lisp ml-kem-768 key: {type(kem).__name__}")
print(f"lisp ml-kem-768 ciphertext: same secret {secret == (D / 'lisp-mlkem768.secret').read_bytes()}")

msg = (D / "pq-msg.bin").read_bytes()
key = S.load_pem_private_key((D / "pq-key.pem").read_bytes(), None)
cert = x509.load_pem_x509_certificate((D / "pq-cert.pem").read_bytes())
print(f"lisp ml-dsa-65 key: {type(key).__name__}, matches the certificate {key.public_key() == cert.public_key()}")
try:
    key.public_key().verify((D / "pq-msg.sig").read_bytes(), msg)
    print("lisp ml-dsa-65 signature: verifies True")
except Exception as e:
    print(f"lisp ml-dsa-65 signature: verifies False ({e!r})")
try:
    cert.public_key().verify(cert.signature, cert.tbs_certificate_bytes)
    print("lisp ml-dsa-65 certificate: signature verifies True")
except Exception as e:
    print(f"lisp ml-dsa-65 certificate: signature verifies False ({e!r})")
print(f"lisp ml-dsa-65 certificate: subject {cert.subject.rfc4514_string()}, "
      f"signature OID {cert.signature_algorithm_oid.dotted_string}")

pub = S.load_pem_public_key((D / "lisp-mlkem1024-pub.pem").read_bytes())
secret, ct = pub.encapsulate()
(D / "py-mlkem1024.ct").write_bytes(ct)
print(f"py ml-kem-1024 ciphertext {len(ct)} octets")
print(f"py ml-kem-1024 secret {secret.hex()}")

sk = mldsa.MLDSA87PrivateKey.generate()
(D / "py-mldsa87-pub.pem").write_bytes(
    sk.public_key().public_bytes(S.Encoding.PEM, S.PublicFormat.SubjectPublicKeyInfo))
(D / "py-mldsa87.sig").write_bytes(sk.sign(msg))
print("py ml-dsa-87 public key and signature written")

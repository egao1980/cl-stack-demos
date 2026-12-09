"""Decrypt RSA-OAEP ciphertexts made by crypto-protocol, with PyCA cryptography.

Usage: rsa_oaep_decrypt.py PRIVATE.pem MANIFEST
MANIFEST lines: hash<TAB>label-hex<TAB>ciphertext-file ("-" for no label).
Prints the cryptography version, then one line per entry: plaintext hex, or
"ERROR <message>".
"""
import sys

import cryptography
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

HASHES = {"sha1": hashes.SHA1, "sha256": hashes.SHA256, "sha512": hashes.SHA512}


def main(key_path, manifest):
    with open(key_path, "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password=None)
    print(cryptography.__version__)
    with open(manifest) as m:
        for line in m:
            name, label, path = line.rstrip("\n").split("\t")
            algo = HASHES[name]()
            pad = padding.OAEP(mgf=padding.MGF1(algorithm=algo), algorithm=algo,
                               label=None if label == "-" else bytes.fromhex(label))
            with open(path, "rb") as f:
                ct = f.read()
            try:
                print(key.decrypt(ct, pad).hex())
            except Exception as e:  # report and go on
                print("ERROR", type(e).__name__, e)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

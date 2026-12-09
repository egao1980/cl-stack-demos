# RSA-OAEP demo: crypto-protocol's `rsa-encrypt`, checked by PyCA and OpenSSL

`harness-demos-rsa-oaep` is a tour of **crypto-protocol 0.9.1**'s new `rsa-encrypt` (RSAES-OAEP, RFC 8017) from GHCR. This is the call mysql-protocol uses for `caching_sha2_password` logins on plain TCP. The keys come from the `openssl` CLI. Every ciphertext is decrypted by PyCA `cryptography` (run with `uv run --with cryptography`) and by `openssl pkeyutl`, and compared with the plaintext.

29 results are checked. Everything is in [`src/demo.lisp`](src/demo.lisp) and [`crosscheck/rsa_oaep_decrypt.py`](crosscheck/rsa_oaep_decrypt.py). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11, OpenSSL 4.1.0 and cryptography 50.0.0.

## Run

```bash
cd harness/rsa-oaep
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-rsa-oaep")' \
  --eval '(harness-demos-rsa-oaep:run-demos)' > demo-output.txt 2>&1
```

Needs `openssl` and `uv` on `PATH`. Keys and ciphertexts go to a temp dir that is deleted at the end.

## What each section shows

1. **PEM keys.** `openssl genpkey` RSA 2048 and 3072, `openssl pkey -pubout` (SPKI PEM) read with `load-public-key` from a pathname, and `openssl rsa -RSAPublicKey_out` (PKCS#1 `BEGIN RSA PUBLIC KEY`) read from a string.
2. **`rsa-encrypt`.** No `*crypto-backend*`: the built-in SHA-1 / SHA-256 / SHA-512 code, with the OAEP seed from OpenSSL's `RAND_bytes` through cl+ssl (cl-stack-ssl). Cases: a NUL-terminated password with SHA-1 (the MySQL case), SHA-256 (the default), SHA-512 on the 3072-bit key, a label, an empty message, and the longest message for each key and hash (`k - 2*hLen - 2`: 214, 190 and 318 octets). Each ciphertext is as long as the modulus. Two encryptions of the same text differ.
3. **PyCA `cryptography`.** `private_key.decrypt(ct, OAEP(MGF1(h), h, label))` gives back every plaintext of the 2048-bit cases.
4. **`openssl pkeyutl -decrypt`** with `rsa_padding_mode:oaep`, `rsa_oaep_md`, `rsa_mgf1_md` and `rsa_oaep_label` gives back all 8 plaintexts, the 3072-bit ones too.
5. **Errors.** 191 octets for a 2048-bit key with SHA-256: `crypto-error` (message too long). An EC P-256 public key: `crypto-key-error`. `:padding :pkcs1`: `crypto-unsupported`.

## Issues found

None.

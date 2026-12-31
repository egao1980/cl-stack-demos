# An encrypted Matrix room

Three devices, a server that is only a hash table, and a room the server cannot read. `harness-demos-matrix-encryption` runs the cryptography of a Matrix client on **cl-stack-vodozemac 0.12.0.2** ([cl-stack#1460](https://github.com/egao1980/cl-stack/issues/1460)), the binding of vodozemac.

- **Keys.** Each device uploads an identity key and signed one-time keys. Alice checks the signature before she uses one.
- **Room key.** Alice makes a Megolm group session and sends its key to Bob over an Olm session.
- **Joining later.** Carol gets the key as it stands now. For the two earlier messages `group-decrypt` signals `vodozemac-decryption-error`; a handler invokes `use-value` and shows a placeholder.
- **A server that meddles.** A changed message and a swapped one-time key are refused. A message sent twice keeps its index, by which a client notices.
- **Verification.** Both sides derive the same numbers and emoji (SAS), and check a MAC of the device key.
- **Restart.** Bob's account is stored as a pickle, read back, and refused with another key.

What a real client adds: the JSON objects that Matrix signs, the server API, and which devices to trust.

## Run

```sh
cd harness/matrix-encryption
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-matrix-encryption")' \
  --eval '(harness-demos-matrix-encryption:run-demos)'
```

No network. See [captured output](demo-output.txt).

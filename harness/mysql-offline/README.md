# MySQL demo with no server: logins against a wire stub, sql-orm offline

`harness-demos-mysql-offline` is a tour of the MySQL / MariaDB work published on 2026-12-09, run with no database server: **mysql-protocol 0.3.0** (TLS verify on by default except for loopback, `:tls-ca-file`, `caching_sha2_password` RSA login over plain TCP), **sql-orm 0.5.0** and **sql-query-mysql 0.2.0**.

No MySQL or MariaDB server was on this machine, and the demo pulls no Docker image. The logins go to [`crosscheck/mysql_stub.py`](crosscheck/mysql_stub.py) instead. It is a small Python stub of the MySQL wire protocol (run with `uv run --with cryptography`). It checks what the client sends (the fast-auth scramble, the RSA-OAEP payload, the cleartext over TLS), logs each step, and answers OK to every command. It is not a database, so queries, result sets and **sql-migrate 0.3.0** need a real server: see [`../mysql/`](../mysql/), which starts a scratch `mariadbd` / `mysqld` when one is installed.

23 results are checked. [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11; the machine's LAN address is replaced by `<lan-ip>`.

## Run

```bash
cd harness/mysql-offline
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mysql-offline")' \
  --eval '(harness-demos-mysql-offline:run-demos)' > demo-output.txt 2>&1
```

Needs `uv` on `PATH`. The stub listens on a free port, on loopback and (when the machine has one) its LAN address, for the length of the run. Its keys and certificates go to a temp dir that is deleted at the end.

## What each section shows

1. **`caching_sha2_password` on plain TCP** (`:tls nil`). Each login connects, pings and disconnects; the stub's log follows each one.
   - Cold cache with `:server-public-key` (PEM): the stub checks the fast-auth scramble, asks for full auth (`0x04`), decrypts the 256-octet RSA-OAEP (SHA-1) payload, XORs it with the scramble and finds the password.
   - The same user again: cached, fast auth (`0x03`).
   - `:get-server-public-key t`: the client asks for the key (`0x02`) and uses it.
   - No key at all: `mysql-auth-error` from the client, which names the three ways out.
   - A wrong password: `mysql-server-error` 1045 (28000), as documented.
   - An empty password with `:database`.
2. **TLS** (SSLRequest, then TLS 1.3 with a certificate from a throwaway CA).
   - `127.0.0.1` with the default `:tls-verify :auto`: loopback, so no check; full auth sends the password in cleartext over TLS.
   - `127.0.0.1` with `:tls-verify :required` and no CA: `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY`.
   - `localhost` with `:tls-verify :required :tls-ca-file`: chain and host name check out.
   - The LAN address with `:auto`: not loopback, so verified, and it fails. With `:tls-ca-file` it connects. With `:tls-verify nil` it connects.
3. **A refused connect.** `mysql-connection-error` with a `retry` restart; a `handler-bind` takes it once, then gives up.
4. **`escape-string`** on a quote, a backslash, a newline, NUL, double quotes and Ctrl-Z.
5. **sql-orm with no connection.** `canonical-type-sql` for `:mysql` and `:mariadb` (`int(11)` → `INT`, `tinyint(1)` → `BOOLEAN`, `bigint(20) unsigned` → `BIGINT UNSIGNED`, `double precision` → `DOUBLE`, `AUTO_INCREMENT` dropped). `last-insert-id-sql` per dialect. The `information_schema` query `reflection-query :mysql :columns` sends. A `defmodel`'s `CREATE TABLE` compiled with the sql-query-mysql dialects.

## Issues found

None. The first run expected `mysql-auth-error` for a wrong password; mysql-protocol documents server denials as `mysql-server-error` 1045, and the check now says so.

# MySQL demo: mysql-protocol, sql-backend-mysql and sql-query-mysql on a scratch server

`harness-demos-mysql` is a tour of **mysql-protocol 0.1.0**, **sql-backend-mysql 0.1.0** (in sql-protocol), **sql-query-mysql 0.1.0** and **sql-query 0.3.0** from GHCR, doing the PyMySQL job with no native client library. It starts its own `mariadbd` (or `mysqld`) on a free port with a scratch data dir and a throwaway self-signed cert made with `openssl`, so the login runs over TLS. At the end it stops the server and deletes the dir.

Every result with a known answer is checked (18 checks). Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11 and MariaDB 13.1.2.

## Run

```bash
brew install mariadb       # or mysql; MYSQL_SERVER=/path/to/mariadbd picks one
cd harness/mysql
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mysql")' \
  --eval '(harness-demos-mysql:run-demos)' > demo-output.txt 2>&1
```

The server runs with `--no-defaults`, so a Homebrew `my.cnf` is ignored. With no server binary on `PATH` the demo prints `SKIPPED: ...` and returns `T`.

## What each section shows

1. **Login over TLS.** `sql:connect :driver :mysql` as a password user with `:tls t :tls-verify nil`: the auth plugin (`mysql_native_password` on MariaDB), TLS on, the server's `Ssl_version` / `Ssl_cipher`. The loaded foreign libraries are OpenSSL (for cl-stack-ssl) and no MySQL / MariaDB client library.
   - The cert is self-signed, so the demo turns verification off. Whether the library should verify by default is still open: [mysql-protocol#4](https://github.com/egao1980/mysql-protocol/issues/4).
2. **A typed table, an insert and an upsert.** `create-table` with DECIMAL, DATETIME(6), TIMESTAMP(6), TIME(6), JSON, LONGBLOB, BIT(8) and BIGINT UNSIGNED columns; an `insert-into` with `bindparam`s for the typed values (ratio, moment, duration, octets, 2^64-1); the same key again with `on-duplicate-key-update` and `inserted` (affected rows 2); a plain duplicate INSERT as `sql-integrity-error`.
3. **The row read back.** DECIMAL → ratio, DATETIME → moment (microseconds kept), TIMESTAMP → zoned-moment at +00:00, TIME → duration, JSON → string, BLOB → octet vector, BIT → integer, BIGINT UNSIGNED → bignum.
4. **A backslash and a quote.** A string with backslashes and quotes compiles to a `_utf8mb4 X'…'` hex literal and reads back unchanged; an inserted `B\2` is stored as is.
5. **Transactions and lock waits.** `with-transaction` around an insert and an error: the row count goes back to 2. Connection A holds a row with `SELECT … FOR UPDATE`; B's UPDATE with `innodb_lock_wait_timeout = 1` fails with MySQL error 1205, mapped to `sql-busy-error`.

Parity: mysql-protocol's own tests compare each value with PyMySQL 2.2.8 through the text and the binary protocol: 226 of 226 agree on MySQL 26.10 and 226 of 226 on MariaDB 13.1. The demo prints that line and does not rerun them.

## Issues found

None.

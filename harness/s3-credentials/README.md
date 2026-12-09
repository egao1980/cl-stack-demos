# S3 credentials demo: SHA-1, TOTP and the botocore chain, no AWS

`harness-demos-s3-credentials` runs two packages from GHCR:

- **crypto-protocol 0.8.0**: built-in SHA-1 and HMAC-SHA1 with no crypto backend loaded ([crypto-protocol#27](https://github.com/egao1980/crypto-protocol/issues/27)). The `hashlib.sha1` / `hmac` / `pyotp` job.
- **object-store-backend-s3 0.5.0**: botocore's credential chain ([object-store-backend-s3#6](https://github.com/egao1980/object-store-backend-s3/issues/6), SSO in [#14](https://github.com/egao1980/object-store-backend-s3/issues/14)). The `boto3.client("s3")` job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) cloud storage page.

Nothing reaches AWS. `HOME` points at a temp dir for the run, so the real `~/.aws` is never read, and every `AWS_*` variable is unset first and restored after. An in-process stub ([`src/stub.lisp`](src/stub.lisp), http-server-protocol on Hunchentoot, bound to 127.0.0.1) plays the ECS container endpoint, IMDSv2, STS, the SSO portal, sso-oidc and one S3 object. Clients go through http-backend-async. The stub's answers follow the library's own `tests/chain-stub.lisp`.

Every result with a known answer is checked (37 checks). Parity, from the libraries' own tests: crypto-protocol's SHA-1 passes the NIST CAVP vectors, RFC 2202, RFC 6238 and 80 JDK / Bouncy Castle vectors; object-store-backend-s3 agrees with botocore on 72 of 72 chain cases (19 of them SSO) and 22 of 22 region / endpoint cases. [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11, home and temp paths replaced by `~` and `<tmp>`.

## Run

```bash
cd harness/s3-credentials
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-s3-credentials")' \
  --eval '(uiop:quit (if (harness-demos-s3-credentials:run-demos) 0 1))' > demo-output.txt 2>&1
```

No Docker, no network beyond loopback. A run takes a few seconds.

## What each section shows

1. **SHA-1, HMAC-SHA1, TOTP.** `*crypto-backend*` is `NIL`. `digest "abc" :algorithm :sha1`, the same through `make-hasher` in two pieces, HMAC-SHA1 RFC 2202 case 2, and the SHA-1 of `"my-sso"` (the SSO token cache file name used in section 2). TOTP over crypto-protocol's HMAC (the RFC 4226 truncation is ten lines in the demo): the six SHA-1 rows of RFC 6238 appendix B, all equal.
2. **Which provider wins.** One temp `HOME` with `.aws/config` (an SSO profile on an `[sso-session]`, an assume-role profile) and `.aws/credentials`. The environment grows step by step; each step makes a fresh backend, and a wrapper around `*s3-credential-providers*` names the provider that answered, with the requests the stub served:
   1. nothing set: `object-store-error`, no credentials;
   2. IMDS endpoint: `instance-metadata-credentials` (token PUT, role name, role keys);
   3. `AWS_CONTAINER_CREDENTIALS_FULL_URI` + token: `container-credentials` (before IMDS);
   4. `AWS_PROFILE=dev-role`: `assume-role-credentials`, STS `AssumeRole` signed with the `[base]` keys;
   5. `AWS_PROFILE=dev-sso` with a cached token 5 minutes from expiry: `sso-credentials` calls sso-oidc `CreateToken`, then `GetRoleCredentials`, and the cache file is rewritten (access token, refresh token and `expiresAt` before and after);
   6. environment keys added: `environment-credentials` wins, since a profile from `AWS_PROFILE` keeps them first;
   7. the same environment with `:profile "dev-sso"`: the environment is skipped and the refreshed token is used as it is (no `CreateToken`);
   8. `AWS_PROFILE=dev-typo`: `s3-profile-not-found` even with environment keys, as botocore's `ProfileNotFound`.
3. **Region and endpoint.** `s3-backend-endpoint` / `s3-backend-region` as `AWS_DEFAULT_REGION`, `AWS_ENDPOINT_URL`, `AWS_ENDPOINT_URL_S3` (service-specific wins) and `AWS_IGNORE_CONFIGURED_ENDPOINT_URLS` are set. Then `get-object` with `AWS_ENDPOINT_URL_S3` at the stub: the body, the `host` header, the SigV4 `Credential=` scope (the SSO key, `eu-central-1/s3`) and the `x-amz-security-token`.

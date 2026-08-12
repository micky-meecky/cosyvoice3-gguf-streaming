# Security policy

## Supported source line

The current patch series supports only the CrispASR revision recorded in
`UPSTREAM_LOCK.json`. Security reports about later upstream revisions should be
sent to the corresponding upstream project unless they also affect this patch
series.

## Reporting a vulnerability

Do not open a public issue containing a private voice pack, reference recording,
transcript, local path, access token, or exploit payload. Use GitHub private
vulnerability reporting after it is enabled for the repository owner.

Useful non-sensitive details include the patch checksum, source commit, build
flags, request shape with personal content removed, and whether the issue occurs
with a public built-in voice.

## Trust boundary

The optional reload endpoint is a local runtime primitive. It is not an
authentication system. A networked application must add authorization, an
account-to-handle registry, staging-directory ACLs, request and file-size limits,
auditing, and explicit cleanup. Do not expose the runtime directly to an
untrusted network.

Voice GGUF files are reusable identity-related artifacts. Treat them as
sensitive even if the original waveform is absent.

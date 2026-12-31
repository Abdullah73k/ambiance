# Security Policy

## Local Control Socket

Ambiance exposes a local Unix domain socket (`~/.config/ambiance/ctl.sock`, or overridden via `--socket` / `AMBIANCE_CTL_SOCKET`) to drive playback and inspect UI state from `ambiance ctl`.

- The config directory is created with mode `0700` and the socket file is restricted to `0600`.
- Every accepted connection verifies peer credentials (`getpeereid` on macOS, `SO_PEERCRED` on Linux) so only processes running under the same effective UID can send commands.
- Stale socket cleanup checks `lstat()` for `S_ISSOCK` and never unlinks regular files or symlinks.

## Release Integrity

- Release archives ship with `SHA256SUMS.txt` verified before applying any in-app update.
- Production macOS builds link exclusively against Apple system frameworks with zero unbundled third-party dylibs (`otool -L` verified in `scripts/build-app.sh`).

## Reporting a Vulnerability

Please report security issues privately through GitHub Security Advisories on `Abdullah73k/ambiance`.

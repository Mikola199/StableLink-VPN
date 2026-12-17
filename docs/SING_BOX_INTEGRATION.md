# sing-box integration status

Date checked: 2026-12-17

## Version policy

Use the latest stable release, not a prerelease, when packaging production builds. As of this check, the official GitHub releases page lists `1.14.9` as Latest; `1.15.0-beta.1` is a prerelease. Re-check the official releases page before creating a release build and pin the exact asset plus its SHA-256 checksum.

Official source: https://github.com/SagerNet/sing-box/releases/

## Implemented in this stage

`SingBoxDiagnostics` can:

- verify that the configured executable path exists;
- invoke `sing-box version`;
- optionally invoke `sing-box check -c <absolute-config-path>`;
- apply an eight-second process timeout and terminate a timed-out child;
- reject empty or over-2-MiB configuration files;
- return safe status messages without returning raw stdout/stderr.

The process boundary uses `Process.start` with `runInShell: false` and a separate argument list. No shell command is constructed.

## Explicitly not implemented

This stage does not invoke `sing-box run`, create a TUN interface, install a driver, request administrator privileges, or modify Windows routes or DNS. A successful `check` result is not a connected state and must never be presented as one.

The upstream issue tracker has documented cases where `sing-box check` did not catch certain missing route/outbound tag references. Therefore, a future runtime stage must add application-level semantic validation and integration tests; `check` alone is insufficient.

## Windows routing and DNS caution

The upstream TUN documentation states that on Windows, `strict_route` blocks port-53 traffic using interfaces other than the TUN. This behaviour needs explicit fail-safe and recovery testing before it is enabled in a user-facing build. Do not switch system DNS or routes from the Flutter UI.

Official source: https://sing-box.sagernet.org/en/docs/configuration/inbound/tun/

## Next technical gates

1. Add application-level schema and semantic validation for the explicitly supported configuration subset.
2. Package a pinned official binary and verify its checksum during build/installation.
3. Implement a Windows-specific adapter behind `VpnPlatform`; keep OS privilege prompts and route lifecycle out of Flutter widgets.
4. Implement a real OS-level tunnel health signal. A process that stays alive is not proof of a working tunnel.
5. Add integration tests on a disposable Windows test machine before exposing connection controls.

# sing-box integration status

Date checked: 2026-12-29

## Version policy and currently bundled runtime

Use a tested, pinned stable release for production builds. Re-check the official upstream releases before each release candidate.

Official releases:
https://github.com/SagerNet/sing-box/releases/

As of 2026-12-29, upstream lists `1.14.12` as the latest stable release. The `1.15.0` series is prerelease.

StableLink currently bundles `sing-box v1.14.10`, commit:

`b6687472371b340a3eb800beeba34d899c5df659`

The bundled executable SHA-256 is:

`60B7336156E510111D69EBE58A82D3CEF4F96450EE1C4AA65927BD2C4BF4F663`

The executable was compared byte-for-byte with the executable extracted from the upstream `v1.14.10` Windows AMD64 release archive. The archive checksum used in that verification came from a third-party Scoop manifest, not from an upstream-published detached checksum.

The runtime remains pinned to `1.14.10` in this remediation. Updating to a newer release is a separate change requiring independent asset provenance verification, hash updates, compatibility review, tests, and a new release build.

## Runtime integrity and packaging

The Windows CMake configuration:

- requires `sing-box.exe`;
- requires the original upstream `LICENSE`;
- requires the complete `GPL-3.0-or-later.txt`;
- requires `THIRD_PARTY_NOTICES.md`;
- verifies the executable SHA-256 before packaging;
- installs the executable and all three license/notice documents beside the application.

The executable hash is also checked by the runtime diagnostics before the sing-box executable is invoked.

## License and distribution gates

The original upstream `LICENSE` is retained unchanged.

The package also contains:

- `GPL-3.0-or-later.txt` — complete GPL version 3 text;
- `THIRD_PARTY_NOTICES.md` — component version, commit, binary hash, upstream source reference, and upstream name-use notice.

These files improve the completeness of the runtime license bundle. They do not, by themselves, establish full GPL distribution compliance.

Before distributing a package containing sing-box, the release process must verify that the machine-readable Corresponding Source and required build/install materials are available under the applicable GPL terms, including section 6.

The upstream `LICENSE` also contains an additional notice restricting use of the application's name or implied association. That notice is preserved. Its application to the planned StableLink distribution requires separate legal review.

## Implemented in this stage

`SingBoxDiagnostics` can:

- verify that the configured executable path exists;
- verify the executable SHA-256 before invoking it;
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

Official source:
https://sing-box.sagernet.org/en/docs/configuration/inbound/tun/

## Next technical gates

1. Add application-level schema and semantic validation for the explicitly supported configuration subset.
2. Independently review and, if approved, update the pinned sing-box release and all associated hashes.
3. Implement a Windows-specific adapter behind `VpnPlatform`; keep OS privilege prompts and route lifecycle out of Flutter widgets.
4. Implement a real OS-level tunnel health signal. A process that stays alive is not proof of a working tunnel.
5. Add integration tests on a disposable Windows test machine before exposing connection controls.
6. Verify Corresponding Source availability and complete third-party license obligations before public distribution.
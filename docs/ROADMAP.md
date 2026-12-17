# Roadmap

## Phase 0 — scaffold
- [x] Flutter app shell
- [x] Domain models and platform interface
- [x] Connection lifecycle controller with explicit error states
- [x] Controller tests using a fake platform adapter
- [ ] CI checks on a machine with Flutter SDK

## Phase 1 — subscriptions and node list
- Secure subscription fetch
- Supported-format parser
- Node normalization and validation
- Local persistence

## Phase 2 — first real platform
- [x] Add isolated sing-box preflight diagnostics (`version`, `check -c` only)
- [ ] Choose and document a pinned stable sing-box release
- [ ] Bundle a checksum-verified sing-box binary
- [ ] Add application-level schema and semantic config validation
- [ ] Implement a Windows-specific platform adapter and permission flow
- [ ] Implement tunnel lifecycle, DNS/route safety and redacted logs
- [ ] Add OS-level confirmation that the tunnel is genuinely active

## Phase 3 — Android
- VPNService permission flow
- sing-box Android integration
- Lifecycle, battery and network-change handling

## Phase 4 — diagnostics
- Tunnel-aware DNS/HTTPS/TCP probes
- Latency and failure history
- No fabricated metrics

## Phase 5 — recovery
- Node scoring
- Hysteresis and cooldown
- Automatic failover with explicit user settings


## UI transparency milestone
- [x] Replace the settings placeholder with a read-only settings/status page
- [x] Clearly label unimplemented engine, import, storage and platform integration
- [x] Add widget coverage for settings content and navigation

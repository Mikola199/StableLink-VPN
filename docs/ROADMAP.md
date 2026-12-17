# Roadmap

## Phase 0 — scaffold
- [x] Flutter app shell
- [x] Domain models and platform interface
- [x] Connection lifecycle controller with explicit error states
- [x] Controller tests using a fake platform adapter
- [x] CI workflow runs on `main` and `master`, supports manual dispatch, formatting, analysis, tests and short-lived coverage artifact
- [ ] Execute CI on GitHub with Flutter SDK and resolve any reported failures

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


## CI hardening milestone
- [x] Correct branch filters so the current `master` branch is covered as well as `main`
- [x] Add manual workflow dispatch, least-privilege read-only repository permission and concurrency cancellation
- [x] Add job timeout and upload LCOV coverage as a short-lived artifact
- [ ] Confirm a green run on GitHub Actions (not verifiable from this local workspace)


## Stage 5 — локальные предпочтения
- [x] Добавить локальное сохранение безопасных UI-предпочтений
- [x] Добавить переключатели компактной раскладки и уменьшения анимации
- [x] Обрабатывать ошибки чтения/записи с возвратом переключателя к предыдущему значению
- [x] Добавить тесты хранилища и экрана настроек
- [ ] Запустить `dart format`, `flutter analyze` и `flutter test` в окружении с Flutter SDK


## Stage 6 — local diagnostics
- [x] Add bounded local event journal (100 entries / 14 days)
- [x] Store fixed event codes and timestamps only; never persist exception text or stack traces
- [x] Add central error reporter that cannot interrupt the main app flow
- [x] Expose local journal read/clear controls in Settings
- [x] Add unit tests for retention, cap, clear and safe event schema
- [ ] Run Flutter formatter, analyzer and test suite in an environment with Flutter SDK

# Architecture decisions

## ADR-001: Flutter UI, native platform adapters
The application shares UI and domain logic, while VPN lifecycle and OS networking remain platform-specific.

## ADR-002: sing-box as external VPN engine
Do not implement cryptographic protocols in the app. Pin and verify supported sing-box releases and checksums during packaging. The exact integration mechanism is platform-specific and must follow upstream documentation and licensing.

## ADR-003: subscription import is untrusted input
- Never log full subscription URLs or decoded credentials.
- Enforce size/time limits when fetching remote subscriptions.
- Parse only explicitly supported formats and protocols.
- Validate generated sing-box configuration before starting the engine.
- Do not execute commands, scripts, or arbitrary file paths from imported data.

## Connection state machine
`disconnected -> preparing -> connecting -> connected`
`connected -> reconnecting -> connected`
Any active state may transition to `error`; user disconnect transitions to `disconnecting -> disconnected`.

## Health monitoring
Use independent DNS and HTTPS/TCP probes through the tunnel. Do not treat ICMP ping as the sole health signal. Use multiple consecutive failures, rolling averages/EWMA and a cooldown before changing nodes to prevent route flapping.

## Failover
Initial MVP: manual node selection. Later: candidate scoring, failure confirmation, cooldown, fallback and recovery. Warm standby is out of MVP because simultaneous tunnels and route/DNS management require additional platform-specific engineering.


## ADR-004: Connection state is platform-confirmed
The UI must never infer `connected` from a button press or a successful process launch. Only a `connected` event from the platform adapter may put the controller into the connected state. Adapter errors are exposed as safe, user-facing messages; raw exceptions and imported credentials must not be shown or logged.

## ADR-005: sing-box preflight is diagnostics-only
The first engine integration step may inspect a locally installed sing-box binary with `version` and validate a local configuration with `check -c`. It must not start `run`, install a driver, request elevation, or alter routes/DNS. Process invocation uses an executable path and argument array with shell execution disabled. Raw command output is not surfaced or logged because diagnostics can contain local paths or configuration details. The `check` command is not treated as a complete semantic validator; the app must independently validate required fields and references before any future start operation.

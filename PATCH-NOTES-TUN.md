# StableLink Windows TUN configuration patch

## Included
- `lib/core/engine/sing_box_config_builder.dart`: adds a TUN inbound, `auto_route`, and `route.auto_detect_interface` while preserving the VLESS outbound and final proxy route.
- `test/sing_box_config_builder_test.dart`: asserts the TUN structure and route-loop avoidance setting.

## Safety and scope
- Configuration generation is side-effect free. It does not launch sing-box, modify Windows routes/DNS, create a TUN device, install drivers, or request elevation.
- `strict_route` is deliberately false in this initial configuration. DNS leak protection must be designed and verified as a separate step; enabling strict routing without a validated DNS plan can disrupt Windows applications.
- This schema uses the consolidated `address` field documented since sing-box 1.10.0. The actual bundled binary version must be confirmed and `sing-box check -c` must accept the generated configuration before runtime integration.
- The existing SHA-256 integrity pin must remain enabled.

## Verification status
- Static inspection only. Flutter/Dart SDK is unavailable in the build environment, so `flutter test` and Windows compilation were not run.
- This patch does not remove the native bridge's fail-closed `profile_required` response and does not claim that a system VPN is operational.

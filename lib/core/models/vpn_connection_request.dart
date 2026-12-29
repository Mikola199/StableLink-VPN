import 'vless_profile.dart';
import 'vpn_node.dart';

/// Immutable connection request binding a UI node to its VLESS profile.
///
/// Profile credentials must never be written to diagnostic logs.
class VpnConnectionRequest {
  const VpnConnectionRequest({required this.node, required this.profile});

  final VpnNode node;
  final VlessProfile profile;
}

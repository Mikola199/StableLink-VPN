import '../models/vpn_node.dart';
import '../models/connection_state.dart';

/// Platform boundary. Implementations must own OS-specific VPN permissions,
/// TUN lifecycle, routes, DNS and sing-box process/service integration.
abstract interface class VpnPlatform {
  Future<void> initialize();

  Future<void> connect(VpnNode node);

  Future<void> disconnect();

  Stream<VpnConnectionState> get connectionStates;
}

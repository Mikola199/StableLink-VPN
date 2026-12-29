import '../models/vpn_connection_request.dart';
import '../models/connection_state.dart';

/// Platform boundary. Implementations must own OS-specific VPN permissions,
/// TUN lifecycle, routes, DNS and sing-box process/service integration.
abstract interface class VpnPlatform {
  Future<void> initialize();

  Future<void> connect(VpnConnectionRequest request);

  Future<void> disconnect();

  Stream<VpnConnectionState> get connectionStates;
}

import '../models/vpn_node.dart';
import '../models/connection_state.dart';
import 'vpn_platform.dart';

/// Safe placeholder. It deliberately does not create a tunnel yet.
class PlatformVpn implements VpnPlatform {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> connect(VpnNode node) async {
    throw UnsupportedError(
      'VPN engine is not integrated yet. This scaffold cannot establish a VPN tunnel.',
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Stream<VpnConnectionState> get connectionStates =>
      const Stream<VpnConnectionState>.empty();
}

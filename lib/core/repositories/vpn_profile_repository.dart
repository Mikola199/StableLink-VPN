import '../models/vless_profile.dart';

/// Resolves a VLESS profile for a configured VPN node.
abstract interface class VpnProfileRepository {
  Future<VlessProfile?> findByNodeId(String nodeId);
}

/// Safe default repository: no profiles are configured.
class EmptyVpnProfileRepository implements VpnProfileRepository {
  const EmptyVpnProfileRepository();

  @override
  Future<VlessProfile?> findByNodeId(String nodeId) async => null;
}

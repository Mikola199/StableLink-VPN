class VpnNode {
  const VpnNode({
    required this.id,
    required this.name,
    required this.protocol,
    this.region,
  });

  final String id;
  final String name;
  final String protocol;
  final String? region;
}

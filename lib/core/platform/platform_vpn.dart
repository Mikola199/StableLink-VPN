import 'package:flutter/services.dart';

import '../models/connection_state.dart';
import '../models/vpn_connection_request.dart';
import '../engine/sing_box_config_builder.dart';
import 'vpn_platform.dart';

/// Windows adapter for the native StableLink IPC bridge.
///
/// Sends a validated VLESS profile and its generated sing-box configuration
/// across the native IPC boundary. The native bridge owns process/TUN startup.
class PlatformVpn implements VpnPlatform {
  static const MethodChannel _methods = MethodChannel('stablelink.vpn/methods');

  static const EventChannel _events = EventChannel('stablelink.vpn/events');

  final SingBoxConfigBuilder _configBuilder;

  PlatformVpn({SingBoxConfigBuilder configBuilder = const SingBoxConfigBuilder()})
      : _configBuilder = configBuilder;

  @override
  Future<void> initialize() async {
    await _methods.invokeMethod<void>('initialize');
  }

  @override
  Future<void> connect(VpnConnectionRequest request) async {
    final validationErrors = request.profile.validate();
    if (validationErrors.isNotEmpty) {
      throw FormatException('Invalid VLESS profile: ${validationErrors.join(' ')}');
    }
    final config = _configBuilder.encode(request.profile);
    await _methods.invokeMethod<void>('connect', <String, Object?>{
      'id': request.node.id,
      'name': request.node.name,
      'protocol': request.node.protocol,
      'region': request.node.region,
      'config': config,
    });
  }

  @override
  Future<void> disconnect() async {
    await _methods.invokeMethod<void>('disconnect');
  }

  @override
  Stream<VpnConnectionState> get connectionStates {
    return _events.receiveBroadcastStream().map(_decodeState);
  }

  VpnConnectionState _decodeState(dynamic event) {
    final String? value = switch (event) {
      String state => state,
      Map<dynamic, dynamic> map =>
        map['state'] is String ? map['state'] as String : null,
      _ => null,
    };

    return switch (value) {
      'disconnected' => VpnConnectionState.disconnected,
      'preparing' => VpnConnectionState.preparing,
      'connecting' => VpnConnectionState.connecting,
      'connected' => VpnConnectionState.connected,
      'reconnecting' => VpnConnectionState.reconnecting,
      'disconnecting' => VpnConnectionState.disconnecting,
      'error' => VpnConnectionState.error,
      _ => throw FormatException('Unknown native VPN state: $value'),
    };
  }
}

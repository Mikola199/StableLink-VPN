import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/core/controller/vpn_controller.dart';
import 'package:stablelink_vpn/core/models/connection_state.dart';
import 'package:stablelink_vpn/core/models/vpn_node.dart';
import 'package:stablelink_vpn/core/platform/vpn_platform.dart';

void main() {
  const VpnNode node = VpnNode(
    id: 'test-node',
    name: 'Test node',
    protocol: 'VLESS / sing-box',
  );

  group('VpnController', () {
    test('initializes without claiming the tunnel is connected', () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform();
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();

      expect(platform.initializeCalls, 1);
      expect(controller.isInitialized, isTrue);
      expect(controller.state, VpnConnectionState.disconnected);
    });

    test('does not offer disconnect when platform initialization fails',
        () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform()
        ..initializeError = StateError('initialization failed');
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();

      expect(controller.state, VpnConnectionState.error);
      expect(controller.isInitialized, isFalse);
      expect(controller.canDisconnect, isFalse);
    });

    test('waits for platform confirmation before reporting connected',
        () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform();
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(node);

      expect(platform.connectCalls, 1);
      expect(controller.state, VpnConnectionState.connecting);
      expect(controller.state, isNot(VpnConnectionState.connected));

      platform.emit(VpnConnectionState.connected);

      expect(controller.state, VpnConnectionState.connected);
      expect(controller.canDisconnect, isTrue);
    });

    test('handles unsupported engine without a false connected state',
        () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform()
        ..connectError = UnsupportedError('not implemented');
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(node);

      expect(controller.state, VpnConnectionState.error);
      expect(controller.errorMessage,
          'VPN-движок ещё не подключён к приложению.');
      expect(controller.state, isNot(VpnConnectionState.connected));
    });

    test('disconnect returns the controller to disconnected', () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform();
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(node);
      platform.emit(VpnConnectionState.connected);
      await controller.disconnect();

      expect(platform.disconnectCalls, 1);
      expect(controller.state, VpnConnectionState.disconnected);
      expect(controller.canDisconnect, isFalse);
    });

    test('does not start a second connection while an operation is pending',
        () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform()
        ..connectCompleter = Completer<void>();
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      final Future<void> firstConnect = controller.connect(node);
      await Future<void>.delayed(Duration.zero);
      await controller.connect(node);

      expect(platform.connectCalls, 1);

      platform.connectCompleter!.complete();
      await firstConnect;
    });
  });
}

class _FakeVpnPlatform implements VpnPlatform {
  final StreamController<VpnConnectionState> _states =
      StreamController<VpnConnectionState>.broadcast(sync: true);

  int initializeCalls = 0;
  int connectCalls = 0;
  int disconnectCalls = 0;
  Object? initializeError;
  Object? connectError;
  Completer<void>? connectCompleter;

  @override
  Stream<VpnConnectionState> get connectionStates => _states.stream;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (initializeError != null) {
      throw initializeError!;
    }
  }

  @override
  Future<void> connect(VpnNode node) async {
    connectCalls++;
    if (connectError != null) {
      throw connectError!;
    }
    await connectCompleter?.future;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    _states.add(VpnConnectionState.disconnected);
  }

  void emit(VpnConnectionState state) {
    _states.add(state);
  }

  Future<void> close() => _states.close();
}

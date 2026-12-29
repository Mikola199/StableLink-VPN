import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/core/controller/vpn_controller.dart';
import 'package:stablelink_vpn/core/diagnostics/app_error_reporter.dart';
import 'package:stablelink_vpn/core/diagnostics/local_event_log.dart';
import 'package:stablelink_vpn/core/models/connection_state.dart';
import 'package:stablelink_vpn/core/models/vpn_node.dart';
import 'package:stablelink_vpn/core/models/vless_profile.dart';
import 'package:stablelink_vpn/core/models/vpn_connection_request.dart';
import 'package:stablelink_vpn/core/platform/vpn_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  const VpnNode node = VpnNode(
    id: 'test-node',
    name: 'Test node',
    protocol: 'VLESS / sing-box',
  );

  const VpnConnectionRequest request = VpnConnectionRequest(
    node: node,
    profile: VlessProfile(
      server: 'example.com',
      serverPort: 443,
      uuid: '123e4567-e89b-42d3-a456-426614174000',
      serverName: 'example.com',
      security: VlessSecurity.tls,
    ),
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

    test(
      'does not offer disconnect when platform initialization fails',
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
      },
    );

    test('cancels the failed stream subscription and permits retry', () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform()
        ..initializeError = StateError('initialization failed');
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();
      expect(platform.cancelledSubscriptions, 1);
      expect(controller.isInitialized, isFalse);

      platform.initializeError = null;
      await controller.initialize();

      expect(platform.initializeCalls, 2);
      expect(controller.isInitialized, isTrue);
      expect(controller.state, VpnConnectionState.disconnected);
    });

    test(
      'handles unexpected stream completion and permits disconnect',
      () async {
        final _FakeVpnPlatform platform = _FakeVpnPlatform();
        final VpnController controller = VpnController(platform: platform);
        addTearDown(() async {
          controller.dispose();
          await platform.close();
        });

        await controller.initialize();
        platform.emit(VpnConnectionState.connected);
        await platform.close();

        expect(controller.state, VpnConnectionState.error);
        expect(controller.isInitialized, isFalse);
        expect(controller.canDisconnect, isTrue);

        await controller.disconnect();
        expect(platform.disconnectCalls, 1);
        expect(controller.state, VpnConnectionState.disconnected);
      },
    );

    test('records platform-reported connection errors safely', () async {
      final store = await SharedPreferences.getInstance();
      final log = LocalEventLog(store: store);
      final platform = _FakeVpnPlatform();
      final controller = VpnController(
        platform: platform,
        errorReporter: AppErrorReporter(log),
      );
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();
      platform.emit(VpnConnectionState.error);
      await Future<void>.delayed(Duration.zero);

      final events = await log.readEvents();
      expect(controller.state, VpnConnectionState.error);
      expect(
        events.map((event) => event.code),
        contains(DiagnosticEventCode.platformReportedConnectionError),
      );
    });

    test(
      'waits for platform confirmation before reporting connected',
      () async {
        final _FakeVpnPlatform platform = _FakeVpnPlatform();
        final VpnController controller = VpnController(platform: platform);
        addTearDown(() async {
          controller.dispose();
          await platform.close();
        });

        await controller.connect(request);

        expect(platform.connectCalls, 1);
        expect(controller.state, VpnConnectionState.connecting);
        expect(controller.state, isNot(VpnConnectionState.connected));

        platform.emit(VpnConnectionState.connected);

        expect(controller.state, VpnConnectionState.connected);
        expect(controller.canDisconnect, isTrue);
      },
    );

    test(
      'handles unsupported engine without a false connected state',
      () async {
        final _FakeVpnPlatform platform = _FakeVpnPlatform()
          ..connectError = UnsupportedError('not implemented');
        final VpnController controller = VpnController(platform: platform);
        addTearDown(() async {
          controller.dispose();
          await platform.close();
        });

        await controller.connect(request);

        expect(controller.state, VpnConnectionState.error);
        expect(
          controller.errorMessage,
          'VPN-движок ещё не подключён к приложению.',
        );
        expect(controller.state, isNot(VpnConnectionState.connected));
      },
    );

    test('maps engine_check_failed platform error', () async {
      final platform = _FakeVpnPlatform()
        ..connectError = PlatformException(code: 'engine_check_failed');
      final controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(request);

      expect(controller.state, VpnConnectionState.error);
      expect(
        controller.errorMessage,
        'Не удалось запустить или проверить sing-box.',
      );
      expect(controller.state, isNot(VpnConnectionState.connected));
    });

    test('maps invalid_engine_config platform error', () async {
      final platform = _FakeVpnPlatform()
        ..connectError = PlatformException(code: 'invalid_engine_config');
      final controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(request);

      expect(controller.state, VpnConnectionState.error);
      expect(
        controller.errorMessage,
        'Конфигурация VPN отклонена sing-box.',
      );
      expect(controller.state, isNot(VpnConnectionState.connected));
    });

    test('maps engine_not_started platform error', () async {
      final platform = _FakeVpnPlatform()
        ..connectError = PlatformException(code: 'engine_not_started');
      final controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(request);

      expect(controller.state, VpnConnectionState.error);
      expect(
        controller.errorMessage,
        'Конфигурация проверена, но запуск VPN-туннеля ещё не реализован.',
      );
      expect(controller.state, isNot(VpnConnectionState.connected));
    });
    test('disconnect returns the controller to disconnected', () async {
      final _FakeVpnPlatform platform = _FakeVpnPlatform();
      final VpnController controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.connect(request);
      platform.emit(VpnConnectionState.connected);
      await controller.disconnect();

      expect(platform.disconnectCalls, 1);
      expect(controller.state, VpnConnectionState.disconnected);
      expect(controller.canDisconnect, isFalse);
    });

    test(
      'rejects simultaneous connect calls before the first await completes',
      () async {
        final platform = _FakeVpnPlatform()
          ..connectCompleter = Completer<void>();
        final controller = VpnController(platform: platform);
        addTearDown(() async {
          controller.dispose();
          await platform.close();
        });

        await controller.initialize();

        final firstConnect = controller.connect(request);
        final secondConnect = controller.connect(request);

        await Future<void>.delayed(Duration.zero);

        expect(platform.connectCalls, 1);

        platform.connectCompleter!.complete();
        await Future.wait([firstConnect, secondConnect]);

        expect(platform.connectCalls, 1);
      },
    );

    test('does not disconnect while a connection request is still pending after stream error', () async {
      final platform = _FakeVpnPlatform()..connectCompleter = Completer<void>();
      final controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();

      final connectFuture = controller.connect(request);
      await Future<void>.delayed(Duration.zero);

      expect(platform.connectCalls, 1);

      platform.emitError(StateError('simulated stream failure'));

      expect(controller.state, VpnConnectionState.error);
      expect(controller.canDisconnect, isTrue);

      await controller.disconnect();

      // Disconnect must not overlap an unfinished connect operation.
      expect(platform.disconnectCalls, 0);

      platform.connectCompleter!.complete();
      await connectFuture;

      expect(platform.disconnectCalls, 0);
      await controller.disconnect();
      expect(platform.disconnectCalls, 1);
      expect(controller.state, VpnConnectionState.disconnected);
    });

    test('allows another connection attempt after a failed request', () async {
      final platform = _FakeVpnPlatform()
        ..connectError = StateError('connection failed');
      final controller = VpnController(platform: platform);
      addTearDown(() async {
        controller.dispose();
        await platform.close();
      });

      await controller.initialize();
      await controller.connect(request);

      expect(platform.connectCalls, 1);
      expect(controller.state, VpnConnectionState.error);

      platform.connectError = null;
      await controller.connect(request);

      expect(platform.connectCalls, 2);
      expect(controller.state, VpnConnectionState.connecting);
    });

    test('does not start connection after disposal', () async {
      final platform = _FakeVpnPlatform();
      final controller = VpnController(platform: platform);

      controller.dispose();
      await controller.connect(request);

      expect(platform.initializeCalls, 0);
      expect(platform.connectCalls, 0);

      await platform.close();
    });
    test(
      'does not start a second connection while an operation is pending',
      () async {
        final _FakeVpnPlatform platform = _FakeVpnPlatform()
          ..connectCompleter = Completer<void>();
        final VpnController controller = VpnController(platform: platform);
        addTearDown(() async {
          controller.dispose();
          await platform.close();
        });

        final Future<void> firstConnect = controller.connect(request);
        await Future<void>.delayed(Duration.zero);
        await controller.connect(request);

        expect(platform.connectCalls, 1);

        platform.connectCompleter!.complete();
        await firstConnect;
      },
    );
  });
}

class _FakeVpnPlatform implements VpnPlatform {
  int cancelledSubscriptions = 0;
  late final StreamController<VpnConnectionState> _states =
      StreamController<VpnConnectionState>.broadcast(
        sync: true,
        onCancel: () {
          cancelledSubscriptions++;
        },
      );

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
  Future<void> connect(VpnConnectionRequest request) async {
    connectCalls++;
    if (connectError != null) {
      throw connectError!;
    }
    await connectCompleter?.future;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    if (!_states.isClosed) {
      _states.add(VpnConnectionState.disconnected);
    }
  }

  void emit(VpnConnectionState state) {
    _states.add(state);
  }

  void emitError(Object error) {
    _states.addError(error, StackTrace.current);
  }

  Future<void> close() =>
      _states.isClosed ? Future<void>.value() : _states.close();
}

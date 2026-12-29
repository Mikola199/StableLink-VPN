import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../diagnostics/app_error_reporter.dart';
import '../models/connection_state.dart';
import '../models/vpn_node.dart';
import '../models/vpn_connection_request.dart';
import '../platform/vpn_platform.dart';

/// Coordinates VPN lifecycle operations without exposing platform details to UI.
/// The app reports an active tunnel only after the platform emits `connected`.
class VpnController extends ChangeNotifier {
  VpnController({
    required VpnPlatform platform,
    AppErrorReporter? errorReporter,
  }) : _platform = platform,
       _errorReporter = errorReporter;

  final VpnPlatform _platform;
  final AppErrorReporter? _errorReporter;

  // Owned by this controller; cancelled on initialization failure and dispose.
  // ignore: cancel_subscriptions
  StreamSubscription<VpnConnectionState>? _stateSubscription;
  Future<void>? _initialization;
  VpnConnectionState _state = VpnConnectionState.disconnected;
  VpnNode? _selectedNode;
  String? _errorMessage;
  bool _isInitialized = false;
  bool _platformStreamEnded = false;
  bool _streamFailureReported = false;
  bool _isDisposed = false;
  bool _connectInProgress = false;

  VpnConnectionState get state => _state;
  VpnNode? get selectedNode => _selectedNode;
  String? get errorMessage => _errorMessage;

  /// True only while the platform is initialized and its event stream is live.
  bool get isInitialized => _isInitialized && !_platformStreamEnded;

  bool get isBusy => switch (_state) {
    VpnConnectionState.preparing ||
    VpnConnectionState.connecting ||
    VpnConnectionState.reconnecting ||
    VpnConnectionState.disconnecting => true,
    VpnConnectionState.disconnected ||
    VpnConnectionState.connected ||
    VpnConnectionState.error => false,
  };

  /// Keep disconnect available after an unexpected stream closure: the
  /// platform may still be able to stop an operation even if events were lost.
  bool get canDisconnect =>
      !_isDisposed &&
      _isInitialized &&
      (_state == VpnConnectionState.connected ||
          _state == VpnConnectionState.reconnecting ||
          _state == VpnConnectionState.error);

  Future<void> initialize() {
    if (_isDisposed || (_isInitialized && !_platformStreamEnded)) {
      return Future<void>.value();
    }
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    if (_isDisposed) return;

    _isInitialized = false;
    _platformStreamEnded = false;
    _streamFailureReported = false;
    _errorMessage = null;
    _setState(VpnConnectionState.preparing);

    try {
      // The subscription intentionally lives for the controller lifetime.
      // It is cancelled on initialization failure or from dispose().
      // ignore: cancel_subscriptions
      _stateSubscription = _platform.connectionStates.listen(
        _handlePlatformState,
        onError: (Object error, StackTrace stackTrace) {
          _handlePlatformStreamError();
        },
        onDone: _handlePlatformStreamDone,
      );

      await _platform.initialize();
      if (_isDisposed) return;
      if (_platformStreamEnded) {
        _setError('Поток состояния VPN-службы неожиданно завершился.');
        return;
      }

      _isInitialized = true;
      if (_state == VpnConnectionState.preparing) {
        _setState(VpnConnectionState.disconnected);
      }
    } catch (_) {
      if (_isDisposed) return;
      _isInitialized = false;
      await _cancelStateSubscription();
      _setError('Не удалось подготовить VPN-службу.');
      _report((reporter) => reporter.platformInitializationFailed());
    } finally {
      _initialization = null;
    }
  }

  Future<void> connect(VpnConnectionRequest request) async {
    if (_isDisposed ||
        _connectInProgress ||
        isBusy ||
        _state == VpnConnectionState.connected) {
      return;
    }

    final node = request.node;
    final profileErrors = request.profile.validate();
    if (profileErrors.isNotEmpty) {
      _setError(
        'Профиль VLESS содержит некорректные параметры. Проверьте импортированный профиль.',
      );
      return;
    }

    _connectInProgress = true;

    try {
      await initialize();
      if (!isInitialized || _isDisposed) return;

      _selectedNode = node;
      _errorMessage = null;
      _setState(VpnConnectionState.preparing);

      try {
        await _platform.connect(request);
        if (_state == VpnConnectionState.preparing) {
          _setState(VpnConnectionState.connecting);
        }
      } catch (error) {
        final String message;

        if (error is UnsupportedError) {
          message = 'VPN-движок ещё не подключён к приложению.';
        } else if (error is PlatformException) {
          switch (error.code) {
            case 'engine_check_failed':
              message = 'Не удалось запустить или проверить sing-box.';
              break;
            case 'invalid_engine_config':
              message = 'Конфигурация VPN отклонена sing-box.';
              break;
            case 'engine_not_started':
              message = 'Конфигурация проверена, но запуск VPN-туннеля ещё не реализован.';
              break;
            default:
              message = 'Ошибка VPN-моста: ${error.code}.';
          }
        } else {
          message = 'Не удалось запустить VPN-соединение.';
        }

        _setError(message);
        _report((reporter) => reporter.connectionRequestFailed());
      }
    } finally {
      _connectInProgress = false;
    }
  }

  Future<void> disconnect() async {
    if (_isDisposed || _connectInProgress || !canDisconnect || isBusy) return;

    _setState(VpnConnectionState.disconnecting);
    try {
      await _platform.disconnect();
      _errorMessage = null;
      _setState(VpnConnectionState.disconnected);
    } catch (_) {
      _setError('Не удалось корректно остановить VPN-соединение.');
      _report((reporter) => reporter.disconnectionRequestFailed());
    }
  }

  void _handlePlatformState(VpnConnectionState nextState) {
    if (_isDisposed || _platformStreamEnded) return;

    if (nextState == VpnConnectionState.error) {
      _setError('VPN-служба сообщила об ошибке соединения.');
      _report((reporter) => reporter.platformReportedConnectionError());
      return;
    }

    if (nextState == VpnConnectionState.connected ||
        nextState == VpnConnectionState.disconnected) {
      _errorMessage = null;
    }
    _setState(nextState);
  }

  void _handlePlatformStreamError() {
    if (_isDisposed) return;
    _setError('Потеряна связь с системной VPN-службой.');
    _reportPlatformStreamFailureOnce();
  }

  void _handlePlatformStreamDone() {
    if (_isDisposed) return;
    _stateSubscription = null;
    _platformStreamEnded = true;
    _setError('Поток состояния VPN-службы неожиданно завершился.');
    _reportPlatformStreamFailureOnce();
  }

  void _reportPlatformStreamFailureOnce() {
    if (_streamFailureReported) return;
    _streamFailureReported = true;
    _report((reporter) => reporter.platformStreamFailed());
  }

  void _report(Future<void> Function(AppErrorReporter) action) {
    final reporter = _errorReporter;
    if (reporter == null) return;
    unawaited(_runReport(() => action(reporter)));
  }

  Future<void> _runReport(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Diagnostic failures must never interrupt connection state handling.
    }
  }

  Future<void> _cancelStateSubscription() async {
    final subscription = _stateSubscription;
    _stateSubscription = null;
    if (subscription == null) return;
    try {
      await subscription.cancel();
    } catch (_) {
      // Cancellation is best-effort during failure and disposal paths.
    }
  }

  void _setError(String message) {
    if (_isDisposed) return;
    final bool messageChanged = _errorMessage != message;
    _errorMessage = message;
    if (_state == VpnConnectionState.error) {
      if (messageChanged) notifyListeners();
      return;
    }
    _setState(VpnConnectionState.error);
  }

  void _setState(VpnConnectionState state) {
    if (_isDisposed || _state == state) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _isInitialized = false;
    unawaited(_cancelStateSubscription());
    super.dispose();
  }
}

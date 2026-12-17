import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/connection_state.dart';
import '../models/vpn_node.dart';
import '../platform/vpn_platform.dart';

/// Coordinates VPN lifecycle operations without exposing platform details to UI.
/// The app reports an active tunnel only after the platform emits `connected`.
class VpnController extends ChangeNotifier {
  VpnController({required VpnPlatform platform}) : _platform = platform;

  final VpnPlatform _platform;

  StreamSubscription<VpnConnectionState>? _stateSubscription;
  Future<void>? _initialization;
  VpnConnectionState _state = VpnConnectionState.disconnected;
  VpnNode? _selectedNode;
  String? _errorMessage;
  bool _isInitialized = false;
  bool _isDisposed = false;

  VpnConnectionState get state => _state;
  VpnNode? get selectedNode => _selectedNode;
  String? get errorMessage => _errorMessage;
  bool get isInitialized => _isInitialized;

  bool get isBusy => switch (_state) {
        VpnConnectionState.preparing ||
        VpnConnectionState.connecting ||
        VpnConnectionState.reconnecting ||
        VpnConnectionState.disconnecting => true,
        VpnConnectionState.disconnected ||
        VpnConnectionState.connected ||
        VpnConnectionState.error => false,
      };

  bool get canDisconnect =>
      _isInitialized &&
      (_state == VpnConnectionState.connected ||
          _state == VpnConnectionState.reconnecting ||
          _state == VpnConnectionState.error);

  Future<void> initialize() {
    if (_isInitialized || _isDisposed) {
      return Future<void>.value();
    }
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    _setState(VpnConnectionState.preparing);
    _stateSubscription = _platform.connectionStates.listen(
      _handlePlatformState,
      onError: (Object error, StackTrace stackTrace) {
        _setError('Потеряна связь с системной VPN-службой.');
      },
    );

    try {
      await _platform.initialize();
      _isInitialized = true;
      if (_state == VpnConnectionState.preparing) {
        _setState(VpnConnectionState.disconnected);
      }
    } catch (_) {
      _setError('Не удалось подготовить VPN-службу.');
    } finally {
      _initialization = null;
    }
  }

  Future<void> connect(VpnNode node) async {
    if (_isDisposed || isBusy || _state == VpnConnectionState.connected) {
      return;
    }

    await initialize();
    if (!_isInitialized || _isDisposed) {
      return;
    }

    _selectedNode = node;
    _errorMessage = null;
    _setState(VpnConnectionState.preparing);

    try {
      await _platform.connect(node);
      if (_state == VpnConnectionState.preparing) {
        _setState(VpnConnectionState.connecting);
      }
    } catch (error) {
      final String message = error is UnsupportedError
          ? 'VPN-движок ещё не подключён к приложению.'
          : 'Не удалось запустить VPN-соединение.';
      _setError(message);
    }
  }

  Future<void> disconnect() async {
    if (_isDisposed || !canDisconnect || isBusy) {
      return;
    }

    _setState(VpnConnectionState.disconnecting);
    try {
      await _platform.disconnect();
      _errorMessage = null;
      _setState(VpnConnectionState.disconnected);
    } catch (_) {
      _setError('Не удалось корректно остановить VPN-соединение.');
    }
  }

  void _handlePlatformState(VpnConnectionState nextState) {
    if (_isDisposed) {
      return;
    }
    if (nextState == VpnConnectionState.error) {
      _setError('VPN-служба сообщила об ошибке соединения.');
      return;
    }
    if (nextState == VpnConnectionState.connected ||
        nextState == VpnConnectionState.disconnected) {
      _errorMessage = null;
    }
    _setState(nextState);
  }

  void _setError(String message) {
    _errorMessage = message;
    _setState(VpnConnectionState.error);
  }

  void _setState(VpnConnectionState state) {
    if (_isDisposed || _state == state) {
      return;
    }
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    final StreamSubscription<VpnConnectionState>? subscription =
        _stateSubscription;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}

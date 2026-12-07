import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import 'auth_service.dart';

/// Authenticated Socket.IO connection used by room watch and call screens.
class RoomRealtimeService {
  RoomRealtimeService._(this._socket);

  final io.Socket _socket;

  bool get isConnected => _socket.connected;

  static Future<RoomRealtimeService> connect({
    Map<String, void Function(dynamic)> listeners = const {},
  }) async {
    final token = await AuthService.getToken();
    if (token == null) throw Exception('Please sign in again');

    final socket = io.io(AuthService.baseUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': false,
      'forceNew': true,
      'auth': {'token': token},
    });
    final ready = Completer<void>();
    socket.onConnect((_) {
      if (!ready.isCompleted) ready.complete();
    });
    socket.onConnectError((error) {
      if (!ready.isCompleted) {
        ready.completeError(
          Exception('Could not connect to Huddle live service: $error'),
        );
      }
    });
    for (final listener in listeners.entries) {
      socket.on(listener.key, listener.value);
    }
    socket.connect();

    try {
      await ready.future.timeout(const Duration(seconds: 15));
      return RoomRealtimeService._(socket);
    } catch (_) {
      socket.disconnect();
      socket.dispose();
      rethrow;
    }
  }

  void on(String event, void Function(dynamic data) handler) {
    _socket.on(event, handler);
  }

  void emit(String event, Map<String, dynamic> data) {
    if (_socket.connected) _socket.emit(event, data);
  }

  Future<Map<String, dynamic>> emitWithAck(
    String event,
    Map<String, dynamic> data, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (!_socket.connected) {
      throw Exception('Huddle live service is disconnected');
    }
    final result = Completer<Map<String, dynamic>>();
    _socket.emitWithAck(
      event,
      data,
      ack: (raw) {
        if (result.isCompleted) return;
        if (raw is Map) {
          result.complete(Map<String, dynamic>.from(raw));
        } else {
          result.complete({
            'ok': false,
            'error': 'The server returned an invalid response',
          });
        }
      },
    );
    return result.future.timeout(
      timeout,
      onTimeout: () {
        throw Exception('The live service did not answer in time');
      },
    );
  }

  void dispose() {
    _socket.disconnect();
    _socket.dispose();
  }
}
